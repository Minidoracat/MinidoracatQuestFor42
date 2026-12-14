# /// script
# requires-python = ">=3.11"
# ///
# -*- coding: utf-8 -*-
"""42.23 升級前合併兩個私檔根：舊版 Quest 已經在 42.23 上跑過時用。

舊版（42.22.2-0.10.0 以前）在 42.23 上用 getFileWriter，會把同名檔寫進
mod_storage 根：追加檔（identity.txt、events-*.json）只剩升級後的幾列，
整檔（config.json、marks.json、horde-seq-*.txt）是升級後的新內容。新版遇到
兩根同名、沒有收據的檔一律拒用，所以要先停服、用本工具合併。

用法（伺服器停著、兩根都已備份；用擁有現根檔案的帳號執行）：
    uv run scripts/upgrade_roots.py plan --legacy <Zomboid/Lua/MinidoracatQuest/<伺服器名>>
        --current <Zomboid/mod_storage/minidoracatquestfor42/MinidoracatQuest/<伺服器名>> --out <新目錄>
    uv run scripts/upgrade_roots.py apply --plan <out>/plan.json --backup <新目錄>

plan 只讀兩根、只寫 --out（plan.json 與 files/ 下的合併結果，含私密綁定，別外流）。
退出碼：0＝全部可自動處理，2＝有 BLOCK（看 plan.json 的 reason，人工處理後重跑 plan）。
apply 先照兩根現況重算一次，和 plan.json 逐項一致才動手。舊根一個位元組都不動（留作凍結備份，
和新版自己轉存時一樣）；現根被改寫的檔先複製到 <backup>/current/，再換成合併檔，最後寫新版認得的
收據 <檔名>.migrated.txt（收據最後寫：中途停下時沒有收據，新版照樣拒用那個檔）。每一步動手前先記在
<backup>/apply-log.txt。中途失敗的還原：log 裡每個 "replace current/<檔名>" 把 <backup>/current/<檔名>
放回現根，每個 "receipt current/<檔名>.migrated.txt" 把那個收據刪掉，再重跑 plan。
config.json 的內容（數值範圍）由新版開服時檢查，結果看 status.json 與 console。
"""
import argparse
import hashlib
import json
import math
import os
import re
import shutil
import sys
import tempfile
import time
from pathlib import Path

OUTPUTS = re.compile(r"(defaults\.json|status\.json|report-[0-9]{4}-[0-9]{2}-[0-9]{2}\.json)", re.ASCII)
EVENTS = re.compile(r"events-[0-9]{8}\.json", re.ASCII)
SEQ = re.compile(r"horde-seq-[12]\.txt", re.ASCII)
IDENTITY = re.compile(r"1\tbind\t([^\t]+)\t([0-9]+)\t([^\t]+)\t([0-9]+)", re.ASCII)   # Identity.lua applyLine
RECEIPT = ".migrated.txt"
# Identity.lua I.load, EventLog.lua flush, Config.lua fileRead, Hordes.lua marks, Contract.lua LIMIT
LIMIT = {"identity": 200000, "events": 1000000, "config_lines": 100000, "bytes": 1000000, "depth": 16, "name": 64,
         "journal_bytes": 2147483647}   # Store.tail refuses a journal of this size
SEQ_MAX = 4294967295   # Hordes.plan refuses ids from here on


class Block(Exception):
    pass


def units(s: str) -> int:
    return len(s.encode("utf-16-le")) // 2   # Kahlua strings are Java strings: # counts UTF-16 units


def number(text: str) -> float:
    """Every JSON number becomes a Kahlua double; Util.decode refuses one that is not finite."""
    v = float(text)
    if not math.isfinite(v):
        raise ValueError("number out of range")
    return v


def no_constant(name):
    raise ValueError(name)


def no_duplicates(pairs):
    """Lua checks every value of a repeated key before the last one wins; refusing repeats keeps that strictness simple."""
    keys = [k for k, _ in pairs]
    if len(set(keys)) != len(keys):
        raise ValueError("repeated key")
    return dict(pairs)


