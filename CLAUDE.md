# CLAUDE.md

## Installer rules

- `install.ps1` stays thin. A tool's settings live in a repo file next to its other files (like `uv/uv.toml` beside `uv/tools.txt`), and `install.ps1` only points the tool at that file: an env var (`UV_CONFIG_FILE`), an include directive, a source line, or a symlink. It doesn't generate or merge config itself, so future defaults are added by editing one file, not `install.ps1`. Values that differ per machine go in a per-machine mechanism, like a user env var (`UV_CACHE_DIR`).
- `install.ps1` runs without admin. Anything that needs elevation (HKLM registry values like Developer Mode and `LongPathsEnabled`, and policies under `Software\Policies`, even in HKCU) goes in a `.reg` file under `registry/admin/`, with an undo file in `registry/undo/`, and `install-admin.ps1` imports it from an elevated shell. `install.ps1` only reads those values, which needs no admin, and warns when `install-admin.ps1` still needs running. The one exception left is `path/machine.txt`, which `install.ps1` adds to the machine PATH when it's elevated and warns about otherwise; moving it to `install-admin.ps1` would follow this rule.

## Decided

- Packages stay in `winget export` JSON plus `install.ps1`, not `winget configure` (DSC v3 YAML). The YAML export was about 1,160 lines, appended instead of overwriting, and regenerating it wiped hand edits, so it gained little over the existing script. Don't re-propose migrating packages or modules to it. A small hand-written settings-only YAML called from `install.ps1` would be an acceptable scope, if scripted Windows settings ever outgrow `registry/`.

## Open

- VS Code user settings aren't managed here yet, and Settings Sync isn't in use. The choice between Settings Sync and keeping the settings in this repo is deferred. Whatever is picked has to work across Windows and macOS, at work and at home; Settings Sync seemed doubtful for that when tried early on. One option not yet tried: Settings Sync with `settingsSync.ignoredSettings` and `settingsSync.ignoredExtensions` for machine-specific entries such as `files.dialog.defaultPath`, which is set by hand for now. Don't add VS Code handling to `install.ps1` unless asked.

## Testing the Claude hook

- In live checks of `claude/hooks/guard_shell.py`, use harmless inputs like `echo hi`, never text that looks like a real change (such as `az group create ...`), even as JSON piped to stdin. Approval prompts get read at a glance, and a harmless command that looks dangerous gets denied. The deny and ask cases belong in `guard_shell_cases.txt`, run by `guard_shell_test.py`.

## Python version is hardcoded in the Claude hook

- If a change touches the `Python.Python.3.*` package in `winget/winget-packages.json`, say so LOUDLY to the user: the PreToolUse and SessionStart hook commands in `claude/settings.json` and `$hookPython` in `install.ps1` all use `Python314` in their path and must change to match. Until they do, the hook can't run and lets every call through (only the permission rules still apply).
