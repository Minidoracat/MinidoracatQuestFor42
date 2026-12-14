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
import time
import unittest
from pathlib import Path
from unittest import mock

TOOL = Path(__file__).with_name("upgrade_roots.py")
sys.path.insert(0, str(TOOL.parent))
import upgrade_roots  # noqa: E402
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
        self.old = self.tmp / "Lua" / "MinidoracatQuest" / "srv"
        self.new = self.tmp / "mod_storage" / "minidoracatquestfor42" / "MinidoracatQuest" / "srv"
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
        legacy_before = self.snapshot("Lua")
        r = run("apply", "--plan", out / "plan.json", "--backup", self.tmp / "backup")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual((self.new / "identity.txt").read_bytes(), f"{A}\r\n{B}\r\n{C}\n".encode())
        self.assertEqual((self.new / DAY).read_bytes(), b'{"t":1,"k":"A"}\n{"t":2,"k":"B"}\n{"t":3,"k":"C"}\n')
        self.assertEqual((self.tmp / "backup" / "current" / "identity.txt").read_bytes(), before)
        self.assertEqual(self.snapshot("Lua"), legacy_before)   # the old root stays as a frozen copy
        # receipts in the mod's own format: the merged journal's first rows are the old root's rows
        self.assertEqual((self.new / "identity.txt.migrated.txt").read_text(encoding="utf-8"), receipt("srv", "identity.txt", [A, B]))
        self.assertEqual((self.new / (DAY + ".migrated.txt")).read_text(encoding="utf-8"),
                         receipt("srv", DAY, ['{"t":1,"k":"A"}', '{"t":2,"k":"B"}']))
        for name in ("config.json", "marks.json", "horde-seq-1.txt"):
            self.assertEqual((self.new / (name + ".migrated.txt")).read_text(encoding="utf-8"), f"MinidoracatQuest/srv/{name}\t0\t0\n")
        self.assertFalse((self.new / "horde-seq-2.txt.migrated.txt").exists())
        self.assertEqual([p.name for p in self.new.iterdir() if p.name.startswith(".")], [])   # no temp left
        # a second plan on the result has nothing left to do, and checks every receipt like the mod does
        out2 = self.tmp / "plan2"
        r = run("plan", "--legacy", self.old, "--current", self.new, "--out", out2)
        self.assertEqual(r.returncode, 0, r.stdout)
        doc2 = json.loads((out2 / "plan.json").read_text(encoding="utf-8"))
        self.assertEqual({i["action"] for i in doc2["items"]}, {"none"})

    def test_interrupted_apply_restores_from_log(self):
        self.interleaved()
        _, _, out = self.plan()
        before = self.snapshot()
        real = upgrade_roots.os.replace

        def crash(src, dst):
            if str(dst).endswith(DAY + ".migrated.txt"):
                raise OSError("disk full")
            return real(src, dst)
        argv = ["upgrade_roots.py", "apply", "--plan", str(out / "plan.json"), "--backup", str(self.tmp / "backup")]
        with mock.patch.object(upgrade_roots.os, "replace", crash), mock.patch.object(sys, "argv", argv):
            self.assertRaises(OSError, upgrade_roots.main)
        # the day file is merged but has no receipt: the mod refuses it, and so does plan
        r = run("plan", "--legacy", self.old, "--current", self.new, "--out", self.tmp / "mid")
        self.assertEqual(r.returncode, 2, r.stdout)
        # undo as the docstring says
        for line in (self.tmp / "backup" / "apply-log.txt").read_text(encoding="utf-8").splitlines():
            what, path = line.split(" ")[:2] if " " in line else (line, "")
            name = path.removeprefix("current/")
            if what == "replace":
                shutil.copy2(self.tmp / "backup" / "current" / name, self.new / name)
            elif what == "receipt" and (self.new / name).exists():
                (self.new / name).unlink()
        self.assertEqual(self.snapshot(), before)

    def snapshot(self, *tops):
        return {p.relative_to(self.tmp).as_posix(): p.read_bytes() for t in tops or ("Lua", "mod_storage")
                for p in (self.tmp / t).rglob("*") if p.is_file()}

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

    def test_json_the_lua_decoder_refuses(self):
        for bad in ('{"t":3,"k":"C","x":1e400}', '{"t":3,"k":"C","x":' + "9" * 400 + "}", '{"t":3,"k":"C","u":"\\uD800"}',
                    '{"t":3,"k":"C","u":"a\x7fb"}', "{\"t\":3,\"k\":\"C\",\"d\":" + "[" * 20 + "]" * 20 + "}", '{"t":' + "9" * 5000 + ',"k":"C"}',
                    '{"t":3,"k":"C","x":"\\uD800","x":0}', '{"t":3,"k":"C","x":' + "[" * 20 + "]" * 20 + ',"x":0}'):
            with self.subTest(bad=bad[:30]):
                self.put(self.old, DAY, '{"t":1,"k":"A"}\n')
                self.put(self.new, DAY, bad + "\n")
                self.put(self.new, "identity.txt", C + "\n")   # another file still gets its own verdict
                self.blocked(DAY)
                self.assertEqual({i["name"]: i["action"] for i in json.loads((self.tmp / "plan" / "plan.json").read_text("utf-8"))["items"]}["identity.txt"], "none")
                shutil.rmtree(self.tmp / "plan")
        self.put(self.new, DAY, '{"t":3,"k":"C","u":"\\uD83D\\uDE00\\u00e9"}\n')   # a valid pair and a plain escape
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_old_settings_dated_in_the_future(self):
        far = time.time() + 86400
        self.put(self.old, "config.json", '{"a":1}', far)
        self.put(self.new, "config.json", "{}", far + 10)
        self.blocked("future")
        shutil.rmtree(self.tmp / "plan")
        self.put(self.old, "config.json", "{}", far)        # same bytes: nothing to roll back, no BLOCK on either path
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)
        shutil.rmtree(self.tmp / "plan")
        self.put(self.new, "config.json.migrated.txt", "MinidoracatQuest/srv/config.json\t0\t0\n", 1000)
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_marks_with_escaped_names(self):
        mark = '{"u":%s,"key":"k","at":1,"x":1,"y":1,"z":0}'
        self.put(self.old, "marks.json", "[]", 500)
        self.put(self.new, "marks.json", "[" + mark % '"\\u00e9"' + "," + mark % '"\u00c3\u00a9"' + "]", 1000)
        self.put(self.new, "marks.json.migrated.txt", "MinidoracatQuest/srv/marks.json\t0\t0\n", 1000)
        self.blocked("would not read")   # Lua reads both names as the same two chars

    def test_marks_with_a_literal_backslash_u(self):
        mark = '{"u":"A\\\\user","key":"k","at":1,"x":1,"y":1,"z":0}'   # the name A\user, as strText writes it
        self.put(self.old, "marks.json", "[]", 500)
        self.put(self.new, "marks.json", "[" + mark + "]", 1000)
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)

    def test_server_names(self):
        for i, (old_name, new_name, ok) in enumerate((("Café", "Café", True), ("ServerⅡº", "ServerⅡº", True), ("Prod", "prod", False))):
            with self.subTest(old_name=old_name, new_name=new_name):
                old, new = self.old.parent / old_name, self.new.parent / new_name
                old.mkdir(); new.mkdir()
                self.put(old, "identity.txt", A + "\n")
                self.put(new, "identity.txt", C + "\n")
                r = run("plan", "--legacy", old, "--current", new, "--out", self.tmp / f"p{i}")
                if ok:
                    self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                else:
                    self.assertIn("of the same server", r.stderr)

    def test_journal_byte_limit(self):
        old, new = b'{"t":1,"k":"\xe8\x80\x81"}', b'{"t":2,"k":"B"}\n'   # the old half lacks its newline: merge adds one
        size = len(upgrade_roots.joined(old, new))
        rec = receipt("srv", DAY, ['{"t":1,"k":"老"}']).encode()
        saved = upgrade_roots.LIMIT["journal_bytes"]
        self.addCleanup(upgrade_roots.LIMIT.__setitem__, "journal_bytes", saved)
        for limit, ok in ((size + 1, True), (size, False)):
            with self.subTest(limit=limit):
                upgrade_roots.LIMIT["journal_bytes"] = limit
                for check in (lambda: upgrade_roots.journal(DAY, old, new, {}),
                              lambda: upgrade_roots.receipt_ok(self.new, DAY, rec, upgrade_roots.joined(old, new), old)):
                    if ok:
                        check()
                    else:
                        self.assertRaises(upgrade_roots.Block, check)

    def test_relative_current_and_quiet_diagnostics(self):
        self.put(self.old, DAY, '{"t":1,"k":"A"}\n')
        self.put(self.new, DAY, '{"t":1,"k":"A"}\n{"t":3,"k":"C"}\n')
        self.put(self.new, DAY + ".migrated.txt", receipt("srv", DAY, ['{"t":1,"k":"A"}']))
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", A.replace("000032", "000096") + "\n")
        r = subprocess.run([sys.executable, str(TOOL), "plan", "--legacy", str(self.old), "--current", ".",
                            "--out", str(self.tmp / "plan")], capture_output=True, text=True, cwd=self.new)
        doc = json.loads((self.tmp / "plan" / "plan.json").read_text(encoding="utf-8"))
        acts = {i["name"]: i["action"] for i in doc["items"]}
        self.assertEqual((r.returncode, acts[DAY], acts["identity.txt"]), (2, "none", "BLOCK"))
        shown = r.stdout + r.stderr + json.dumps(doc, ensure_ascii=False)
        self.assertNotIn("Ada", shown)                 # names and SteamIDs stay out of plan.json and the console
        self.assertNotIn("76561198000000", shown)

    def test_empty_horde_id_file(self):
        self.put(self.old, "horde-seq-1.txt", "", 1000)    # emptied by a crash mid-rewrite: counts as 0
        self.put(self.new, "horde-seq-1.txt", "62\n", 2000)
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)
        shutil.rmtree(self.tmp / "plan")
        self.put(self.old, "horde-seq-1.txt", "60\n", 1000)
        self.put(self.new, "horde-seq-1.txt", "", 2000)
        self.blocked("went back")

    def test_settings_changed_in_old_root_after_receipt(self):
        self.put(self.new, "config.json", "{}", 1000)
        self.put(self.new, "config.json.migrated.txt", "MinidoracatQuest/srv/config.json\t0\t0\n", 1000)
        self.put(self.old, "config.json", '{"a":1}', 2000)
        self.blocked("rollback writes would be ignored")

    def test_times_that_collapse_to_one_double(self):
        self.put(self.old, DAY, '{"t":9007199254740992,"k":"A"}\n')
        self.put(self.new, DAY, '{"t":9007199254740993,"k":"C"}\n')
        self.blocked("not later")

    def test_receipt_covers_a_prefix_but_the_rest_is_broken(self):
        self.put(self.old, "identity.txt", A + "\n")
        self.put(self.new, "identity.txt", A + "\n1\tbind\n")
        self.put(self.new, "identity.txt.migrated.txt", receipt("srv", "identity.txt", [A]))
        self.blocked("malformed identity row")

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
        # apply replaced the new file, then stopped before writing the receipt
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

    def test_receipt_written_by_the_game(self):
        # copied out of qst-upg-1215b (PZ 42.23.0, Kahlua): the mod adopted this one-row day and wrote this receipt
        row = '{"t":1797258226021,"k":"seedZh","n":"老玩家的紀錄"}'
        game = "MinidoracatQuest/servertest_mdadparts/events-20991231.json\t1\t2178216336"
        self.assertEqual(upgrade_roots.receipt_text(Path("servertest_mdadparts"), "events-20991231.json", [row]), game)
        self.assertNotEqual(upgrade_roots.receipt_text(Path("servertest_mdadparts"), "events-20991231.json", [row + " "]), game)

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
        other = self.tmp / "Lua" / "MinidoracatQuest" / "other"   # another server's old root
        other.mkdir()
        shutil.copytree(self.old, self.tmp / "elsewhere" / "Lua" / "MinidoracatQuest" / "srv")
        for legacy, current in ((self.new, self.new), (self.tmp / "missing", self.new), (other, self.new),
                                (self.tmp / "elsewhere" / "Lua" / "MinidoracatQuest" / "srv", self.new), (self.tmp / "Lua", self.new)):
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

    def test_old_horde_id_file_edited_later(self):
        self.put(self.old, "horde-seq-1.txt", "60\n", 3000)
        self.put(self.new, "horde-seq-1.txt", "62\n", 2000)
        self.blocked("pick one by hand")
        shutil.rmtree(self.tmp / "plan")
        self.put(self.old, "horde-seq-1.txt", "62\n", 3000)   # same content: nothing to decide
        r, _, _ = self.plan()
        self.assertEqual(r.returncode, 0, r.stdout)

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