def check_value(v, d=1):
    """Util.decode: nesting at most 16; D.str refuses a \\uD800-\\uDBFF escape without its low half."""
    if d > LIMIT["depth"]:
        raise ValueError("too deeply nested")
    if isinstance(v, str):
        if re.search("[\ud800-\udbff]", v):
            raise ValueError("unpaired surrogate")
    elif isinstance(v, dict):
        for k, x in v.items():
            check_value(k, d)
            check_value(x, d + 1)
    elif isinstance(v, list):
        for x in v:
            check_value(x, d + 1)


def decode(text: str):
    # Lua's %c in D.str refuses a raw U+007F; U+0080-U+009F are refused here too, as a stricter offline rule
    if re.search("[\x7f-\x9f]", text):
        raise ValueError("raw control character")
    v = json.loads(text, parse_constant=no_constant, parse_int=number, parse_float=number, object_pairs_hook=no_duplicates)
    check_value(v)
    return v


def finite(v) -> bool:
    return isinstance(v, float) and math.isfinite(v)


def rows(data: bytes, where: str, bom_ok: bool = False) -> list[str]:
    """Lines as BufferedReader reads them. A CR not followed by LF is a line break there, so refuse it."""
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        raise Block(f"{where}: not UTF-8")
    if text.startswith("\ufeff"):
        if not bom_ok:
            raise Block(f"{where}: starts with a byte order mark")
        text = text[1:]
    if re.search(r"\r(?!\n)", text):
        raise Block(f"{where}: stray CR (a cut-off Windows line end)")
    out = text.split("\n")
    if out[-1] == "":
        out.pop()
    return [r[:-1] if r.endswith("\r") else r for r in out]


def joined(old: bytes, new: bytes) -> bytes:
    if not old.endswith(b"\n"):
        old += b"\r\n" if b"\r\n" in old or b"\r\n" in new else b"\n"
    return old + new


def identity_check():
    seen = {}

    def check(line, where):
        m = IDENTITY.fullmatch(line)
        if not m or units(m[1]) > LIMIT["name"] or re.search(r"[\x00-\x1f\x7f-\x9f]", m[1]) \
                or len(m[2]) > 19 or int(m[2]) <= 0 or len(m[4]) > 300:
            raise Block(f"{where}: malformed identity row")
        sid = float(int(m[2]))   # the server keeps SteamIDs as doubles
        if seen.setdefault(m[1], sid) != sid:
            raise Block(f"{where}: a name bound to two SteamIDs")
        return number(m[4])
    return check


def event_check(line, where):
    try:
        e = decode(line)
    except (ValueError, RecursionError):
        raise Block(f"{where}: malformed event row")
    if not isinstance(e, dict) or not finite(e.get("t")) or not isinstance(e.get("k"), str) or not e["k"]:
        raise Block(f"{where}: malformed event row")
    return e["t"]


def checker(name):
    return (identity_check(), "identity") if name == "identity.txt" else (event_check, "events")


def journal(name: str, old: bytes, new: bytes, stamp):
    """Both halves valid and non-empty, every new row strictly later than every old row, merged count in limit."""
    check, kind = checker(name)
    halves = []
    for root, data in (("legacy", old), ("current", new)):
        r = rows(data, f"{root} {name}")
        if not r:
            raise Block(f"{root} {name} is empty: restore it from a backup or decide by hand")
        halves.append(r)
    last_old = None
    for half, (root, r) in enumerate(zip(("legacy", "current"), halves)):
        for i, line in enumerate(r, 1):
            t = check(line, f"{root} {name} line {i}")
            if half == 0:
                last_old = t if last_old is None else max(last_old, t)
            elif t <= last_old:
                raise Block(f"current {name} line {i} is not later than the old root's last row: "
                            "writers overlapped, or an earlier apply already merged it")
    if sum(map(len, halves)) > LIMIT[kind]:
        raise Block(f"{name}: merged file would have more than {LIMIT[kind]} rows, which the mod refuses")
    merged = joined(old, new)
    if len(merged) >= LIMIT["journal_bytes"]:
        raise Block(f"{name}: merged file would be too large for the mod to append to")
    stamp.update(rows=[len(h) for h in halves])
    return merged, halves[0]


def seq(data: bytes, where: str) -> int:
    r = rows(data, where)
    if not r:
        return 0   # emptied by a crash mid-rewrite: Hordes.seqFile counts it as 0
    if len(r) != 1 or not re.fullmatch(r"[0-9]{1,10}", r[0], re.ASCII) or not 1 <= int(r[0]) < SEQ_MAX:
        raise Block(f"{where}: not a horde id the mod can use")
    return int(r[0])


