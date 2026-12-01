# Personal instructions (all projects)

## Git state

- I commit and push on my own between turns. Before saying anything about what is or isn't committed, pushed, or pending, run `git status` in that same turn. Never assume from earlier edits in the conversation. If you haven't checked, don't mention commit state.
- A UserPromptSubmit hook adds `git status --short --branch` for the session's folder to each of my messages. Go by that, not by earlier turns. It doesn't cover other repos, or changes made after the message was sent: run `git status` for those.
