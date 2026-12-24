---
name: sandbox-test
description: Test install.ps1 on a fresh Windows in Windows Sandbox (through the windows-sandbox MCP server), in a console window the user can watch, then report what failed or warned with proposed fixes. Use when the user asks to test install.ps1 on a clean or fresh machine, or types /sandbox-test.
argument-hint: "[pushed|local] [nonadmin] [full] [ids <id,id...>]"
---

# Test install.ps1 in Windows Sandbox

Runs install.ps1 the way a person on a fresh PC would, in a visible PowerShell window in
a disposable Windows Sandbox. Then reports each failure or warning, with a proposed fix.

Arguments, in any order:

- `pushed` (default): test what's on GitHub, by typing the README's fresh-machine command.
- `local`: test the working tree, uncommitted changes included, copied into the guest.
- `full`: install the whole winget list. Without it, the run passes `-MinimalWinget`
  (only the packages in `winget/minimal.txt`), which takes minutes instead of hours.
- `ids <id,id...>`: more winget package IDs, passed to install.ps1 as `-WingetIds`.
- `nonadmin`: run install.ps1 without elevation, as a person usually would, instead of
  as the sandbox's administrator. Read `nonadmin.md` in this folder first: it changes
  steps 3, 4, 6 and 7. Without `nonadmin`, don't read it.

Files in this folder (`.claude/skills/sandbox-test/` in the repo; sandbox_copy_in needs
the absolute path). Other repos' tests download them from GitHub by these names (see the
last section), so a rename breaks those tests:

- `guest-prep.ps1`: run in the guest before anything else. It turns off Smart App
  Control, without which every MSI package waits about 2 minutes (see its header), and
  prints facts about the guest. It refuses to run outside the sandbox.
- `guest-watch.ps1`: prints which installers run while install.ps1 runs, with timings.
- `guest-report.ps1`: after a run, prints `steps.txt`, the transcript without its noise
  (winget's license lines, download URLs and progress bars, git's and uv's progress, and
  long runs of indented lines such as per-value registry diffs, cut to their first 3),
  and one `ok`/`FAIL` line per check that the tools work. It reads only. A full first
  transcript is about 20 KB, and its summary about 10 KB.
- `nonadmin.md`: the steps' changes for a `nonadmin` run. Not a guest file.

## Rules

- Don't edit, commit or push anything until the user has seen the report and agreed to
  specific fixes.
- Everything that changes a machine runs in the guest. Never run `guest-prep.ps1` on the
  host, and never put its Smart App Control change in install.ps1.
- Don't copy secrets or credentials into the guest, and don't sign in to anything there.
  The repo is public, so nothing needs auth.
- The `windows-sandbox` tools are deferred: load them with ToolSearch
  (`select:mcp__windows-sandbox__sandbox_start,...`). If there are none, stop and say so:
  sandbox-mcp is registered by hand, per machine, and needs Windows 11 Pro with Sandbox.
- Keep the user posted with a short line at each stage. They're likely watching the
  sandbox window.

## Steps

1. **Check what will be tested.** Run `git status` and `git fetch`.
   - `pushed`: if HEAD isn't origin/main, or the tree has changes, say what won't be
     tested and ask whether to go on. The README command downloads from the `main` URL,
     which can lag a push by a few minutes. Compare hashes, not the files (install.ps1
     is about 45 KB, so printing it costs about 11k tokens), and wait if they differ:

     ```bash
     [ "$(curl -fsSL https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1 | git hash-object --stdin)" = "$(git rev-parse origin/main:install.ps1)" ] && echo same || echo differs
     ```

   - `local`: pack the whole working tree, `.git` included, into a zip in the
     scratchpad (`tar.exe -a -c -f <zip> -C <repo> .`). It's small.

2. **Start the sandbox:** `sandbox_start` with `network: on`. The default 4 GB of memory
   has been enough. Note the `runDir` it returns.

