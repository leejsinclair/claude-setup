# How it works, and why

```mermaid
flowchart LR
  repo["claude-setup<br/>script, versions to use,<br/>settings, lee-toolkit"]
  other["Other repositories<br/>Spec Kit, extensions,<br/>review plugins, skills"]
  home["Your home folder<br/>applies to every project"]
  proj["A project folder<br/>.claude and .specify, committed"]
  repo -- "setup.sh machine" --> home
  repo -- "setup.sh project" --> proj
  other --> home
  other --> proj
```

This repository holds only what is personal: the script, the settings and rules, and the author's
hooks and skills. Everything else is installed from the repository that maintains it.

## Where things are kept

- **Personal hooks and skills are a plugin.** One `claude plugin update` brings a fix to every
  project on that computer, without copying files into each one.
- **Generated Spec Kit files are committed in each project, not stored here.** `specify` creates
  them to match its version and the project's extensions. A copy here would go out of date.
  Committing them means a fresh clone works, and an upgrade shows up as a diff you can review.
- **Settings are merged, not linked.** Claude Code rewrites `~/.claude/settings.json` itself, so a
  link would put machine-specific changes into this public repository. Values already on the
  machine win, so running the script never undoes a choice you made there.
- **The review plugins are installed per project and per computer.** They depend on servers that
  not every computer can run, so the choice is not committed for other machines to inherit.

## How the script behaves

- **Spec Kit, Companion and Integrated TDD follow their latest release.** They release often, so
  fixed versions here would need constant updates. When the latest version can't be looked up, for
  example offline, what is installed stays and the script says so.
- **grill-specify and the third-party skills are pinned** in `versions.env`, so
  changing them is deliberate. uv, Claude Code and the plugins are not pinned.
- **Older parts are reported, not upgraded,** unless you add `--upgrade`. An upgrade rewrites files
  in the project, so you choose when.
- **A Spec Kit upgrade is forced only over preset changes.** Integrated TDD rewrites some skills,
  which `specify` would otherwise refuse to replace. If you edited a generated file yourself, the
  script names it and does not force the upgrade.
- **It stops if `.claude` or `.specify` has uncommitted changes, and never commits.** Its own
  changes then stay separate from yours and easy to review.
- **It checks what was really installed.** `specify extension add` reports success even when the
  install was cancelled, so the script reads the installed version afterwards.
- **It removes duplicate hooks.** Some projects had the Integrated TDD check registered twice, so
  it ran twice for every edit.

## Acceptance criteria drive the tests

