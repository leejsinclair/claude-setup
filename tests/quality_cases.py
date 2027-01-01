#!/usr/bin/env python3
"""Cases for plugin/hooks/quality.py, with stand-ins for the linters, lizard and jscpd."""
import json
import os
import subprocess
import sys
import tempfile
import unittest

HOOK = os.path.join(os.path.dirname(__file__), "..", "plugin", "hooks", "quality.py")

# One finding for each line that holds BAD.
ESLINT = """
import json, sys
found = [{"ruleId": "no-bad", "message": "bad", "line": n}
         for n, line in enumerate(sys.stdin.read().splitlines(), 1) if "BAD" in line]
print(json.dumps([{"messages": found}]))
"""
RUFF = """
import json, sys
print(json.dumps([{"code": "X1", "message": "bad", "location": {"row": n}}
                  for n, line in enumerate(sys.stdin.read().splitlines(), 1) if "BAD" in line]))
"""
# Like markdownlint-cli2: findings on stderr, and a file named "skip.md" is ignored.
MARKDOWNLINT = """
import sys
if sys.argv[-1] != "-":
    print("Linting: 0 files" if sys.argv[-1] == "skip.md" else "Linting: 1 file")
    sys.exit()
found = [n for n, line in enumerate(sys.stdin.read().splitlines(), 1) if "BAD" in line]
for n in found:
    print(f"stdin:{n}:1 error MD999/bad Bad thing", file=sys.stderr)
sys.exit(1 if found else 0)
"""
# A line "# CCN name 20" is a function over the limit.
LIZARD = """
import sys
for n, line in enumerate(open(sys.argv[-1]), 1):
    if "CCN " in line:
        name, ccn = line.split()[-2:]
        print(f"{sys.argv[-1]}:{n}: warning: {name} has 9 NLOC, {ccn} CCN, 9 token, "
              "1 PARAM, 9 length, 0 ND")
"""
# Every file that holds COPY duplicates orig.py.
JSCPD = """
import json, os, sys
out = sys.argv[sys.argv.index("--output") + 1]
side = lambda name: {"name": name, "start": 1, "end": 9}
clones = [{"firstFile": side("orig.py"), "secondFile": side(n), "lines": 9, "isNew": True}
          for n in sorted(os.listdir(".")) if os.path.isfile(n) and "COPY" in open(n).read()]
json.dump({"duplicates": clones}, open(out + "/jscpd-report.json", "w"))
"""


