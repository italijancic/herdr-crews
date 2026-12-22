# herdr-crews

Keep a crew of spaces together in herdr's native sidebar.

A crew is a lead space and the spaces that work for it: an orchestrator agent and one coding agent per repository, a server and its log tails, a ticket and its worktrees. herdr groups spaces only by git repository, so a crew that spans repositories ends up scattered across the sidebar. herdr-crews puts it back together:

![The same spaces in herdr's sidebar, without and with herdr-crews](docs/sidebar.svg)

## How it works

- Every space whose label starts with the same name, followed by the separator (` · ` by default), is in the same crew. A new space also joins a crew when its label starts with the name of the lead, or with the full label of a lead that has no separator: `New landing · docs` joins `New landing`.
- The lead is the first space of the crew in the sidebar. The other spaces move right below it, in their order, and get a `├` or `└` in front of their label.
- A member drops the crew name from its label, and shows the git repository of its first pane, if it has one and its label does not already name it.
- Rename the lead freely: the crew stays.
- When the lead closes, the next space leads. When only one space is left, its label goes back to normal.
- The **Regroup crews** action runs the same sync by hand.
- It runs on `workspace.created`, `workspace.renamed`, `workspace.closed`, `worktree.opened`, and at startup. It keeps the lead of each member in `members.json` in its state directory.

```mermaid
flowchart LR
  E["herdr event<br/>workspace.created · renamed · closed<br/>worktree.opened · startup"] --> S["crews.sh sync"]
  S --> R["read spaces, panes<br/>and their git repositories"]
  R --> P["plan.jq<br/>group spaces into crews"]
  P --> A["adopt<br/>move panes out of a repository"]
  P --> M["move<br/>put members below the lead"]
  P --> N["rename<br/>draw ├ and └"]
  A & M & N --> H[(herdr sidebar)]
  P --> J[(members.json)]
```

Because a space joins a crew by its label, any script can make one:

```sh
herdr workspace create --cwd ~/code/api --label 'PROJ-14 · api' --no-focus
```

## Install

```sh
herdr plugin install italijancic/herdr-crews
```

Requires herdr 0.9.5 or later, on macOS or Linux, and `bash`, `jq`, and `nc` with Unix socket support (`nc -U`).

## A lead without members

A space is a lead from its first member. To make a space a lead before that, so that an agent in it opens its first space in the crew, focus it and run the **Toggle crew lead** action, or:

```sh
bash "$ROOT/crews.sh" mark [workspace id]
bash "$ROOT/crews.sh" unmark [workspace id]
```

## Agents

A space joins a crew by its label, so an agent that opens a space from a crew must put the name of the lead in the label. Two commands help a script:

```sh
bash "$ROOT/crews.sh" lead              # the name of the crew of $HERDR_WORKSPACE_ID, or nothing
bash "$ROOT/crews.sh" wait <directory>  # the workspace and pane ids after the plugin moved a space out of its repository
```

`$ROOT` is `plugin_root` in `herdr plugin list --json`.

For Claude Code, `hooks/claude-code.sh` is a `PreToolUse` hook that does this for every agent: when an agent in a crew runs `herdr worktree create`, `herdr worktree open` or `herdr workspace create` with a label that does not name the lead, the hook blocks the command and tells the agent which label to use.

```mermaid
sequenceDiagram
  participant A as Agent in New landing
  participant H as hooks/claude-code.sh
  participant D as herdr
  A->>H: herdr worktree create --label 'docs'
  H-->>A: blocked: use the label 'New landing · docs'
  A->>H: herdr worktree create --label 'New landing · docs'
  H->>D: allowed
  D-->>D: herdr-crews puts the space under New landing
```

Add it to `~/.claude/settings.json`:

```json
{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash '<plugin_root>/hooks/claude-code.sh'", "timeout": 10}]}]}}
```

## Settings

Change the separator in `$(herdr plugin config-dir herdr-crews)/config`:

```
separator=": "
```

## Limits

- herdr draws a space that belongs to a git repository under that repository, and a plugin cannot change that. When the label of such a space starts with the name of a crew, the plugin moves its panes to a new space that is free of the repository, and that space joins the crew. The processes in the panes keep running. The tabs of the old space become one tab.
- The plugin renames spaces to draw the tree. A label that you set by hand to start with `├ ` or `└ ` is treated as a member.

## Tests

```sh
bash tests/plan.sh
bash tests/live.sh
```

`tests/live.sh` needs a running herdr with the plugin installed. It makes spaces and git repositories in a temporary directory, and closes them at the end.

## License

MIT
