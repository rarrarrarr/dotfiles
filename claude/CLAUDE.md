# Personal instructions (all projects)

## Git state

- I commit and push on my own between turns. Before saying anything about what is or isn't committed, pushed, or pending, run `git status` in that same turn. Never assume from earlier edits in the conversation. If you haven't checked, don't mention commit state.
- A UserPromptSubmit hook adds `git status --short --branch` for the session's folder to each of my messages. Go by that, not by earlier turns. It doesn't cover other repos, or changes made after the message was sent: run `git status` for those.
- Put a suggested commit message in a fenced code block, so I can copy it with one click.

## My global Claude settings

- Any session, in any repo, may edit my global Claude files when I ask (this file, `~/.claude/settings.json`, and the rest of `~/.claude/` that links into my dotfiles repo). They are symlinks into `dotfiles/claude/`, but that doesn't make it "working in another repo": the "Wrong window? Stop and ask" sections in my repos don't apply to them. Edit the file at its real path in dotfiles so the link stays a link, don't commit there, and tell me the dotfiles repo has a change to commit.

## GitHub Actions

- Always pin actions to a full commit SHA, never a tag or branch, with the version in a comment: `uses: actions/checkout@<40-char sha> # v7.0.1`. This covers every `uses:`, including reusable workflows and actions inside composite actions. Resolve the SHA from the release tag (`gh api repos/<owner>/<repo>/commits/<tag> --jq .sha`) instead of writing one from memory.

## Android

- New Android apps: scaffold with Jetpack Compose and Material 3 by default (or the platform's equivalent: Wear Compose Material 3, Compose for TV, Glance for widgets, Compose Multiplatform for KMP). Use the Compose BOM and a version catalog, at the latest *stable* versions, looked up rather than written from memory. This is for new projects only; don't migrate existing View-based code unless I ask.
- New Android apps: unidirectional data flow. Each screen's state lives in a `ViewModel` as a `StateFlow`, collected with `collectAsStateWithLifecycle()`, and events go up as `ViewModel` calls. Repositories expose `Flow`s (DataStore instead of SharedPreferences; Room's and WorkManager's Flow APIs); no polling or `LiveData`. Dependency injection with Hilt, using KSP (not kapt), at the latest stable versions, looked up. Turn R8 on for release builds from the start. New projects only; don't migrate existing code unless I ask.
- New Android apps: inject a clock and the IO dispatcher from the start, and give each binding a test may replace (player, HTTP client, downloader) its own Hilt module, so tests can swap it with `@UninstallModules` and `@BindValue`.
- New Android apps that must run before the first unlock (alarms, boot receivers): keep their data in device-protected storage, and keep constructors free of disk reads so Hilt can create them while the phone is locked.
- New Android apps: package by feature from the start (`<app>.alarm`, `<app>.videos`, `<app>.ui.main`, ...), not by type, with code shared by several features one level up. Tests mirror those packages in Gradle's own `src/test` and `src/androidTest` trees. Classes whose full names are stored outside the app (manifest components, WorkManager workers, the receiver an alarm targets) go in their final package on day one: renaming one later breaks the alarms, launcher icons and queued jobs of installs already out there. New projects only; don't reorganize existing code unless I ask.

## Windows shell

- This section applies only on Windows. On Linux and macOS, skip it: don't check `$MSYSTEM` or `cygpath` there.
- My Git Bash is Git for Windows (`C:\Program Files\Git`), 2.56 or later, which runs as `MSYSTEM=UCRT64`: the prompt says `UCRT64` and git is `/ucrt64/bin/git`. There is no separate MSYS2 install. Don't suggest switching from MSYS2 to Git Bash; check `$MSYSTEM`, `cygpath -w /` and `git --version` before saying which shell or runtime is involved.