def whole_ok(name: str, data: bytes, where: str):
    """The current file as Config / Hordes would read it back."""
    if SEQ.fullmatch(name):
        return seq(data, where)
    r = rows(data, where, bom_ok=name == "config.json")
    if len(data) > LIMIT["bytes"]:
        raise Block(f"{where}: larger than {LIMIT['bytes']} bytes")
    try:
        if name == "config.json":
            if len(r) > LIMIT["config_lines"] or not isinstance(decode("\n".join(r)), dict):
                raise ValueError("not an object")
            return
        if len(r) != 1 or not re.match(r"[ \t]*\[", r[0]):   # Hordes.lua marks: one line holding an array
            raise ValueError("not a one-line array")
        # D.str turns a \u escape above U+007F into its UTF-8 bytes, one char each: names would not compare as here
        if any(m[1] and int(m[1], 16) > 0x7F for m in re.finditer(r"\\(?:u([0-9a-fA-F]{4})|.)", r[0])):
            raise ValueError("escaped non-ASCII text")
        users = set()
        for m in decode(r[0]):
            if not isinstance(m, dict) or not isinstance(m.get("u"), str) or not isinstance(m.get("key"), str) \
                    or not all(finite(m.get(k)) for k in ("at", "x", "y", "z")) or m["u"] in users:
                raise ValueError("bad mark")
            users.add(m["u"])
    except (ValueError, RecursionError):
        raise Block(f"{where}: the mod would not read it")


def whole(name: str, old: bytes, new: bytes, old_mtime: float, new_mtime: float):
    """Keep the new root's file when it is one the mod reads back and it is the later one."""
    if old != new and old_mtime > new_mtime:
        raise Block(f"{name}: old root was changed after the new one (hand edit or a 42.22 run); pick one by hand")
    if old != new and old_mtime > time.time():   # the receipt apply writes now would look older than the old file
        raise Block(f"{name}: old root's file is dated in the future (clock); pick one by hand")
    n = whole_ok(name, new, f"current {name}")
    if SEQ.fullmatch(name) and n < seq(old, f"legacy {name}"):
        raise Block(f"{name}: horde id went back in the new root")


def receipt_text(current: Path, name: str, lines: list[str]) -> str:
    """Store.lua receipt: path, row count, fold of Util.hash over the rows (Kahlua's string.byte gives UTF-16 units)."""
    h = 0
    for line in lines:
        u16, lh = line.encode("utf-16-le"), 0
        for i in range(0, len(u16), 2):
            lh = (lh * 31 + int.from_bytes(u16[i:i + 2], "little")) % 4294967296
        h = (h * 31 + lh) % 4294967296
    return f"MinidoracatQuest/{current.name}/{name}\t{len(lines)}\t{h}"


def is_journal(name: str) -> bool:
    return name == "identity.txt" or bool(EVENTS.fullmatch(name))


def receipt_ok(current: Path, name: str, receipt: bytes, new: bytes | None, legacy: bytes | None):
    """Store.lua source/readPrivate: one line '<path>\\t<n>\\t<hash>' over the first n rows; the whole file must still load."""
    where = f"current {name}{RECEIPT}"
    if new is None:
        raise Block(f"{where} has no {name} next to it: the mod refuses the file")
    r = rows(receipt, where)
    m = re.fullmatch(r".*\t([0-9]{1,10})\t[0-9]{1,10}", r[0], re.ASCII) if len(r) == 1 else None
    lines = rows(new, f"current {name}", bom_ok=name == "config.json")
    n = int(m[1]) if m else -1
    if not m or n > len(lines) or (n > 0) != is_journal(name) or r[0] != receipt_text(current, name, lines[:n]):
        raise Block(f"{where} does not match: the mod refuses the file")
    if is_journal(name):
        check, kind = checker(name)
        if len(lines) > LIMIT[kind] or len(new) >= LIMIT["journal_bytes"]:
            raise Block(f"current {name}: more rows or bytes than the mod reads")
        for i, line in enumerate(lines, 1):
            check(line, f"current {name} line {i}")
        if legacy is not None and rows(legacy, f"legacy {name}") != lines[:n]:
            raise Block(f"legacy {name} changed after the new version adopted it (rollback rows would be ignored)")
    elif not OUTPUTS.fullmatch(name):
        whole_ok(name, new, f"current {name}")