3. **Prepare the guest.** `sandbox_copy_in` the three .ps1 files to `C:\test\` (one file per
   call: copying a folder fails). Then `sandbox_exec`:
   `powershell -ExecutionPolicy Bypass -File C:\test\guest-prep.ps1`.
   Check that `smart-app-control` ends in `0`, and keep the facts for the report.
   - `local` only: copy the zip in too, and extract it to `$HOME\src\dotfiles` with
     `tar.exe -x -f <zip> -C <folder>`. The host clone's origin is SSH, which the guest
     can't use, so install.ps1's pull would warn for that reason alone. git isn't
     installed yet, so switch it to HTTPS with a text edit of `.git\config`: replace
     `git@github.com:` with `https://github.com/`.

4. **Open a console the user can watch.** `sandbox_launch`
   `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe` with `cwd`
   `C:\Users\WDAGUtilityAccount`, and note its pid. Type each command with `sandbox_type`
   (pid set) and `literal: true`, then send `{ENTER}` in a separate call with
   `literal: false`. Never type a command with `literal: false`: that reads it as SendKeys,
   where `+ ^ % ~ ( ) [ ] { }` are key codes, and these commands contain several of them.
   Type and run:
   1. `Start-Transcript C:\test\run.log` (so the output can be read back).
   2. The install command, as one line between a start time and a result line:
      `$t = Get-Date; <install command>; "==> install exit=$LASTEXITCODE seconds=$([int]((Get-Date) - $t).TotalSeconds)" | Tee-Object -Append C:\test\steps.txt`
      where `<install command>` is:
      - `pushed`: `powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1))) -MinimalWinget"`,
        or with `full`, the README's plain `irm ... | iex` command.
      - `local`: `powershell -ExecutionPolicy Bypass -File C:\Users\WDAGUtilityAccount\src\dotfiles\install.ps1 -MinimalWinget`
        (leave off `-MinimalWinget` with `full`).
      - With `ids`, add `-WingetIds <id,id...>` to either.

      The result line gives the exit code and time; a run that throws exits non-zero.
      It's in the same format as other repos' step results, which share `steps.txt`.
      The command itself isn't wrapped or piped, so its output (winget's progress bars,
      colors) looks exactly as it would to a person.

5. **Watch it.** `sandbox_exec`
   `powershell -ExecutionPolicy Bypass -File C:\test\guest-watch.ps1 -WindowPid <pid>`
   with `timeoutSec` 1560. Repeat until it prints that install.ps1 has ended. Its output
   is how to tell the run started, so don't take a screenshot for that (one costs about
   1k tokens). If it says install.ps1 ended within seconds of a first run, the line
   didn't run: read the transcript (step 6) or take a screenshot then. With
   `-MinimalWinget`, a first run took about 3 minutes (2026-11-30), and a second about
   15 seconds. If one
   installer runs for minutes at low CPU, take a screenshot and look for its log (winget
   keeps installer logs in
   `%LOCALAPPDATA%\Packages\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\LocalState\DiagOutputDir`).

6. **Read the result** in one `sandbox_exec`:
   `powershell -ExecutionPolicy Bypass -File C:\test\guest-report.ps1 -LastRun`.
   Don't read `run.log` whole. Check that the `==> install` line says `exit=0` and the
   transcript reached `==> Done`, and collect every `WARNING:` and error. The checks
   reload PATH from the registry, as a new terminal would, and cover `git`, `pwsh`,
   `node` (from mise's shims), `npm`, `uv`, `mise`, each package in `npm/packages.txt`,
   `uv/tools.txt`, `dotnet/tools.txt` and `scoop/apps.txt`, uv's and .NET's tool folders on PATH, `UV_CONFIG_FILE`, the hook's Python, and
   the `~\.claude` and mise config links. Each `FAIL` goes in the report. When the summary
   hides what caused a failure, read just that part with `-Raw` (the whole transcript,
   header aside), for example piped to `Select-String -Context 20,5 '<error text>'`.

7. **Run it again.** Type the same line in the same console, with `install-2` in place of
   `install`, and watch it as in step 5. Read it with
   `guest-report.ps1 -LastRun -NoChecks`, which leaves out run 1 (the same transcript holds
   both). A second run should change nothing: every step says "already", and no
   registry file is imported.

8. **Stop the sandbox** with `sandbox_stop`, unless the user wants to look around first.

## Report

Lead with the result: which steps passed, which failed, and how long the run took.
Then, for each failure or warning: the step, the error text, the likely cause, and a
proposed fix that follows the Installer rules in the repo's CLAUDE.md (install.ps1 stays
thin and runs without admin). End with the `runDir`, and what wasn't tested.

