# /// script
# requires-python = ">=3.11"
# ///
# -*- coding: utf-8 -*-
"""42.23 升級前合併兩個私檔根：舊版 Quest 已經在 42.23 上跑過時用。

舊版（42.22.2-0.10.0 以前）在 42.23 上用 getFileWriter，會把同名檔寫進
mod_storage 根：追加檔（identity.txt、events-*.json）只剩升級後的幾列，
整檔（config.json、marks.json、horde-seq-*.txt）是升級後的新內容。新版遇到
兩根同名、沒有收據的檔一律拒用，所以要先停服、用本工具合併。

用法（伺服器停著、兩根都已備份）：
    uv run scripts/upgrade_roots.py plan --legacy <Zomboid/Lua/MinidoracatQuest/<伺服器名>>
        --current <Zomboid/mod_storage/minidoracatquestfor42/MinidoracatQuest/<伺服器名>> --out <新目錄>
    uv run scripts/upgrade_roots.py apply --plan <out>/plan.json --backup <新目錄>

plan 只讀兩根、只寫 --out（plan.json 與 files/ 下的合併結果，含私密綁定，別外流）。
退出碼：0＝全部可自動處理，2＝有 BLOCK（看 plan.json 的 reason，人工處理後重跑 plan）。
apply 先照兩根現況重算一次，和 plan.json 逐項一致才動手；不刪任何檔：
    現根被改寫的檔先複製到 <backup>/current/，舊根同名檔搬到 <backup>/legacy/，每一步記在 <backup>/apply-log.txt。
中途失敗時照 apply-log.txt 把 <backup>/current/ 的檔放回現根、<backup>/legacy/ 的檔放回舊根，再重跑 plan。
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
from pathlib import Path

OUTPUTS = re.compile(r"(defaults\.json|status\.json|report-[0-9]{4}-[0-9]{2}-[0-9]{2}\.json)", re.ASCII)
EVENTS = re.compile(r"events-[0-9]{8}\.json", re.ASCII)
SEQ = re.compile(r"horde-seq-[12]\.txt", re.ASCII)
IDENTITY = re.compile(r"1\tbind\t([^\t]+)\t([0-9]+)\t([^\t]+)\t([0-9]+)", re.ASCII)   # Identity.lua applyLine
RECEIPT = ".migrated.txt"
# Identity.lua I.load, EventLog.lua flush, Config.lua fileRead, Hordes.lua marks, Contract.lua LIMIT
LIMIT = {"identity": 200000, "events": 1000000, "config_lines": 100000, "bytes": 1000000, "depth": 16, "name": 64}
SEQ_MAX = 4294967295   # Hordes.plan refuses ids from here on


class Block(Exception):
    pass


def units(s: str) -> int:
    return len(s.encode("utf-16-le")) // 2   # Kahlua strings are Java strings: # counts UTF-16 units


def no_constant(name):
    raise ValueError(name)


def depth(v, d=1) -> int:
    if isinstance(v, dict):
        return max([d] + [depth(x, d + 1) for x in v.values()])
    if isinstance(v, list):
        return max([d] + [depth(x, d + 1) for x in v])
    return d


def decode(text: str):
    """Util.decode: no NaN/Infinity, nesting at most 16."""
    v = json.loads(text, parse_constant=no_constant)
    if depth(v) > LIMIT["depth"]:
        raise ValueError("too deeply nested")
    return v


def finite(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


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


def journal(kind: str, name: str, old: bytes, new: bytes, check, stamp):
    """Both halves valid and non-empty, every new row strictly later than every old row, merged count in limit."""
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
    stamp.update(rows=[len(h) for h in halves])
    return joined(old, new)


def identity_check():
    seen = {}

    def check(line, where):
        m = IDENTITY.fullmatch(line)
        if not m or units(m[1]) > LIMIT["name"] or re.search(r"[\x00-\x1f\x7f-\x9f]", m[1]) \
                or len(m[2]) > 19 or int(m[2]) <= 0 or not math.isfinite(float(m[4])):
            raise Block(f"{where}: malformed identity row")
        sid = float(int(m[2]))   # the server keeps SteamIDs as doubles
        if seen.setdefault(m[1], sid) != sid:
            raise Block(f"{where}: a name bound to two SteamIDs")
        return float(m[4])
    return check


def event_check(line, where):
    try:
        e = decode(line)
    except ValueError:
        raise Block(f"{where}: malformed event row")
    if not isinstance(e, dict) or not finite(e.get("t")) or not isinstance(e.get("k"), str) or not e["k"]:
        raise Block(f"{where}: malformed event row")
    return e["t"]


def whole(name: str, old: bytes, new: bytes, old_mtime: float, new_mtime: float):
    """Keep the new root's file when it is one the mod reads back and it is the later one."""
    if SEQ.fullmatch(name):
        o, n = (seq(d, f"{r} {name}") for r, d in (("legacy", old), ("current", new)))
        if n < o:
            raise Block(f"{name}: horde id went back in the new root")
        return
    if old != new and old_mtime > new_mtime:
        raise Block(f"{name}: old root was changed after the new one (hand edit or a 42.22 run); pick one by hand")
    where = f"current {name}"
    r = rows(new, where, bom_ok=name == "config.json")
    if len(new) > LIMIT["bytes"]:
        raise Block(f"{where}: larger than {LIMIT['bytes']} bytes")
    try:
        if name == "config.json":
            if len(r) > LIMIT["config_lines"] or not isinstance(decode("\n".join(r)), dict):
                raise ValueError("not an object")
            return
        if len(r) != 1 or not re.match(r"[ \t]*\[", r[0]):   # Hordes.lua marks: one line holding an array
            raise ValueError("not a one-line array")
        users = set()
        for m in decode(r[0]):
            if not isinstance(m, dict) or not isinstance(m.get("u"), str) or not isinstance(m.get("key"), str) \
                    or not all(finite(m.get(k)) for k in ("at", "x", "y", "z")) or m["u"] in users:
                raise ValueError("bad mark")
            users.add(m["u"])
    except ValueError:
        raise Block(f"{where}: the mod would not read it")