def check_roots(legacy: Path, current: Path, *outs: Path):
    for p in (legacy, current):
        if not p.is_dir() or p.is_symlink():
            sys.exit(f"{p} is not a directory")
    if legacy.resolve() == current.resolve() or legacy.samefile(current):
        sys.exit("--legacy and --current are the same directory")
    # both roots of ONE server in ONE Zomboid folder: a receipt vouches for the legacy rows, so they must be its own
    # resolve() gives the on-disk spelling, so compare exactly: Prod and prod may be two servers.
    # The name is not checked against Store.serverKey's %w: Python and the game's Java disagree on some letters,
    # and a folder the game never uses is never read, receipt or not.
    lo, cu = legacy.resolve(strict=True), current.resolve(strict=True)
    names = lambda p, n: [x.name for x in list(p.parents)[:n]]   # noqa: E731
    if lo.name != cu.name \
            or names(lo, 2) != ["MinidoracatQuest", "Lua"] \
            or names(cu, 3) != ["MinidoracatQuest", "minidoracatquestfor42", "mod_storage"] \
            or not lo.parents[2].samefile(cu.parents[3]):
        sys.exit("--legacy and --current must be <Zomboid>/Lua/MinidoracatQuest/<server> and "
                 "<Zomboid>/mod_storage/minidoracatquestfor42/MinidoracatQuest/<server> of the same server")
    for o in outs:
        r = o.resolve()
        for p in (legacy.resolve(), current.resolve()):
            if r == p or p in r.parents or r in p.parents:
                sys.exit(f"{o} overlaps {p}")
        if o.exists() and (not o.is_dir() or any(o.iterdir())):
            sys.exit(f"{o} must be a new or empty directory")


def analyse(legacy: Path, current: Path):
    """[(item, merged bytes or None, receipt text or None)] for every file in the new root; BLOCKs go into the items."""
    out = []
    names = sorted(p.name for p in current.iterdir())
    data_names = [n for n in names if not n.endswith(RECEIPT)]
    orphans = [n[: -len(RECEIPT)] for n in names if n.endswith(RECEIPT) and n[: -len(RECEIPT)] not in names]
    for name in data_names + orphans:
        old, new, rec = legacy / name, current / name, current / (name + RECEIPT)
        item, merged, stamp = {"name": name}, None, None
        try:
            for p in (old, new, rec):
                if p.is_symlink() or (p.exists() and not p.is_file()):
                    raise Block(f"{p.name} is a link or not a regular file")
            nb = new.read_bytes() if new.exists() else None
            ob = old.read_bytes() if old.exists() else None
            item["new_sha256"] = None if nb is None else hashlib.sha256(nb).hexdigest()
            if ob is not None:
                item["old_sha256"] = hashlib.sha256(ob).hexdigest()
            if rec.exists():
                rb = rec.read_bytes()
                item["receipt_sha256"] = hashlib.sha256(rb).hexdigest()
                receipt_ok(current, name, rb, nb, ob)
                if ob is not None and ob != nb and not is_journal(name) and old.stat().st_mtime > rec.stat().st_mtime:
                    raise Block(f"legacy {name} changed after the new version adopted it (rollback writes would be ignored)")
                item["action"] = "none"
            elif ob is None or OUTPUTS.fullmatch(name):
                item["action"] = "none"   # only in the new root, or written by the mod and never read back
            elif is_journal(name):
                merged, old_rows = journal(name, ob, nb, item)
                item["action"], item["merged_sha256"] = "merge", hashlib.sha256(merged).hexdigest()
                stamp = receipt_text(current, name, old_rows)
            elif name in ("config.json", "marks.json") or SEQ.fullmatch(name):
                whole(name, ob, nb, old.stat().st_mtime, new.stat().st_mtime)
                item["action"], stamp = "keep-new", receipt_text(current, name, [])
            else:
                raise Block(f"{name}: unknown file in both roots")
        except (Block, ValueError, OverflowError, RecursionError) as e:
            item["action"] = "BLOCK"
            item["reason"] = str(e) if isinstance(e, Block) else f"{name}: a value the mod cannot read ({type(e).__name__})"
            merged = stamp = None
        out.append((item, merged, stamp))
    return out


