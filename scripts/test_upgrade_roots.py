# /// script
# requires-python = ">=3.11"
# ///
"""uv run scripts/test_upgrade_roots.py：upgrade_roots.py 的合併與阻擋條件。"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).with_name("upgrade_roots.py")
A = "1\tbind\tAda\t76561198000000032\tLOGIN\t100"
B = "1\tbind\tBo\t76561198000000096\tNEWGAME\t200"
C = "1\tbind\tCyd\t76561198000000160\tNEWGAME\t300"
DAY = "events-20261214.json"
MARK = '[{"u":"Ada","key":"k1","at":5,"x":1,"y":2,"z":0}]'


def receipt(server, name, lines):
    """Store.lua receipt: path, row count, fold of Util.hash over UTF-16 units (Kahlua strings)."""
    h = 0
    for line in lines:
        u16, lh = line.encode("utf-16-le"), 0
        for i in range(0, len(u16), 2):
            lh = (lh * 31 + int.from_bytes(u16[i:i + 2], "little")) % 4294967296
        h = (h * 31 + lh) % 4294967296
    return f"MinidoracatQuest/{server}/{name}\t{len(lines)}\t{h}\n"


def run(*args):
    return subprocess.run([sys.executable, str(TOOL), *map(str, args)], capture_output=True, text=True)


class UpgradeRoots(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.old, self.new = self.tmp / "Lua" / "srv", self.tmp / "mod_storage" / "srv"
        self.old.mkdir(parents=True); self.new.mkdir(parents=True)

    def put(self, root, name, text, mtime=None):
        p = root / name
        p.write_bytes(text.encode("utf-8"))
        if mtime is not None:
            os.utime(p, (mtime, mtime))

    def interleaved(self):
        # what 0.10.0 leaves after running on 42.23: appended suffixes and whole-file rewrites in the new root
        self.put(self.old, "identity.txt", f"{A}\r\n{B}\r\n", 1000)
        self.put(self.new, "identity.txt", f"{C}\n", 2000)
        self.put(self.old, DAY, '{"t":1,"k":"A"}\n{"t":2,"k":"B"}', 1000)   # last row without a newline
        self.put(self.new, DAY, '{"t":3,"k":"C"}\n', 2000)
        self.put(self.old, "config.json", '{"exchange":{"perDay":7}}', 1000)
        self.put(self.new, "config.json", '\ufeff{"exchange":{"perDay":9}}', 2000)
        self.put(self.old, "marks.json", "[]", 1000)
        self.put(self.new, "marks.json", MARK, 2000)
        self.put(self.old, "horde-seq-1.txt", "60\n", 1000)
        self.put(self.new, "horde-seq-1.txt", "62\n", 2000)
        self.put(self.new, "horde-seq-2.txt", "61\n", 2000)
        for name in ("defaults.json", "status.json"):
            self.put(self.old, name, "{}", 1000)
            self.put(self.new, name, '{"x":1}', 2000)
        self.put(self.old, "events-20261213.json", '{"t":0,"k":"Z"}\n', 900)

    def plan(self):
        out = self.tmp / "plan"
        r = run("plan", "--legacy", self.old, "--current", self.new, "--out", out)
        return r, json.loads((out / "plan.json").read_text(encoding="utf-8")), out

    def test_merge_then_apply(self):
        self.interleaved()
        r, doc, out = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        acts = {i["name"]: i["action"] for i in doc["items"]}
        self.assertEqual(acts["identity.txt"], "merge")
        self.assertEqual(acts[DAY], "merge")
        self.assertEqual(acts["config.json"], "keep-new")
        self.assertEqual(acts["marks.json"], "keep-new")
        self.assertEqual(acts["horde-seq-1.txt"], "keep-new")
        self.assertEqual(acts["horde-seq-2.txt"], "none")
        self.assertEqual(acts["status.json"], "none")
        before = (self.new / "identity.txt").read_bytes()
        r = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((self.new / "identity.txt").read_bytes(), f"{A}\r\n{B}\r\n{C}\n".encode())
        self.assertEqual((self.new / DAY).read_bytes(), b'{"t":1,"k":"A"}\n{"t":2,"k":"B"}\n{"t":3,"k":"C"}\n')
        self.assertEqual((self.tmp / "backup" / "current" / "identity.txt").read_bytes(), before)
        for name in ("identity.txt", DAY, "config.json", "marks.json", "horde-seq-1.txt"):
            self.assertFalse((self.old / name).exists(), name)
            self.assertTrue((self.tmp / "backup" / "legacy" / name).exists(), name)
        self.assertEqual([p.name for p in self.new.iterdir() if p.name.startswith(".")], [])   # no temp left
        # a second plan on the result has nothing left to merge
        out2 = self.tmp / "plan2"
        r = run("plan", "--legacy", self.old, "--current", self.new, "--out", out2)
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertTrue((self.old / "status.json").exists())          # never read back, left alone
        self.assertTrue((self.old / "events-20261213.json").exists())  # old-only days adopt on their own

    def snapshot(self):
        return {p.relative_to(self.tmp).as_posix(): p.read_bytes() for p in (self.tmp / "Lua").rglob("*") if p.is_file()} | \
            {p.relative_to(self.tmp).as_posix(): p.read_bytes() for p in (self.tmp / "mod_storage").rglob("*") if p.is_file()}

    def blocked(self, reason):
        before = self.snapshot()
        r, doc, out = self.plan()
        self.assertEqual(r.returncode, 2, r.stdout)
        self.assertIn(reason, " ".join(i.get("reason", "") for i in doc["items"]))
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertNotEqual(a.returncode, 0)
        self.assertEqual(self.snapshot(), before)

    def test_empty_half(self):
        self.put(self.old, "identity.txt", "")
        self.put(self.new, "identity.txt", C + "\n")
        self.blocked("is empty")

    def test_stray_cr(self):
        self.put(self.old, DAY, '{"t":1,"k":"A"}\r')   # a Windows line end cut after CR
        self.put(self.new, DAY, '{"t":3,"k":"C"}\r\n')
        self.blocked("stray CR")

    def test_event_values_lua_refuses(self):
        for bad in ('{"t":true,"k":"A"}', '{"t":NaN,"k":"A"}', '{"t":1e400,"k":"A"}', '{"t":1,"k":""}'):
            with self.subTest(bad=bad):
                self.put(self.old, DAY, bad + "\n")
                self.put(self.new, DAY, '{"t":3,"k":"C"}\n')
                self.blocked("malformed event row")
                shutil.rmtree(self.tmp / "plan")

    def test_identity_values_lua_refuses(self):
        long_name = "\U0001F600" * 33   # 66 UTF-16 units
        for bad in (A.replace("Ada", long_name), A.replace("000032", "０００"), A.replace("\t100", "\t" + "9" * 400)):
            with self.subTest(bad=bad[:20]):
                self.put(self.old, "identity.txt", A + "\n")
                self.put(self.new, "identity.txt", bad + "\n")
                self.blocked("malformed identity row")
                shutil.rmtree(self.tmp / "plan")

    def test_merged_rows_over_limit(self):
        self.put(self.old, "identity.txt", "".join(f"1\tbind\tu{i}\t76561198000000032\tLOGIN\t{i + 1}\n" for i in range(200000)))
        self.put(self.new, "identity.txt", "1\tbind\tlast\t76561198000000032\tLOGIN\t300000\n")
        self.blocked("more than 200000 rows")

    def test_already_merged(self):
        # apply replaced the new file, then stopped before moving the old one away
        self.put(self.old, DAY, '{"t":1,"k":"A"}\n')
        self.put(self.new, DAY, '{"t":1,"k":"A"}\n{"t":3,"k":"C"}\n')
        self.blocked("already merged")

    def test_whole_files_lua_refuses(self):
        cases = [("marks.json", '[{"u":"Ada"}]'), ("marks.json", "\ufeff" + MARK), ("marks.json", MARK[:-1] + "\n]"),
                 ("marks.json", "[" + MARK[1:-1] + "," + MARK[1:-1] + "]"), ("config.json", "\ufeff\ufeff{}"),
                 ("config.json", '{"a":NaN}'), ("horde-seq-1.txt", "0\n"), ("horde-seq-1.txt", "６２\n"),
                 ("horde-seq-1.txt", "4294967295\n")]
        for name, text in cases:
            with self.subTest(name=name, text=text[:12]):
                for p in list(self.old.iterdir()) + list(self.new.iterdir()):
                    p.unlink()
                self.put(self.old, name, "[]" if name == "marks.json" else "{}" if name == "config.json" else "1\n", 1000)
                self.put(self.new, name, text, 2000)
                self.blocked(name)
                shutil.rmtree(self.tmp / "plan")

    def test_receipts(self):
        # adopted by the new version earlier: the old copy is the receipt's prefix, nothing to do
        lines = ['{"t":1,"k":"老玩家"}']
        self.put(self.old, DAY, lines[0] + "\n")
        self.put(self.new, DAY, lines[0] + '\n{"t":3,"k":"C"}\n')
        self.put(self.new, DAY + ".migrated.txt", receipt("srv", DAY, lines))
        r, doc, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)
        self.assertEqual({i["name"]: i["action"] for i in doc["items"]}[DAY], "none")
        shutil.rmtree(self.tmp / "plan")
        # rows written to the old root after that (a rollback) would be ignored
        self.put(self.old, DAY, lines[0] + '\n{"t":2,"k":"R"}\n')
        self.blocked("rollback")

    def test_bad_or_orphan_receipt(self):
        self.put(self.new, "identity.txt.migrated.txt", receipt("srv", "identity.txt", [A]))
        self.blocked("has no identity.txt")
        shutil.rmtree(self.tmp / "plan")
        self.put(self.new, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt.migrated.txt", "torn")
        self.blocked("does not match")

    def test_bad_roots(self):
        self.interleaved()
        before = self.snapshot()
        for legacy, current in ((self.new, self.new), (self.tmp / "missing", self.new)):
            r = run("plan", "--legacy", legacy, "--current", current, "--out", self.tmp / "p")
            self.assertNotEqual(r.returncode, 0)
            self.assertNotIn(r.returncode, (0, 2))
        r = run("plan", "--legacy", self.old, "--current", self.new, "--out", self.new / "plan")
        self.assertNotIn(r.returncode, (0, 2))
        self.assertEqual(self.snapshot(), before)

    def test_plan_edited_or_roots_changed(self):
        self.interleaved()
        _, doc, out = self.plan()
        before = self.snapshot()
        doc["items"][0]["name"] = "../x"
        (out / "plan.json").write_text(json.dumps(doc), encoding="utf-8")
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertNotEqual(a.returncode, 0)
        self.assertEqual(self.snapshot(), before)
        shutil.rmtree(self.tmp / "plan")
        _, _, out = self.plan()
        self.put(self.new, "events-20261215.json", '{"t":9,"k":"late"}\n')   # the server was still running
        before = self.snapshot()
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup2")
        self.assertIn("changed since plan", a.stderr)
        self.assertEqual(self.snapshot(), before)

    def test_overlapping_writers(self):
        self.put(self.old, DAY, '{"t":5,"k":"A"}\n')
        self.put(self.new, DAY, '{"t":4,"k":"C"}\n')
        self.blocked("writers overlapped")

    def test_identity_shaped_like_a_live_server(self):
        # 478 old rows (CRLF), then 0.10.0 on 42.23 writes 3 rows into the new root with no name in common
        # (one of them a second name on an old player's Steam account), as on the live server 2026-12-15 00:19
        sids = [76561198000000032 + 64 * i for i in range(478)]
        self.put(self.old, "identity.txt", "".join(f"1\tbind\tu{i}\t{s}\tLOGIN\t{1000 + i}\r\n" for i, s in enumerate(sids)))
        fresh = [f"1\tbind\talt5\t{sids[5]}\tNEWGAME\t5000", "1\tbind\tnewbie\t76561198999999968\tNEWGAME\t5001",
                 "1\tbind\tnewbie2\t76561198999999904\tNEWGAME\t5002"]
        relogin = f"1\tbind\tu5\t{sids[5]}\tLOGIN\t5003"   # a known player again: same name, same SteamID
        for rows_new in (fresh, fresh + [relogin]):
            self.put(self.new, "identity.txt", "".join(r + "\n" for r in rows_new))
            r, doc, out = self.plan()
            self.assertEqual(r.returncode, 0, r.stdout)
            item = {i["name"]: i for i in doc["items"]}["identity.txt"]
            self.assertEqual((item["action"], item["rows"]), ("merge", [478, len(rows_new)]))
            merged = (out / "files" / "identity.txt").read_bytes().decode().splitlines()
            self.assertEqual((len(merged), merged[-len(rows_new):]), (478 + len(rows_new), rows_new))
            shutil.rmtree(self.tmp / "plan")
        # replay: the new root starts again from an old row (a copied or restored file) -> refuse
        self.put(self.new, "identity.txt", f"1\tbind\tu477\t{sids[477]}\tLOGIN\t1477\n" + "".join(r + "\n" for r in fresh))
        self.blocked("not later")
        shutil.rmtree(self.tmp / "plan")
        # someone else took a known name in the new root -> refuse, whatever the order
        self.put(self.new, "identity.txt", f"1\tbind\tu7\t76561198999999968\tLOGIN\t5000\n")
        self.blocked("two SteamIDs")

    def test_one_name_two_steam_ids(self):
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", A.replace("000032", "000096") + "\n")
        self.blocked("two SteamIDs")

    def test_old_settings_edited_later(self):
        self.put(self.old, "config.json", '{"a":1}', 3000)
        self.put(self.new, "config.json", "{}", 2000)
        self.blocked("pick one by hand")

    def test_horde_id_went_back(self):
        self.put(self.old, "horde-seq-2.txt", "70\n", 1000)
        self.put(self.new, "horde-seq-2.txt", "69\n", 2000)
        self.blocked("went back")

    def test_malformed_and_unknown(self):
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", "1\tbind\tBo\tnot-a-sid\tX\t1\n")
        self.put(self.old, "notes.txt", "a")
        self.put(self.new, "notes.txt", "b")
        self.blocked("malformed identity row")
        doc = json.loads((self.tmp / "plan" / "plan.json").read_text(encoding="utf-8"))
        self.assertTrue(any("unknown file" in i.get("reason", "") for i in doc["items"]))

    def test_files_changed_after_plan(self):
        self.interleaved()
        r, _, out = self.plan()
        self.assertEqual(r.returncode, 0)
        self.put(self.new, DAY, '{"t":3,"k":"C"}\n{"t":4,"k":"D"}\n', 2500)
        before = self.snapshot()
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertNotEqual(a.returncode, 0)
        self.assertIn("changed since plan", a.stderr)
        self.assertEqual(self.snapshot(), before)


if __name__ == "__main__":
    unittest.main()