def seq(data: bytes, where: str) -> int:
    r = rows(data, where)
    if not r:
        return 0   # emptied by a crash mid-rewrite: Hordes.seqFile counts it as 0
    if len(r) != 1 or not re.fullmatch(r"[0-9]+", r[0], re.ASCII) or not 1 <= int(r[0]) < SEQ_MAX:
        raise Block(f"{where}: not a horde id the mod can use")
    return int(r[0])


def receipt_ok(current: Path, name: str, receipt: bytes, new: bytes | None, legacy: bytes | None) -> str:
    """Store.lua source/readPrivate: one line '<path>\\t<n>\\t<hash>' over the first n adopted rows."""
    where = f"current {name}{RECEIPT}"
    if new is None:
        raise Block(f"{where} has no {name} next to it: the mod refuses the file")
    r = rows(receipt, where)
    m = re.fullmatch(r"(.*)\t([0-9]+)\t[0-9]+", r[0], re.ASCII) if len(r) == 1 else None
    is_journal = name == "identity.txt" or EVENTS.fullmatch(name)
    lines = rows(new, f"current {name}", bom_ok=name == "config.json")
    n = int(m[2]) if m else -1
    if not m or n > len(lines) or (n > 0) != bool(is_journal):
        raise Block(f"{where} does not match: the mod refuses the file")
    h = 0
    for line in lines[:n]:   # Util.hash per line; Kahlua's string.byte gives UTF-16 units
        u16, lh = line.encode("utf-16-le"), 0
        for i in range(0, len(u16), 2):
            lh = (lh * 31 + int.from_bytes(u16[i:i + 2], "little")) % 4294967296
        h = (h * 31 + lh) % 4294967296
    if r[0] != f"MinidoracatQuest/{current.name}/{name}\t{n}\t{h}":
        raise Block(f"{where} does not match: the mod refuses the file")
    if legacy is not None and is_journal and rows(legacy, f"legacy {name}") != lines[:n]:
        raise Block(f"legacy {name} changed after the new version adopted it (rollback rows would be ignored)")
    return "none"


def check_roots(legacy: Path, current: Path, *outs: Path):
    for p in (legacy, current):
        if not p.is_dir() or p.is_symlink():
            sys.exit(f"{p} is not a directory")
    if legacy.resolve() == current.resolve() or legacy.samefile(current):
        sys.exit("--legacy and --current are the same directory")
    for o in outs:
        r = o.resolve()
        for p in (legacy.resolve(), current.resolve()):
            if r == p or p in r.parents or r in p.parents:
                sys.exit(f"{o} overlaps {p}")
        if o.exists() and (not o.is_dir() or any(o.iterdir())):
            sys.exit(f"{o} must be a new or empty directory")