def plan(args) -> int:
    legacy, current, out = Path(args.legacy), Path(args.current), Path(args.out)
    check_roots(legacy, current, out)
    legacy, current = legacy.resolve(), current.resolve()   # receipts name the server folder: "--current ." must work
    (out / "files").mkdir(parents=True, exist_ok=True)
    result = analyse(legacy, current)
    for item, merged, _ in result:
        if merged is not None:
            (out / "files" / item["name"]).write_bytes(merged)   # for review only; apply recomputes
    items = [i for i, _, _ in result]
    blocked = sum(i["action"] == "BLOCK" for i in items)
    doc = {"legacy": str(legacy.resolve()), "current": str(current.resolve()), "blocked": blocked, "items": items}
    (out / "plan.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    for it in items:
        if it["action"] != "none":
            print(f"{it['action']:9} {it['name']}" + (f"  {it['reason']}" if "reason" in it else ""))
    print(f"{len(items)} files in the new root, {blocked} BLOCK -> {out / 'plan.json'}")
    return 2 if blocked else 0


def put(path: Path, data: bytes, like: Path):
    """Write next to the target, then swap it in: an exclusive temp file, the target's permission bits, fsync, read back."""
    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".upgrade", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if hasattr(os, "chown"):   # POSIX: the target's group first, while mkstemp's owner-only bits still hold
            os.chown(tmp, -1, like.stat().st_gid)
        shutil.copymode(like, tmp)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    if path.read_bytes() != data:
        raise OSError(f"{path} reads back different bytes")


def apply(args) -> int:
    doc = json.loads(Path(args.plan).read_text(encoding="utf-8"))
    legacy, current, backup = Path(doc["legacy"]), Path(doc["current"]), Path(args.backup)
    check_roots(legacy, current, backup)
    legacy, current = legacy.resolve(), current.resolve()
    if doc.get("blocked") or any(i.get("action") not in ("none", "merge", "keep-new") for i in doc["items"]):
        sys.exit("plan has BLOCK items; resolve them and run plan again")
    # the server must be stopped: recompute from the roots, and it must be exactly what plan saw
    result = analyse(legacy, current)
    if [i for i, _, _ in result] != doc["items"]:
        sys.exit("the roots changed since plan; stop the server and plan again")
    todo = [(i, m, s) for i, m, s in result if i["action"] != "none"]
    if hasattr(os, "geteuid"):   # POSIX: a file replaced by another account would end up owned by it
        for p in [current] + [current / i["name"] for i, _, _ in todo]:
            if p.stat().st_uid != os.geteuid():
                sys.exit(f"{p} belongs to another account: run apply as that account")
    (backup / "current").mkdir(parents=True)
    with (backup / "apply-log.txt").open("a", encoding="utf-8") as log:
        def step(text):
            log.write(text + "\n")
            log.flush()
            os.fsync(log.fileno())

        for item, merged, stamp in todo:
            name, target = item["name"], current / item["name"]
            if merged is not None:
                original = target.read_bytes()
                step(f"backup current/{name} sha256={item['new_sha256']}")
                put(backup / "current" / name, original, target)
                step(f"replace current/{name} sha256={item['merged_sha256']}")
                put(target, merged, target)
            step(f"receipt current/{name}{RECEIPT}")
            put(current / (name + RECEIPT), (stamp + "\n").encode("utf-8"), target)   # last: without it the mod still refuses
            print(f"{item['action']:9} {name}")
        step("done")
    print(f"done; the old root is unchanged, replaced files are in {backup / 'current'}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("plan")
    p.add_argument("--legacy", required=True)
    p.add_argument("--current", required=True)
    p.add_argument("--out", required=True)
    a = sub.add_parser("apply")
    a.add_argument("--plan", required=True)
    a.add_argument("--backup", required=True)
    args = ap.parse_args()
    return plan(args) if args.cmd == "plan" else apply(args)


if __name__ == "__main__":
    sys.stdout.reconfigure(errors="backslashreplace")   # a path the console code page lacks must not fail apply after it wrote
    sys.exit(main())
