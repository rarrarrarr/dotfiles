# /// script
# requires-python = ">=3.8"
# dependencies = []
# ///
"""PreToolUse hook for the Bash, PowerShell and Monitor tools.

All three take tool_input.command. The matcher is in ~/.claude/settings.json,
which install.ps1 (Windows) or install.sh (Linux, macOS) links to
dotfiles/claude/settings.json (this folder is linked as ~/.claude/hooks the
same way). No backslashes in this docstring: Python 3.12+ warns on every run.
If an MCP server adds a run-a-command tool, add its mcp__<server>__<tool> name
to the matcher (and check which tool_input field holds the command).

Claude Code passes the tool call as JSON on stdin. This searches the whole
command text, so wrappers (cmd /c, pwsh -c, bash -c, a && b) are caught too;
permission rules only match the start of a command.

Prints a deny or ask decision, or nothing to let normal permissions decide.
Text matching stops mistakes and obvious prompt injection; it is not a wall
(variables, base64 or a written-then-run script can still get around it).
If this script itself errors, Claude Code lets the call through (fail-open).

Stdlib only. Run with `python -I` so nothing in the working folder can be
imported in place of the standard library.
"""
import json
import re
import sys

AZ_CHAIN = r"\baz\s+(?:[a-z][\w-]*\s+)*?"  # "az" plus subcommand words, no flags
END = r"""(?=$|[\s;|&)"'])"""

DENY = [
    ("az command that prints secrets",
     AZ_CHAIN + r"(?:appsettings\s+list|keys\s+list|list-keys?|show-connection-string"
     r"|list-publishing-(?:credentials|profiles))" + END),
    ("az command that prints a Key Vault secret",
     r"\baz\s+keyvault\s+secret\s+(?:show|download)\b"),
    # A script may take a token itself (prodictions' scripts/logs.mjs does); the hook only sees
    # the command Claude types, so this stops one being printed into the conversation.
    ("az command that prints an access token",
     r"\baz\s+account\s+get-access-token\b"),
    ("env file (.env, .env.*)",
     r"""(?:^|[\s"'/\\=:])\.env(?:\.[\w.-]+)?(?![\w-])"""),
    ("local.settings.json", r"local\.settings\.json"),
    ("Azure CLI credentials folder (.azure)", r"[\\/]\.azure(?:[\\/]|(?![\w-]))"),
    ("SSH folder (.ssh)", r"[\\/]\.ssh(?:[\\/]|(?![\w-]))"),
    ("GitHub CLI token file", r"GitHub CLI[\\/]|[\\/]gh[\\/]hosts\.yml"),
]

VERBS = (r"create|update|delete|set|add|remove|assign|purge|recover|restore"
         r"|restart|start|stop|import|invoke|run-command|renew|reset|sync|swap"
         r"|(?:upload|deploy|publish|regenerate|register|unregister)[\w-]*")
ASK = [
    ("git commit or push",
     r"""\bgit(?:\s+-[cC]\s+(?:"[^"]*"|'[^']*'|\S+))*\s+(?:commit|push)\b"""),
    ("az command that changes something", AZ_CHAIN + "(?:" + VERBS + ")" + END),
    ("az rest, login or logout", r"\baz\s+(?:rest|login|logout)\b"),
]

DENY = [(name, re.compile(p, re.I)) for name, p in DENY]
ASK = [(name, re.compile(p, re.I)) for name, p in ASK]


def decide(decision, reason):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": decision,
        "permissionDecisionReason": reason}}))
    sys.exit(0)


def main():
    call = json.loads(sys.stdin.buffer.read().decode("utf-8"))
    cmd = str((call.get("tool_input") or {}).get("command") or "")
    if not cmd:
        return
    for name, rx in DENY:
        if rx.search(cmd):
            decide("deny", "Blocked by ~/.claude/hooks/guard_shell.py: %s." % name)
    for name, rx in ASK:
        if rx.search(cmd):
            decide("ask", "guard_shell.py: %s needs your OK." % name)


if __name__ == "__main__":
    main()
