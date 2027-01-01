# Your first feature

In this tutorial we build a small tool that counts the words in a file, going from a description to
tested, committed code. The four Claude steps took about six minutes in a test run with the Sonnet
model.

You need the setup [installed on your computer](../README.md#install), Claude logged in, and a git
name and email configured.

## 1. Make a project

```sh
mkdir wordcount && cd wordcount
~/.local/share/claude-setup/setup.sh project . --with python --no-reviews
```

The script ends with `Done. Nothing was committed`. Commit what it added:

```sh
git add -A && git commit -m "Set up Claude Code and Spec Kit"
```

## 2. Describe the feature

Start `claude`. Claude asks your permission before some actions. Read each request and approve it.

Enter:

```text
/speckit-specify A command-line tool, wordcount.py, that prints the number of words in a text file given as its argument. Words are separated by whitespace. A missing file prints an error and exits with status 1. Use only the Python standard library, with unittest for tests.
```

Claude writes `spec.md` in a new folder under `specs/` and lists the choices it made for you, such
as whether `hello, world!` is two words. Open the file and read it, above all the acceptance
scenarios. The tests will come from them.

## 3. Plan it

```text
/speckit-plan
```

You get `plan.md` and some supporting documents beside the specification. Look for the
**Verification Plan** section: it says how each requirement will be tested.

Then open `tests/behaviour-checklist.md` in the same folder. It restates each acceptance scenario as
Given, When and Then. Check it against what you asked for before you go on: no code exists yet.

## 4. Break it into tasks

```text
/speckit-tasks
```

Open `tasks.md`. Each test task comes before the task that makes the test pass. The test run
produced 24 tasks; your number will differ.

## 5. Build it

```text
/speckit-implement
```

Claude writes a test, watches it fail, writes the code and marks the task done. It finishes with a
report. Some tests may pass the first time, and the report lists them as exceptions.

You now have `wordcount.py` and a test file such as `test_wordcount.py`. The feature folder also has
`tests/tdd-evidence.md`, which records the test runs. Read the summary at its top.

## 6. Try it

Leave Claude with `/exit`, then run:

```sh
echo "the quick brown fox" > sample.txt
python3 wordcount.py sample.txt
```

It prints:

```text
4
```

Now try a file that does not exist:

```sh
python3 wordcount.py nope.txt
```

You see an error naming `nope.txt`. Run the tests:

```sh
python3 -m unittest
```

The last line is `OK`.

## 7. Commit

```sh
rm sample.txt
git status
```

You see the two Python files and the `specs/` folder. If `__pycache__` folders are listed too, add a
line `__pycache__/` to `.gitignore`. Then:

```sh
git add -A && git commit -m "Add wordcount"
```

The git hook checks the staged code before the commit is made.

## Next

- [What runs while Claude works](reference.md#what-runs-while-claude-works)
- [Why it works this way](how-it-works.md)
