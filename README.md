# Claude Code statusline

A Claude Code status line that shows model, effort, session cost, token usage, context %, prompt cache countdown, and git branch.

## Preview

With a Claude.ai plan, the status line also shows session and weekly usage:

![Plan billing](images/plan-billing.png)

With API billing, it shows the session cost only:

![API billing](images/api-billing.png)

## Requirements

- [Claude Code](https://code.claude.com)
- `jq`
- `git` (for the branch segment)

## Install

```bash
git clone https://github.com/SnowySailor/claude.git
cd claude
./install.sh
```

The installer:

1. Asks before it overwrites an existing, different `~/.claude/statusline.sh`.
2. Copies `statusline.sh` to `~/.claude/statusline.sh` with mode 755.
3. Merges `settings.json` into `~/.claude/settings.json` key by key:
   - It adds the keys that you do not have.
   - It does not touch the keys that only you have (for example, your `permissions.allow` and `permissions.deny` lists).
   - If a key has a different value in your file, it shows a checklist of these conflicts. `[x]` uses the repo value and `[ ]` keeps your value. All rows start checked. Press `q` to quit with no change to your settings.
   - If it does not run in a terminal (for example, when Claude runs it), it keeps your value for every conflict and lists them.
4. Before it writes a change, it backs up `~/.claude/settings.json` to `settings.json.bak.<timestamp>` in the same directory.

Restart Claude Code to see the new status line.

To use another config directory, set `CLAUDE_CONFIG_DIR`:

```bash
CLAUDE_CONFIG_DIR=/path/to/dir ./install.sh
```
