# /// script
# requires-python = ">=3.11"
# ///
# -*- coding: utf-8 -*-
"""42.23 升級前合併兩個私檔根：舊版 Quest 已經在 42.23 上跑過時用。

舊版（42.22.2-0.10.0 以前）在 42.23 上用 getFileWriter，會把同名檔寫進
mod_storage 根：追加檔（identity.txt、events-*.json）只剩升級後的幾列，
整檔（config.json、marks.json、horde-seq-*.txt）是升級後的新內容。新版遇到
兩根同名、沒有收據的檔一律拒用，所以要先停服、用本工具合併。

用法（伺服器停著、兩根都已備份；本工具只讀兩根，plan 只寫 --out）：
    uv run scripts/upgrade_roots.py plan --legacy <Zomboid/Lua/MinidoracatQuest/<伺服器名>>
        --current <Zomboid/mod_storage/minidoracatquestfor42/MinidoracatQuest/<伺服器名>> --out <新目錄>
    uv run scripts/upgrade_roots.py apply --plan <out>/plan.json --backup <新目錄>

plan 退出碼：0＝全部可自動處理，2＝有 BLOCK（看 plan.json 的 reason，人工決定前不要 apply）。
apply 先核對兩根每個檔的 sha256 仍與 plan 相同，再寫合併檔、把舊根同名檔搬到 --backup；不刪任何檔。
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sys
from pathlib import Path

OUTPUTS = re.compile(r"^(defaults\.json|status\.json|report-\d{4}-\d{2}-\d{2}\.json)$")
EVENTS = re.compile(r"^events-\d{8}\.json$")
SEQ = re.compile(r"^horde-seq-[12]\.txt$")
IDENTITY = re.compile(r"^1\tbind\t([^\t]+)\t(\d+)\t([^\t]+)\t(\d+)$")   # Identity.lua applyLine


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def rows(data: bytes, bom_ok: bool = False) -> list[str]:
    """Lines the way BufferedReader sees them; the last row may lack its newline."""
    text = data.decode("utf-8")   # UnicodeDecodeError -> BLOCK; the game would read U+FFFD
    if text.startswith("\ufeff") and not bom_ok:
        raise ValueError("BOM in a journal")
    out = text.split("\n")
    if out and out[-1] == "":
        out.pop()
    return [r[:-1] if r.endswith("\r") else r for r in out]


def joined(old: bytes, new: bytes) -> bytes:
    if old and not old.endswith(b"\n"):
        old += b"\r\n" if b"\r\n" in old or b"\r\n" in new else b"\n"
    return old + new


def identity(old: bytes, new: bytes):
    seen, last_old = {}, 0
    for i, part in enumerate((old, new)):
        for r in rows(part):
            m = IDENTITY.match(r)
            if not m or len(m[1]) > 64 or re.search(r"[\x00-\x1f\x7f]", m[1]) or len(m[2]) > 19 or int(m[2]) <= 0:
                return None, f"malformed identity row: {r[:80]!r}"
            sid, at = float(int(m[2])), int(m[4])   # the server keeps SteamIDs as doubles
            if m[1] in seen and seen[m[1]] != sid:
                return None, f"name {m[1]!r} bound to two SteamIDs"
            seen[m[1]] = sid
            if i == 0:
                last_old = max(last_old, at)
            elif at < last_old:
                return None, "a new-root row is older than the newest old-root row: writers overlapped"
    return joined(old, new), None


def events(old: bytes, new: bytes):
    last_old = None
    for i, part in enumerate((old, new)):
        for r in rows(part):
            try:
                e = json.loads(r)
            except ValueError:
                return None, f"malformed event row: {r[:80]!r}"
            if not isinstance(e, dict) or not isinstance(e.get("t"), (int, float)) or not isinstance(e.get("k"), str) or not e["k"]:
                return None, f"malformed event row: {r[:80]!r}"
            if i == 0:
                last_old = e["t"] if last_old is None else max(last_old, e["t"])
            elif last_old is not None and e["t"] < last_old:
                return None, "a new-root event is older than the newest old-root event: writers overlapped"
    return joined(old, new), None


def whole(name: str, old: Path, new: Path):
    if old.stat().st_mtime > new.stat().st_mtime:
        return "old root was changed after the new one (hand edit or a 42.22 run); pick one by hand"
    text = rows(new.read_bytes(), True)
    if SEQ.match(name):
        o, n = rows(old.read_bytes(), True), text
        if len(o) != 1 or len(n) != 1 or not o[0].isdigit() or not n[0].isdigit() or int(n[0]) < int(o[0]):
            return "horde id did not grow in the new root"
        return None
    try:
        value = json.loads("\n".join(text).lstrip("\ufeff"))
    except ValueError:
        return "new-root file is not valid JSON"
    if not isinstance(value, dict if name == "config.json" else list):
        return "new-root file has the wrong JSON type"
    return None


def plan(args) -> int:
    legacy, current, out = Path(args.legacy), Path(args.current), Path(args.out)
    if out.exists() and any(out.iterdir()):
        sys.exit(f"--out {out} is not empty")
    (out / "files").mkdir(parents=True, exist_ok=True)
    items, blocked = [], 0
    names = sorted(p.name for p in current.iterdir() if p.is_file()) if current.is_dir() else []
    for name in names:
        if name.endswith(".migrated.txt"):
            continue
        old, new = legacy / name, current / name
        receipt = current / (name + ".migrated.txt")
        item = {"name": name, "new_sha256": sha(new)}
        if not old.exists():
            item["action"] = "none"
        else:
            item["old_sha256"] = sha(old)
            merged, reason = None, None
            try:
                if receipt.exists():
                    if old.stat().st_mtime > receipt.stat().st_mtime:
                        reason = "old root changed after the new version adopted it (rollback writes would be ignored)"
                    else:
                        item["action"] = "none"
                elif OUTPUTS.match(name):
                    item["action"] = "none"   # written by the mod, never read back
                elif name == "identity.txt":
                    merged, reason = identity(old.read_bytes(), new.read_bytes())
                elif EVENTS.match(name):
                    merged, reason = events(old.read_bytes(), new.read_bytes())
                elif name in ("config.json", "marks.json") or SEQ.match(name):
                    reason = whole(name, old, new)
                    if not reason:
                        item["action"] = "keep-new"
                else:
                    reason = "unknown file"
            except (ValueError, UnicodeDecodeError) as e:
                reason = f"unreadable: {e}"
            if reason:
                item["action"], item["reason"] = "BLOCK", reason
                blocked += 1
            elif merged is not None:
                item["action"] = "merge"
                (out / "files" / name).write_bytes(merged)
                item["merged_sha256"] = hashlib.sha256(merged).hexdigest()
                item["rows"] = [len(rows(old.read_bytes())), len(rows(new.read_bytes()))]
            if item["action"] in ("merge", "keep-new"):
                item["move_old"] = True
        items.append(item)
    doc = {"legacy": str(legacy.resolve()), "current": str(current.resolve()), "blocked": blocked, "items": items}
    (out / "plan.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    for it in items:
        if it["action"] != "none":
            print(f"{it['action']:9} {it['name']}" + (f"  {it['reason']}" if "reason" in it else ""))
    print(f"{len(items)} same-name or new files, {blocked} BLOCK -> {out / 'plan.json'}")
    return 2 if blocked else 0


def apply(args) -> int:
    plan_path = Path(args.plan)
    doc = json.loads(plan_path.read_text(encoding="utf-8"))
    if doc["blocked"]:
        sys.exit("plan has BLOCK items; resolve them and run plan again")
    legacy, current, backup = Path(doc["legacy"]), Path(doc["current"]), Path(args.backup)
    if backup.exists() and any(backup.iterdir()):
        sys.exit(f"--backup {backup} is not empty")
    for it in doc["items"]:   # the server must be stopped: nothing may have changed since plan
        if sha(current / it["name"]) != it["new_sha256"] or ("old_sha256" in it and sha(legacy / it["name"]) != it["old_sha256"]):
            sys.exit(f"{it['name']} changed since plan; stop the server and plan again")
    backup.mkdir(parents=True, exist_ok=True)
    for it in doc["items"]:
        if it["action"] == "merge":
            src = plan_path.parent / "files" / it["name"]
            if sha(src) != it["merged_sha256"]:
                sys.exit(f"merged {it['name']} changed since plan")
            tmp = current / (it["name"] + ".upgrade-tmp")
            shutil.copyfile(src, tmp)
            os.replace(tmp, current / it["name"])
        if it.get("move_old"):
            shutil.move(str(legacy / it["name"]), str(backup / it["name"]))
            print(f"{it['action']:9} {it['name']}  old copy -> {backup / it['name']}")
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