def analyse(legacy: Path, current: Path):
    """[(item, merged bytes or None)] for every file in the new root; raises nothing, BLOCKs go into the items."""
    out = []
    names = sorted(p.name for p in current.iterdir())
    data_names = [n for n in names if not n.endswith(RECEIPT)]
    orphans = [n[: -len(RECEIPT)] for n in names if n.endswith(RECEIPT) and n[: -len(RECEIPT)] not in names]
    for name in data_names + orphans:
        old, new, rec = legacy / name, current / name, current / (name + RECEIPT)
        item, merged = {"name": name}, None
        try:
            for p in (old, new, rec):
                if p.is_symlink() or (p.exists() and not p.is_file()):
                    raise Block(f"{p} is a link or not a regular file")
            nb = new.read_bytes() if new.exists() else None
            ob = old.read_bytes() if old.exists() else None
            item["new_sha256"] = None if nb is None else hashlib.sha256(nb).hexdigest()
            if ob is not None:
                item["old_sha256"] = hashlib.sha256(ob).hexdigest()
            if rec.exists():
                rb = rec.read_bytes()
                item["receipt_sha256"] = hashlib.sha256(rb).hexdigest()
                item["action"] = receipt_ok(current, name, rb, nb, ob)
                if ob is not None and not (name == "identity.txt" or EVENTS.fullmatch(name)) \
                        and old.stat().st_mtime > rec.stat().st_mtime:
                    raise Block(f"legacy {name} changed after the new version adopted it (rollback writes would be ignored)")
            elif ob is None or OUTPUTS.fullmatch(name):
                item["action"] = "none"   # only in the new root, or written by the mod and never read back
            elif name == "identity.txt":
                merged = journal("identity", name, ob, nb, identity_check(), item)
            elif EVENTS.fullmatch(name):
                merged = journal("events", name, ob, nb, event_check, item)
            elif name in ("config.json", "marks.json") or SEQ.fullmatch(name):
                whole(name, ob, nb, old.stat().st_mtime, new.stat().st_mtime)
                item["action"] = "keep-new"
            else:
                raise Block(f"{name}: unknown file in both roots")
            if merged is not None:
                item["action"], item["merged_sha256"] = "merge", hashlib.sha256(merged).hexdigest()
        except Block as e:
            item["action"], item["reason"] = "BLOCK", str(e)
            merged = None
        out.append((item, merged))
    return out


def plan(args) -> int:
    legacy, current, out = Path(args.legacy), Path(args.current), Path(args.out)
    check_roots(legacy, current, out)
    (out / "files").mkdir(parents=True, exist_ok=True)
    result = analyse(legacy, current)
    for item, merged in result:
        if merged is not None:
            (out / "files" / item["name"]).write_bytes(merged)   # for review only; apply recomputes
    items = [i for i, _ in result]
    blocked = sum(i["action"] == "BLOCK" for i in items)
    doc = {"legacy": str(legacy.resolve()), "current": str(current.resolve()), "blocked": blocked, "items": items}
    (out / "plan.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    for it in items:
        if it["action"] != "none":
            print(f"{it['action']:9} {it['name']}" + (f"  {it['reason']}" if "reason" in it else ""))
    print(f"{len(items)} files in the new root, {blocked} BLOCK -> {out / 'plan.json'}")
    return 2 if blocked else 0


def apply(args) -> int:
    doc = json.loads(Path(args.plan).read_text(encoding="utf-8"))
    legacy, current, backup = Path(doc["legacy"]), Path(doc["current"]), Path(args.backup)
    check_roots(legacy, current, backup)
    if doc.get("blocked") or any(i.get("action") not in ("none", "merge", "keep-new") for i in doc["items"]):
        sys.exit("plan has BLOCK items; resolve them and run plan again")
    # the server must be stopped: recompute from the roots, and it must be exactly what plan saw
    result = analyse(legacy, current)
    if [i for i, _ in result] != doc["items"]:
        sys.exit("the roots changed since plan; stop the server and plan again")
    (backup / "current").mkdir(parents=True)
    (backup / "legacy").mkdir()
    log = (backup / "apply-log.txt").open("a", encoding="utf-8")

    def step(text):
        log.write(text + "\n")
        log.flush()
        os.fsync(log.fileno())

    for item, merged in result:
        name = item["name"]
        if item["action"] == "none":
            continue
        if merged is not None:
            shutil.copy2(current / name, backup / "current" / name)
            step(f"copied current/{name} -> backup/current/{name}")
            fd, tmp = tempfile.mkstemp(prefix=f".{name}.", suffix=".upgrade", dir=current)
            try:
                with os.fdopen(fd, "wb") as f:
                    f.write(merged)
                    f.flush()
                    os.fsync(f.fileno())
                os.replace(tmp, current / name)
            except BaseException:
                os.unlink(tmp)
                raise
            step(f"replaced current/{name} with the merged file")
        shutil.move(str(legacy / name), str(backup / "legacy" / name))
        step(f"moved legacy/{name} -> backup/legacy/{name}")
        print(f"{item['action']:9} {name}")
    step("done")
    log.close()
    print(f"done; old copies in {backup}")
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
    sys.exit(main())
