# Reference

## Commands

Run from a checkout as `./setup.sh`, or pipe `setup.sh` from `curl` to `bash -s --`.

```sh
./setup.sh [DIR]            # this machine, then the project
./setup.sh machine          # this machine only
./setup.sh project [DIR]    # the project only
./setup.sh doctor [DIR]     # report problems, change nothing
```

`DIR` defaults to the current folder. `project` needs the tools that `machine` installs.

## Options

| Option | Effect |
|---|---|
| `--with grill` | Also install [grill-specify](https://github.com/leejsinclair/speckit-grill-specify) |
| `--with node`, `--with python` | Set up linting although the folder has no `package.json` or Python files yet |
| `--no-reviews` | Leave out the SonarQube and Strata review plugins |
| `--upgrade` | Update older parts: Spec Kit, Companion and Integrated TDD to their latest release, the rest to `versions.env` |
| `--force` | Continue although `.claude` or `.specify` has uncommitted changes |
| `--dry-run` | Show what would change |
| `--yes` | Install system packages without asking |
| `-h`, `--help` | Show help |

Exit codes: `0` success, `1` a step failed or `doctor` found problems, `2` wrong arguments.

## What is installed

### Machine

- git, curl, jq, python3 and unzip if missing, with `apt` or `pacman`
- uv, Claude Code and the `specify` CLI (Spec Kit), each at its latest release
- [lizard](https://github.com/terryyin/lizard), [Ruff](https://docs.astral.sh/ruff/) and, if npm
  is there, [jscpd](https://jscpd.dev/) and
  [markdownlint-cli2](https://github.com/DavidAnson/markdownlint-cli2)
- `claude-quality` in `~/.local/bin`, which the git hook calls
- [coding standards](../user/rules/coding-standards.md) and the
  [documentation rule](../user/rules/documentation.md) in `~/.claude/rules/`. The documentation
  rule applies [Diátaxis](https://diataxis.fr/) to Markdown that explains a repository or a feature
- defaults from [`user/settings.json`](../user/settings.json); values already on the machine win,
  and the old file is backed up
- plugins: `lee-toolkit` (this repository),
  [micro-kanban](https://github.com/leejsinclair/speckit-mod-micro-kanban), `frontend-design`
- skills: [research](https://github.com/Weizhena/deep-research-skills) and
  [find-skills](https://github.com/vercel-labs/skills)
- VS Code extensions, if VS Code is there: Claude Code and SpecKit Companion

### Project

- Spec Kit for Claude Code, from the installed `specify`
- [SpecKit Companion](https://github.com/alfredoperez/speckit-companion), which tracks each step of
  a feature
- [Integrated TDD](https://github.com/leejsinclair/speckit-tdd-integrated), which turns acceptance
  criteria into Given, When, Then behaviours and requires evidence of a failing then passing test
  before a task counts as complete. See
  [why](how-it-works.md#acceptance-criteria-drive-the-tests)
- [sonar-review](https://github.com/leejsinclair/sonarhook) and
  [strata-review](https://github.com/leejsinclair/strata-setup), code reviews by a SonarQube server
  and a local Strata model, for you only. See
  [what they add](how-it-works.md#what-the-two-reviews-add)
- `sonar-project.properties`, unless you use `--no-reviews`
- linting for Markdown, Node and Python (see [Code quality](#code-quality))
- the two rules in `.claude/rules/`
- a git pre-commit hook and `.gitignore` entries

### The `lee-toolkit` plugin

| Part | What it does |
|---|---|
| `guard.py` | Asks before destructive shell commands. See [Command guard](#command-guard) |
| `check-mermaid.sh` | Reports syntax errors in the Mermaid diagrams of edited Markdown files. Needs Node.js |
| `quality.py` | Reports new lint, complexity and duplication problems. See [Code quality](#code-quality) |
| `/lee-toolkit:pr-create` | Commits, pushes and opens a pull request |

## What runs while Claude works

A turn is everything Claude does between your prompt and handing back to you.

| When | What runs | Can it stop Claude? |
|---|---|---|
| You send a prompt | Companion | No, it records that a step started |
| Before a shell command | Command guard | Yes, it asks you before a destructive command and refuses a few |
| Before an edit | Integrated TDD gate | Yes, when a task is marked complete without passing its checks, or the plan or evidence files it relies on would be damaged |
| After an edit | Mermaid check | It sends syntax errors back to be fixed |
| After an edit | ESLint, Ruff or markdownlint, and lizard | It sends new problems back to be fixed |
| End of a turn | jscpd | It sends newly copied code back, once |
| End of a turn | Companion | No, it records that a step finished |
| End of a turn | SonarQube review | Claude waits for it, and is asked to fix serious issues |
| End of a turn | Strata review | No, it runs in the background and sends hints |

When a tool or server is missing, the command guard, the Mermaid and code quality checks and both
reviews are skipped. The TDD gate is different: if it cannot read the evidence, it refuses.
[How it works](how-it-works.md#why-the-checks-fail-differently) explains why.

## Command guard

| | Asks you first | Runs without asking |
|---|---|---|
| Files | `rm -rf` outside the project and temporary folders, on `.git`, on everything in the project, or on a path it can't work out. The same for `find -delete` | `rm -rf dist`, `rm -rf /tmp/work` |
| Git | `push --force`, `reset --hard`, `clean -f`, discarding all changes, dropping a stash | `push --force-with-lease`, restoring one file |
| Databases | `DROP DATABASE`, `DROP SCHEMA`, `DROP TABLE`, `TRUNCATE`, `DELETE` without `WHERE`, `dropdb`, and the reset commands of Prisma, Drizzle, Supabase, Rails, Django and Laravel | The same words in a commit message, a search, or a migration file being written |
| Docker | Deleting volumes, including `compose down -v` | `compose down`, `image prune` |
| Cloud | `terraform destroy` and similar, `gh repo delete`, deleting a Kubernetes namespace or an S3 bucket | Everything else |

It refuses outright: formatting or overwriting a disk, a fork bomb, and `pkill -f`.

## Code quality

The repository you work in decides the rules. Only problems that are not already in the last commit
are reported. The generated files in `.specify/` and `.claude/` are not checked.

| Check | Runs when | Configure it in |
|---|---|---|
| ESLint | The repository has ESLint installed and configured | Its ESLint config |
| Ruff | The repository has a Ruff config | `ruff.toml` or `pyproject.toml` |
| markdownlint | The repository has a markdownlint config | `.markdownlint-cli2.yaml` or `.markdownlint.*` |
| lizard: complexity over 15, functions over 100 lines | Always | `QUALITY_CCN`, `QUALITY_LENGTH`, `whitelizard.txt` |
| jscpd: copied code | The repository has a commit | `.jscpd.json` |

Claude runs them after each edit (jscpd at the end of a turn), and the git pre-commit hook runs
them on what you staged.

`project` fills gaps and never changes a config you have:

- **Markdown** (every project): without a markdownlint config, it writes
  `.markdownlint-cli2.yaml`, which leaves out `specs/`, `.specify/` and `.claude/`.
- **Node** (a `package.json`, or `--with node`): without an ESLint or Biome config, it installs
  ESLint, `typescript-eslint`, `eslint-plugin-security` and TypeScript 6, and writes
  `eslint.config.mjs`, `tsconfig.json` and a `lint` script.
- **Python** (`.py` files, `pyproject.toml` and the like, or `--with python`): without a Ruff,
  Flake8 or Pylint config, it writes `ruff.toml` with the security rules.
- **Git hook:** local to your clone. If the project already manages its hooks, the script prints
  the line to add instead.

## Environment variables

| Variable | Effect |
|---|---|
| `COMMAND_GUARD_DISABLE=1` | Turns the command guard off |
| `QUALITY_DISABLE=1` | Turns the code quality checks off |
| `QUALITY_CCN`, `QUALITY_LENGTH` | Change the lizard limits |
| `SONAR_REVIEW_DISABLE=1`, `STRATA_REVIEW_DISABLE=1` | Turn a review off |
| `SONAR_REVIEW_MAX_WAIT` | Seconds to wait for SonarQube (default 240) |
| `SPECKIT_VERSION`, `COMPANION_VERSION`, `TDD_VERSION` | Use this version instead of the latest, when running `setup.sh` |
