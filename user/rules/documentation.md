# Documentation

Applies when you write or restructure Markdown that explains how a repository or a feature works.
It does not apply to Spec Kit files (`specs/`, `.specify/`, generated `speckit-*` skills), agent
instructions (`CLAUDE.md`, `.claude/`), changelogs or pull request text. The repository's own
documentation conventions come first.

## Diátaxis (<https://diataxis.fr/>)

Decide what the reader needs before you write, with two questions: is this about doing or
understanding, and is the reader learning or working?

| | Learning | Working |
|---|---|---|
| Doing | Tutorial: a lesson that succeeds at every step | How-to guide: steps to a goal |
| Understanding | Explanation: why it is this way | Reference: what there is |

- Tutorial: one path, no choices, show what to expect after each step, explain very little.
- How-to guide: name the goal in the title, assume competence, only the steps it needs.
- Reference: facts only, complete and consistent, ordered like the code it describes.
- Explanation: design, reasons, constraints and alternatives; no instructions.
- Keep one type per page or section, and link to the others instead of mixing them in.
- Write only what is needed now. Do not create empty sections or a folder for each type.
- When editing, improve the part you are working on; do not reorganise the rest unasked.
