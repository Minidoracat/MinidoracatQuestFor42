# /// script
# requires-python = ">=3.11"
# ///
"""uv run scripts/test_upgrade_roots.py：upgrade_roots.py 的合併與阻擋條件。"""
import json
import os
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


def run(*args):
    return subprocess.run([sys.executable, str(TOOL), *map(str, args)], capture_output=True, text=True)


class UpgradeRoots(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.old, self.new = self.tmp / "Lua", self.tmp / "mod_storage"
        self.old.mkdir(); self.new.mkdir()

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
        self.put(self.new, "marks.json", '[{"u":"Ada"}]', 2000)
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
        r = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((self.new / "identity.txt").read_bytes(), f"{A}\r\n{B}\r\n{C}\n".encode())
        self.assertEqual((self.new / DAY).read_bytes(), b'{"t":1,"k":"A"}\n{"t":2,"k":"B"}\n{"t":3,"k":"C"}\n')
        for name in ("identity.txt", DAY, "config.json", "marks.json", "horde-seq-1.txt"):
            self.assertFalse((self.old / name).exists(), name)
            self.assertTrue((self.tmp / "backup" / name).exists(), name)
        self.assertTrue((self.old / "status.json").exists())          # never read back, left alone
        self.assertTrue((self.old / "events-20261213.json").exists())  # old-only days adopt on their own

    def blocked(self, reason):
        r, doc, out = self.plan()
        self.assertEqual(r.returncode, 2, r.stdout)
        self.assertIn(reason, " ".join(i.get("reason", "") for i in doc["items"]))
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertNotEqual(a.returncode, 0)

    def test_overlapping_writers(self):
        self.put(self.old, DAY, '{"t":5,"k":"A"}\n')
        self.put(self.new, DAY, '{"t":4,"k":"C"}\n')
        self.blocked("writers overlapped")

    def test_one_name_two_steam_ids(self):
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", A.replace("000032", "000096") + "\n")
        self.blocked("two SteamIDs")

    def test_old_settings_edited_later(self):
        self.put(self.old, "config.json", "{}", 3000)
        self.put(self.new, "config.json", "{}", 2000)
        self.blocked("pick one by hand")

    def test_horde_id_went_back(self):
        self.put(self.old, "horde-seq-2.txt", "70\n", 1000)
        self.put(self.new, "horde-seq-2.txt", "69\n", 2000)
        self.blocked("did not grow")

    def test_rollback_after_adoption(self):
        self.put(self.new, "identity.txt", A + "\n", 1000)
        self.put(self.new, "identity.txt.migrated.txt", "receipt\n", 1000)
        self.put(self.old, "identity.txt", f"{A}\n{B}\n", 2000)
        self.blocked("rollback")

    def test_malformed_and_unknown(self):
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", "1\tbind\tBo\tnot-a-sid\tX\t1\n")
        self.put(self.old, "notes.txt", "a")
        self.put(self.new, "notes.txt", "b")
        self.blocked("malformed identity row")
        doc = json.loads((self.tmp / "plan" / "plan.json").read_text(encoding="utf-8"))
        self.assertIn("unknown file", [i.get("reason") for i in doc["items"]])

    def test_files_changed_after_plan(self):
        self.interleaved()
        r, _, out = self.plan()
        self.assertEqual(r.returncode, 0)
        self.put(self.new, DAY, '{"t":3,"k":"C"}\n{"t":4,"k":"D"}\n', 2500)
        a = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertNotEqual(a.returncode, 0)
        self.assertIn("changed since plan", a.stderr)
        self.assertTrue((self.old / DAY).exists())


if __name__ == "__main__":
    unittest.main()
