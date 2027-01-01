# claude-setup

One script that sets up [Claude Code](https://claude.com/claude-code), Anthropic's coding agent,
the same way on every computer and project. It works on Linux and WSL, Debian-based or Arch-based.

You get:

- **Fewer costly mistakes.** Claude asks before a shell command that can't be undone, such as a
  force push or dropping a database.
- **Automatic checks.** Lint, complexity and duplication problems in new code are sent back to
  Claude to fix.
- **A second opinion, if your computer can run it.** A SonarQube server checks the files Claude
  changed against its rules, and a small local model (Strata) reads the changes for bugs. Claude
  gets the findings in the same session. Both are optional:
  [what they add](docs/how-it-works.md#what-the-two-reviews-add).
- **A spec-first way to build features.** [Spec Kit](https://github.com/github/spec-kit) takes a
  feature from a written specification to a plan, tasks and code.
- **Tests that come from your acceptance criteria.** Each one becomes a Given, When, Then behaviour
  that needs a test, seen to fail before the code is written. This keeps Claude honest about what
  works: [how](docs/how-it-works.md#acceptance-criteria-drive-the-tests).

These are one person's choices. The script also applies the author's
[settings](user/settings.json) (model, theme, notifications) and
[rules](user/rules) for how Claude writes code and documentation. Settings you already have are
kept. To use your own, [make your own copy](docs/how-to.md#make-your-own-copy) first.

## Before you start

You need:

- Linux or WSL, Debian-based or Arch-based. On other distributions, install `git`, `curl`, `jq`,
  `python3` and `unzip` yourself first.
- `curl`, and `sudo` if any of those five are missing.
- A Claude account that can use Claude Code.
- Node.js, recommended. The script does not install it. Without it there is no ESLint,
  duplication check or Mermaid diagram check.
- The [GitHub CLI](https://cli.github.com/), `gh`, if you want Claude to open pull requests. The
  script does not install it either.

Setup changes two places:

| Part | Run it | Changes |
|---|---|---|
| `machine` | Once per computer | Installs tools, and adds settings, rules, plugins and skills to your home folder |
| `project` | Once per project | Adds files to one folder, for you to commit. Creates a git repository if there is none |

The [reference](docs/reference.md#what-is-installed) lists everything each part installs.

## Install

1. Go to your project folder.
2. Preview the changes. This needs `jq`.

   ```sh
   curl -fsSL https://raw.githubusercontent.com/leejsinclair/claude-setup/main/setup.sh | bash -s -- . --dry-run
   ```

3. Run both parts. It asks before installing system packages.

   ```sh
   curl -fsSL https://raw.githubusercontent.com/leejsinclair/claude-setup/main/setup.sh | bash -s -- .
   ```

4. Log in: run `claude` and follow the prompts. If you use `gh`, also run `gh auth login`.

It is safe to run again: what is already in place is left alone. It never commits.

## Check it worked

The script keeps a copy of itself in `~/.local/share/claude-setup`. Ask it for a report, which
changes nothing:

```sh
~/.local/share/claude-setup/setup.sh doctor .
```

Each line says `ok`, `note` (optional) or `problem`. The last line counts the problems and shows
how to fix them.

Then review the new files with `git status` and commit them.

## Build your first feature

Start `claude` in the project and run these in order, reading what each one writes before you go on:

| Command | What it produces |
|---|---|
| `/speckit-specify <what you want>` | A specification of the feature, with its acceptance scenarios |
| `/speckit-plan` | A technical plan, how each requirement will be verified, and a behaviour checklist to review |
| `/speckit-tasks` | An ordered task list, tests first |
| `/speckit-implement` | For each behaviour, a failing test, then the code that passes it |

To try this on a small example, follow [your first feature](docs/first-feature.md).

## Learn more

| If you want to | Read |
|---|---|
| Know why Claude stopped or asked you something | [What runs while Claude works](docs/reference.md#what-runs-while-claude-works) |
| Turn a check off, upgrade, or remove the setup | [How-to guides](docs/how-to.md) |
| Look up an option or an installed part | [Reference](docs/reference.md) |
| Understand why it works this way | [How it works](docs/how-it-works.md) |
| Change this repository | [Contributing](CONTRIBUTING.md) |

## Licence

[MIT](LICENSE).
