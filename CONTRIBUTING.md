# Contributing

## Where things belong

| What | Where |
|---|---|
| A hook or skill for every project | `plugin/` here. Raise the version in `plugin.json`, push, then run `claude plugin marketplace update claude-setup` and `claude plugin update lee-toolkit@claude-setup` |
| A hook or skill for one project | That project's `.claude/`, committed there |
| The generated `speckit-*` skills | Committed in each project; never edit or copy them here |
| A new version of grill-specify | `versions.env`, then `./setup.sh project DIR --upgrade` |
| A new version of Integrated TDD | Publish its release, then `./setup.sh project DIR --upgrade` |
| Your own settings | `user/settings.json` |
| Your coding standards and documentation rule | `user/rules/`, then `./setup.sh machine --upgrade` |
| Secrets | Never here. Use each project's `.env` |

## Lint and test

```sh
pre-commit install           # once per clone: lint changed files at each commit
pre-commit run --all-files   # lint every shell, Python and Markdown file now
tests/run.sh                 # seconds, no network
tests/clean-machine.sh       # full run in an Ubuntu container
tests/clean-machine.sh arch  # the same on Arch
```

If you don't have pre-commit: `uv tool install pre-commit`. CI runs the same linters and tests.