A model that writes the code first and the tests second tends to test what it wrote, mistakes
included, and can report success without proof. [Integrated
TDD](https://github.com/leejsinclair/speckit-tdd-integrated) reverses the order, so what counts as
correct is settled from your specification before there is any code.

```mermaid
flowchart LR
  spec["Acceptance criteria<br/>spec.md"] --> items["Given, When, Then<br/>behaviour checklist"]
  items --> red["Test fails"]
  red --> green["Code written,<br/>test passes"]
  green --> done["Task marked<br/>complete"]
```

- **The behaviours are written at planning time**, from the specification, in its own terms and
  without naming code. You can compare the two before implementation starts.
- **Every requirement and acceptance scenario is traced** to a behaviour, a way to verify it and a
  task, or is exempted with a reason. A script checks the links, so this does not rest on the model's
  word.
- **A failing run comes before the passing one.** A test that never failed has not shown that it can
  detect a missing feature. Where a test passes first time, that is recorded as an exception.
- **The script that runs the tests writes the evidence.** Claude's edit tools can't change it, and a
  task can't be marked complete without it.
- **Behaviours are fixed at the first test run.** Changing one later has to be recorded, and needs
  your approval if it changes what the feature does.

This is behaviour-driven in how the behaviours are written and traced, not in tooling: there are no
`.feature` files, and ordinary tests in your project's framework verify them.

It narrows the room for a false success but does not close it:

- **No script checks what a test asserts.** It checks ids, links, quotes and test runs, so a weak
  test can pass every gate. When every task is complete, a fresh agent compares the tests with your
  specification and saves its verdicts to `tests/spec-alignment.md`. That is a model's judgement: it
  can be wrong either way, and it blocks nothing, so read the verdicts when you review a feature.
- The behaviour wording is not judged either, and nothing makes Claude wait while you read it.
- A shell command can edit the task list around the block. The later checks report it.
- A project with no test tooling still completes, and the report says nothing was verified by tests.
- It applies to features planned with `/speckit-plan`. Code you ask for in ordinary chat is not
  covered.

The [Integrated TDD known limits](https://github.com/leejsinclair/speckit-tdd-integrated#known-limits)
lists the rest.

## What happens while Claude works

```mermaid
sequenceDiagram
  actor You
  participant Claude
  participant Checks

  You->>Claude: Prompt
  Note over Claude,Checks: Companion records the start

  loop While Claude works
    alt Shell command
      Claude->>Checks: Command guard, before it runs
      Checks-->>Claude: Allowed, refused, or asks you first
    else File edit
      Claude->>Checks: TDD gate, before the edit
      Checks-->>Claude: Allowed, or refused
      Claude->>Checks: Mermaid, lint and complexity checks, after the edit
      Checks-->>Claude: Errors to fix, if any
    end
  end

  Claude->>Checks: Duplication check (Claude waits)
  Checks-->>Claude: New copies to remove, if any
  Note over Claude,Checks: Companion records the finish
  Claude->>Checks: SonarQube review (Claude waits)
  Checks-->>Claude: Serious issues to fix, if any
  Claude-)Checks: Strata review (background)
  Claude->>You: Your turn
  Checks--)Claude: Strata hints later, if any
```

The end-of-turn steps start together; the diagram lists them one by one.

## What the two reviews add

The lint and complexity checks look at each file as Claude edits it. The two reviews run when Claude
finishes a turn, and catch different things. Without them, those problems wait until you or a
colleague notice them.

| | SonarQube review | Strata review |
|---|---|---|
| Who reviews | A SonarQube server, applying fixed rules | A small language model on your own hardware |
| Good for | Known kinds of bug, security weakness and hard-to-maintain code | Mistakes in the meaning of a change: wrong logic, crashes, lost errors, a missing `await` |
| Looks at | The files changed in the turn | The lines changed in the turn |
| Do you wait? | Yes, until the analysis finishes | No, it runs in the background |
| How far to trust it | Repeatable and rated by severity | Unconfirmed hints, some of them wrong |

**SonarQube closes the loop while Claude still has the context.** Claude must fix blocker issues and
should fix high and medium ones, unless that risks breaking something. What it leaves goes into
`docs/.sonar-review/tech-debt.md`, which you commit, so the debt is written down rather than
forgotten.

**Strata gives a second reader that is not Claude.** Claude checks each hint against the code, fixes
the real ones and records whether it confirmed or dismissed the rest. `strata-review stats`, which
you can ask Claude to run, shows how many hints were confirmed, so you can decide from your own
numbers whether it is worth keeping.

The plugin also lets Claude use the local model for small jobs: shortening long test output to the
failing lines, drafting a commit message and explaining low-priority SonarQube issues.

Neither review replaces your own. A turn with no findings is not proof that the code is right.

## Why the checks fail differently

Most checks step aside when a tool or server is missing. They are there to help, and a helper that
fails for unrelated reasons soon gets switched off.

The TDD gate does the opposite: if it cannot read the evidence, it refuses. Its purpose is that no
task counts as complete without proof, so "could not check" must not pass.

Code quality checks report only new problems, so old code is not dragged into a small change.
TypeScript stays at 6 because `typescript-eslint` does not support 7 yet.

## The command guard

The guard stops mistakes that can't be undone and leaves ordinary work alone.

- **It asks instead of refusing** because you do sometimes need to reset a development database.
  When nobody is there to answer, the command does not run.
- **It refuses a few commands** that have almost no valid use here. `pkill -f` is one, because it
  also stops unrelated programs.
- **It asks rarely** because frequent questions get approved without reading. Replaying about 5,600
  commands from earlier sessions, it stopped 7, all of them correctly.
- **It adds to Claude Code's own checks.** Claude Code already asks before `rm` on the home or
  project folder, and auto mode blocks some of the Git commands. The guard works the same in every
  permission mode, and covers databases and Docker too.

It is a safety net, not a security boundary. It reads the command, so it can't see what a script
does, or SQL sent by your application or an MCP tool. Two habits protect you more: keeping
production credentials out of a local `.env`, because Claude can't delete what it can't reach, and
keeping a backup that the credentials on this computer can't delete, tested by restoring it once.