Say which of these apply, so they aren't "fixed" for real machines by mistake:

- **Administrator unless `nonadmin`.** Without `nonadmin`, the run takes the elevated
  path (symlinks work without Developer Mode, `path/machine.txt` is written). With it,
  see `nonadmin.md` for what it does and doesn't reproduce. Either way,
  `path/machine.txt` lists nothing as of 2026-12-01, so its warning isn't exercised.
- **Expected warnings:** `user.email` isn't set; with `-MinimalWinget`, the mpv folder in
  `path/user.txt` doesn't exist; the three `registry/admin/` files need
  `install-admin.ps1`.
- **No X: drive,** so the clone goes to `~\src\dotfiles`.
- **Only output read through `sandbox_exec`** (not the visible window) shows garbled UTF-8
  and NativeCommandError wrappers around stderr. Those come from the redirection, not the
  script.
- **Slow MSI installs** mean `guest-prep.ps1` didn't turn off Smart App Control.

## Testing another repo on top of this one

Another repo can test that it builds and runs on a machine set up by these dotfiles. Its
own skill points a session in that repo at this file on GitHub. Such a session isn't in
a dotfiles clone, so it runs what's pushed.

**Fetch files through GitHub's API, not raw.githubusercontent.com.** The raw URLs are
cached, and for several minutes after a push they can serve an older copy (seen on
2026-11-30, when the cached SKILL.md lacked this very section). The API serves `main` as
it is, and needs no sign-in for this public repo (60 requests an hour per IP address,
far more than a run uses):

```bash
curl -fsSL -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/rarrarrarr/dotfiles/contents/.claude/skills/sandbox-test/SKILL.md?ref=main"
```

(`gh api` with the same path and header works too, for someone over that limit and
signed in to `gh`.)

Then follow the steps above with these changes:

- **Step 1:** skip the git checks; there's no dotfiles clone, and the run tests `main`.
  One check still applies: the install command downloads install.ps1 from the cached
  raw URL, as a person's would, so compare its hash with the API copy's, and wait a few
  minutes if they differ. Compare hashes, not the files: install.ps1 is about 45 KB.

  ```bash
  [ "$(curl -fsSL https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1 | sha256sum)" = "$(curl -fsSL -H "Accept: application/vnd.github.raw" "https://api.github.com/repos/rarrarrarr/dotfiles/contents/install.ps1?ref=main" | sha256sum)" ] && echo same || echo differs
  ```

- **Step 3:** download the scripts in the guest from the API instead of copying them
  in, before running `guest-prep.ps1`:

  ```powershell
  New-Item -ItemType Directory -Force C:\test | Out-Null
  $base = 'https://api.github.com/repos/rarrarrarr/dotfiles/contents/.claude/skills/sandbox-test'
  foreach ($f in 'guest-prep.ps1', 'guest-watch.ps1', 'guest-report.ps1') {
      Invoke-RestMethod "$base/$f`?ref=main" -Headers @{ Accept = 'application/vnd.github.raw' } -OutFile "C:\test\$f"
  }
  ```

- **Step 4:** use the `pushed` command, adding `-WingetIds` with the packages the repo
  needs that `winget/minimal.txt` doesn't have (or use `full`).
- **Steps 7 and 8:** skip them. Leave the sandbox running and the console open (note its
  pid), and go on with the repo's own steps in that same console. First type
  `$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`
  there: install.ps1 ran as a child process, so this console still has the PATH from
  before it, without git, dotnet or mise's shims. (A person would open a new terminal.)
  Other variables install.ps1 set, like `UV_CONFIG_FILE`, need the same if the repo uses
  them.
- **Report:** say which problems are in the dotfiles (install.ps1 or its lists), and
  propose those fixes for this repo, not the other one.

How the other repo's code gets into the guest is up to its own skill. The rule against
signing in to anything applies there too, so a private repo can't be cloned in the guest:
copy it in, for example as a `git bundle` of committed history, which leaves out the
ignored files where local secrets live.
