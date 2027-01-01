---
name: pr-create
description: Commit the current work, push it to a branch and open a pull request against the default branch. Use when the user asks to create, open or raise a pull request.
---

Commit the work in the tree, push it and open a pull request. Anything the user adds to the
request is guidance on scope, branch name or title. The project's own instructions
(`CLAUDE.md`, `CONTRIBUTING.md`) win over the steps below.

1. Find the base branch: `gh repo view --json defaultBranchRef -q .defaultBranchRef.name`.
2. Run `git status` and `git diff` and work out what belongs to this change. If the tree
   holds unrelated work, list the groups and ask which to include. Never use `git add -A`
   or `git add .`.
3. Run the project's checks. Take them from `CLAUDE.md`; if it names none, use the lint,
   type check, test and build targets in `package.json`, the `Makefile` or the equivalent.
   Stop and report if any fails. If there are none, say so in the pull request.
4. Branch. Using this skill is the request for a branch, so:
   - on the base branch, create one that follows the names in `git branch -r`, or else
     `<type>/<what-changed>` in kebab case (`feat/`, `fix/`, `docs/`, `chore/`);
   - on any other branch, stay on it.
5. Stage the chosen files by path. Check that nothing secret, ignored or generated at run
   time is staged (`.env`, lock files of running tools, caches, build output,
   `.claude/settings.local.json`).
6. Commit in the style of `git log`. Say what changed, and why when the subject is not
   enough. End with the commit trailers the harness requires.
7. Push with `git push -u origin <branch>`. Never force-push.
8. If the branch already has an open pull request (`gh pr view`), the push has updated it:
   report its URL and stop. Otherwise run `gh pr create --base <base>`:
   - title: the commit subject, or a summary if there are several commits;
   - body: what changed, how it was verified, and anything left out or not verified. Use
     the repository's pull request template if it has one. End with the attribution line
     the harness requires.
9. Report the URL, the branch and any files left uncommitted. Do not merge.
