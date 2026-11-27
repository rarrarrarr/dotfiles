# CLAUDE.md

## Git state

- I commit and push on my own between turns. Before saying anything about what is or isn't committed, pushed, or pending, run `git status` in that same turn. Never assume from earlier edits in the conversation. If you haven't checked, don't mention commit state.

## Python version is hardcoded in the Claude hook

- If a change touches the `Python.Python.3.*` package in `winget/winget-packages.json`, say so LOUDLY to the user: the PreToolUse and SessionStart hook commands in `claude/settings.json` and `$hookPython` in `install.ps1` all use `Python314` in their path and must change to match. Until they do, the hook can't run and lets every call through (only the permission rules still apply).