class Quality(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = os.path.realpath(os.path.join(folder.name, "repo"))
        self.bin = os.path.join(folder.name, "bin")
        self.tmp = os.path.join(folder.name, "tmp")
        for path in (self.root, self.bin, self.tmp):
            os.mkdir(path)
        for name, code in (("ruff", RUFF), ("lizard", LIZARD), ("jscpd", JSCPD),
                           ("markdownlint-cli2", MARKDOWNLINT)):
            self.stub(os.path.join(self.bin, name), code)
        self.git("init", "-q", "-b", "main")

    def stub(self, path, code):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as file:
            file.write(f"#!{sys.executable}\n{code}")
        os.chmod(path, 0o755)

    def write(self, name, text):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as file:
            file.write(text)
        return path

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=T", "-c", "user.email=t@e", *args],
                       cwd=self.root, check=True, capture_output=True)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "x")

    def quality(self, mode, event=None, **env):
        env = {**os.environ, "PATH": f"{self.bin}:/usr/bin:/bin", "TMPDIR": self.tmp, **env}
        return subprocess.run([sys.executable, HOOK, mode], cwd=self.root, env=env,
                              input=json.dumps(event or {}), capture_output=True, text=True)

    def edit(self, name, **env):
        return self.quality("edit", {"tool_input": {"file_path": f"{self.root}/{name}"}}, **env)

    def stop(self, **event):
        return self.quality("stop", {"cwd": self.root, "session_id": "s", **event})

    def test_only_new_lint_findings(self):
        self.write("ruff.toml", "")
        self.write("a.py", "BAD\n")
        self.commit()
        self.write("a.py", "# moved down\nBAD\n")
        self.assertEqual(self.edit("a.py").returncode, 0)
        self.write("a.py", "BAD\nBAD\n")
        done = self.edit("a.py")
        self.assertEqual(done.returncode, 2)
        self.assertIn("a.py:1,2 (1 new): X1: bad", done.stderr)

    def test_no_lint_without_a_config(self):
        self.write("a.py", "BAD\n")
        self.write("a.ts", "BAD\n")
        self.stub(f"{self.root}/node_modules/.bin/eslint", ESLINT)
        self.assertEqual(self.edit("a.py").returncode, 0)
        self.assertEqual(self.edit("a.ts").returncode, 0)

    def test_markdown_lint(self):
        self.write("a.md", "BAD\n")
        self.assertEqual(self.edit("a.md").returncode, 0)  # no config yet
        self.write(".markdownlint-cli2.yaml", "")
        self.write("skip.md", "BAD\n")
        self.assertEqual(self.edit("skip.md").returncode, 0)
        done = self.edit("a.md")
        self.assertEqual(done.returncode, 2)
        self.assertIn("a.md:1: MD999: Bad thing", done.stderr)
        self.commit()
        self.assertEqual(self.edit("a.md").returncode, 0)  # already in HEAD

    def test_eslint_of_a_package_in_a_workspace(self):
        self.stub(f"{self.root}/node_modules/.bin/eslint", ESLINT)
        self.write("pkg/eslint.config.mjs", "")
        self.write("pkg/src/a.ts", "BAD\n")
        done = self.edit("pkg/src/a.ts")
        self.assertEqual(done.returncode, 2)
        self.assertIn("pkg/src/a.ts:1: no-bad", done.stderr)

    def test_complexity_new_or_worse(self):
        self.write("a.py", "# CCN old 20\n")
        self.commit()
        self.assertEqual(self.edit("a.py").returncode, 0)
        self.write("a.py", "# CCN old 21\n# CCN other 16\n")
        done = self.edit("a.py")
        self.assertIn("old is too complex", done.stderr)
        self.assertIn("other is too complex", done.stderr)

    def test_missing_tool_is_reported_and_does_not_block(self):
        os.remove(f"{self.bin}/lizard")
        self.write("a.py", "x = 1\n")
        done = self.edit("a.py")
        self.assertEqual(done.returncode, 0)
        self.assertIn("lizard is not installed", json.loads(done.stdout)["systemMessage"])

    def test_crashed_tool_does_not_block(self):
        self.stub(f"{self.bin}/lizard", "raise SystemExit('boom')")
        self.write("a.py", "x = 1\n")
        done = self.edit("a.py")
        self.assertEqual(done.returncode, 0)
        self.assertIn("boom", done.stdout)

    def test_ignored_files_and_off_switch(self):
        self.write(".gitignore", "build/\n")
        self.write("build/a.py", "# CCN f 20\n")
        self.write("a.py", "# CCN f 20\n")
        self.assertEqual(self.edit("build/a.py").returncode, 0)
        self.assertEqual(self.edit("a.py", QUALITY_DISABLE="1").returncode, 0)

    def test_generated_folders_are_left_alone(self):
        self.write(".specify/a.py", "# CCN f 20\n")
        self.write(".claude/b.py", "# CCN f 20\n")
        self.assertEqual(self.edit(".specify/a.py").returncode, 0)
        self.git("add", "-A")
        self.assertEqual(self.quality("pre-commit").returncode, 0)

    def test_duplicates_are_reported_once_and_never_loop(self):
        self.write("orig.py", "x = 1\n")
        self.commit()
        self.write("copy.py", "# COPY\n")
        self.assertEqual(self.stop(stop_hook_active=True).returncode, 0)
        done = self.stop()
        self.assertEqual(done.returncode, 2)
        self.assertIn("orig.py:1-9 duplicates copy.py:1-9", done.stderr)
        self.assertEqual(self.stop().returncode, 0)

    def test_pre_commit_checks_what_is_staged(self):
        self.write("orig.py", "x = 1\n")
        self.commit()
        self.write("a.py", "# CCN f 20\n")
        self.assertEqual(self.quality("pre-commit").returncode, 0)  # nothing staged
        self.git("add", "a.py")
        self.write("a.py", "x = 1\n")  # fixed, but the fix is not staged
        self.write("b.py", "# COPY\n")  # not staged
        done = self.quality("pre-commit")
        self.assertEqual(done.returncode, 1)
        self.assertIn("f is too complex", done.stderr)
        self.assertNotIn("b.py", done.stderr)

    def test_pre_commit_finds_staged_duplicates(self):
        self.write("orig.py", "x = 1\n")
        self.commit()
        self.write("copy.py", "# COPY\n")
        self.git("add", "copy.py")
        done = self.quality("pre-commit")
        self.assertEqual(done.returncode, 1)
        self.assertIn("duplicates copy.py", done.stderr)


if __name__ == "__main__":
    unittest.main()
