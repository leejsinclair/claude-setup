# How-to guides

The commands below use `./setup.sh`, from a checkout of this repository. If you installed with
`curl`, use `~/.local/share/claude-setup/setup.sh` instead.

## Set up another project or computer

- Another project on this computer: `./setup.sh project DIR`
- A new computer: run `./setup.sh machine` first
- A fresh clone of a project that is already set up: `./setup.sh project DIR`, because the git hook
  and review plugins are not committed

## Turn a check off

Set the variable when you start Claude, for example `COMMAND_GUARD_DISABLE=1 claude`.

| To turn off | Set |
|---|---|
| The command guard | `COMMAND_GUARD_DISABLE=1` |
| The code quality checks | `QUALITY_DISABLE=1` |
| The SonarQube review | `SONAR_REVIEW_DISABLE=1` |
| The Strata review | `STRATA_REVIEW_DISABLE=1` |

To skip the git hook for one commit, use `git commit --no-verify`.

## Run on a less powerful PC

SonarQube and a Strata model need a fair amount of memory. A review whose server is not running is
skipped with a notice.

- Leave both review plugins out: add `--no-reviews`.
- Wait longer or less for a slow SonarQube: set `SONAR_REVIEW_MAX_WAIT` in seconds (default 240).

The plugins are installed per computer, so this does not affect your other machines.

## Turn on the reviews

The plugins are installed with each project, unless you used `--no-reviews`. Each one starts working
once its server is running. [What they add](how-it-works.md#what-the-two-reviews-add) helps you
decide whether that is worth the memory.

For SonarQube:

1. Install Docker and the [SonarQube CLI](https://www.sonarsource.com/sonarqube/cli).
2. Start a server on `http://localhost:9000`. If you don't have one,
   [run one with Docker Compose](https://github.com/leejsinclair/sonarhook/tree/main/examples/server).
3. Log in once per computer: `sonar auth login -s http://localhost:9000`.

For Strata, install the model server with
[strata-setup](https://github.com/leejsinclair/strata-setup). Run `./stratactl check` first, to see
whether your hardware can take it. One setup it runs on is 32 GB of RAM with a 6 GB GTX 1660 Ti
graphics card, where the model used about 3.4 GB of graphics memory. This is an example, not a
minimum.

## Upgrade

1. Commit or set aside changes in `.claude` and `.specify`.
2. Preview: `./setup.sh DIR --upgrade --dry-run`
3. Upgrade: `./setup.sh DIR --upgrade`
4. Review the diff in the project and commit it.

From a checkout, run `git pull` first. With `curl`, run the install command again with `--upgrade`,
which downloads the latest script.

If a new Spec Kit release breaks something, hold the version back for one run:
`SPECKIT_VERSION=1.5.1 ./setup.sh` (or `COMPANION_VERSION`). This does not downgrade what is already
installed.

## Install only the plugin

In Claude Code:

```text
/plugin install lee-toolkit --marketplace leejsinclair/claude-setup
```

## Make your own copy

1. Fork this repository on GitHub and clone your fork.
2. Edit `user/settings.json` and the files in `user/rules/`.
3. Replace `leejsinclair/claude-setup` with your fork's name in `setup.sh` (the download address)
   and `lib/machine.sh` (the plugin marketplace).
4. Commit, push, and run `./setup.sh` from your clone.

If you already ran the original, first remove its marketplace with
`claude plugin marketplace remove claude-setup`. Settings already on the computer win, so edit
`~/.claude/settings.json` yourself to change those.

## Remove the setup

There is no uninstall command. Remove the parts you no longer want.

From a project:

1. Delete `.specify/`, the `speckit-*` folders in `.claude/skills/` and the two files in
   `.claude/rules/`.
2. In `.claude/settings.json`, delete the hooks whose command mentions `.specify/`.
3. Delete `.git/hooks/pre-commit` if it mentions `claude-quality`.
4. Remove the review plugins, from the project folder:

   ```sh
   claude plugin uninstall sonar-review@sonarhook --scope local
   claude plugin uninstall strata-review@strata-setup --scope local
   ```

5. Delete `sonar-project.properties` and any lint config that setup created and you don't want.

From your computer:

```sh
claude plugin uninstall lee-toolkit@claude-setup
claude plugin uninstall micro-kanban@speckit-mod-micro-kanban
claude plugin uninstall frontend-design@claude-plugins-official
rm ~/.claude/rules/coding-standards.md ~/.claude/rules/documentation.md
rm ~/.local/bin/claude-quality
uv tool uninstall specify-cli
uv tool uninstall lizard
uv tool uninstall ruff
npm uninstall -g jscpd markdownlint-cli2
rm -rf ~/.local/share/claude-setup
```

Skip any tool you use for something else.

The skills are in `~/.claude/skills/` (`find-skills` and the `research*` folders). Backups of
settings that setup changed are in `~/.claude/backups/`.
