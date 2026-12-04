#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
input="$(cat)"
[ -n "${HERDR_WORKSPACE_ID:-}" ] || exit 0
command="$(jq -r '.tool_input.command // empty' <<<"$input")"
grep -Eq 'herdr +(worktree +(create|open)|workspace +create)' <<<"$command" || exit 0
lead="$(bash "$ROOT/crews.sh" lead 2>/dev/null)"
[ -n "$lead" ] || exit 0
case "$command" in *"$lead · "*) exit 0 ;; esac

jq -n --arg lead "$lead" --arg root "$ROOT" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
  permissionDecisionReason: "This workspace is in the herdr crew of \"\($lead)\", so the new workspace belongs to that crew. Run the command again with a --label that starts with \"\($lead) · \" (for example --label \"\($lead) · <name>\"). If the new workspace belongs to a git repository, herdr-crews then moves its pane to another workspace, so the workspace and pane ids of the response are not valid: read the new ones with `bash \($root)/crews.sh wait <directory of the worktree>` before you use them."}}'
