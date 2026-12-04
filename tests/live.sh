#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HERDR="${HERDR_BIN_PATH:-herdr}"
T="ZZ$$"
TMP="$(cd "$(mktemp -d)" && pwd -P)"
total=0
failed=0

labels() {
  local ids
  ids="$("$HERDR" pane list | jq -c --arg tmp "$TMP" '[.result.panes[] | select((.cwd // "") | startswith($tmp)) | .workspace_id] | unique')"
  "$HERDR" workspace list | jq -r --argjson ids "$ids" '[.result.workspaces[] | select(.worktree == null) | select(.workspace_id as $id | $ids | index($id)) | .label] | join(" | ")'
}

expect() {
  local name="$1" expected="$2" actual="" i
  total=$((total + 1))
  for i in $(seq 1 20); do
    actual="$(labels)"
    [ "$actual" = "$expected" ] && return 0
    sleep 1
  done
  failed=$((failed + 1))
  printf 'FAIL %s\n  expected %s\n  actual   %s\n' "$name" "$expected" "$actual"
}

same() {
  total=$((total + 1))
  [ "$2" = "$3" ] && return 0
  failed=$((failed + 1))
  printf 'FAIL %s\n  expected %s\n  actual   %s\n' "$1" "$2" "$3"
}

space() {
  "$HERDR" workspace create --cwd "$1" --label "$2" --no-focus | jq -r .result.workspace.workspace_id
}

close_all() {
  local id
  for id in $("$HERDR" pane list | jq -r --arg tmp "$TMP" '[.result.panes[] | select((.cwd // "") | startswith($tmp)) | .workspace_id] | unique[]'); do
    bash "$ROOT/crews.sh" unmark "$id" >/dev/null 2>&1
    "$HERDR" workspace close "$id" >/dev/null 2>&1
  done
}

hook() {
  local out
  out="$(jq -nc --arg command "$2" '{tool_input: {command: $command}}' | HERDR_WORKSPACE_ID="$1" bash "$ROOT/hooks/claude-code.sh")"
  if [ -n "$out" ]; then jq -r .hookSpecificOutput.permissionDecision <<<"$out"; else echo allow; fi
}

cleanup() {
  close_all
  rm -rf "$TMP"
}
trap cleanup EXIT

for repo in repo-a repo-b; do
  git init -q "$TMP/$repo"
  git -C "$TMP/$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  for n in 1 2; do git -C "$TMP/$repo" worktree add -q "$TMP/wt/$repo-$n" -b "t$n"; done
done

lead="$(space "$TMP" "$T-1 · one ticket")"
same "a lead without members has no crew" "" "$(bash "$ROOT/crews.sh" lead "$lead")"
space "$TMP/wt/repo-a-1" "$T-1 · repo-a" >/dev/null
same "the hook lets the label of the ticket pass" "allow" "$(hook "$lead" "herdr workspace create --cwd x --label '$T-1 · repo-b'")"
space "$TMP/wt/repo-b-1" "$T-1 · repo-b" >/dev/null
expect "one ticket, one coder per repository" "$T-1 · one ticket | ├ repo-a | └ repo-b"
"$HERDR" workspace close "$lead" >/dev/null
expect "the lead closes: the first coder leads" "repo-a | └ repo-b"
close_all
sleep 2

lead="$(space "$TMP" "$T Project")"
bash "$ROOT/crews.sh" mark "$lead"
same "a marked lead has a crew" "$T Project" "$(bash "$ROOT/crews.sh" lead "$lead")"
same "the hook blocks a label without the crew" "deny" "$(hook "$lead" "herdr worktree open --cwd x --path y --label '$T-2 · sub one' --no-focus")"
same "the hook lets a label with the crew pass" "allow" "$(hook "$lead" "herdr worktree open --cwd x --path y --label '$T Project · $T-2 · sub one' --no-focus")"
"$HERDR" worktree open --cwd "$TMP/repo-a" --path "$TMP/wt/repo-a-2" --label "$T Project · $T-2 · sub one" --no-focus >/dev/null
member="$(bash "$ROOT/crews.sh" wait "$TMP/wt/repo-a-2" | jq -r .workspace_id)"
expect "a sub-ticket in a git worktree joins the project" "$T Project | └ repo-a · $T-2 · sub one"
same "a member knows its crew" "$T Project" "$(bash "$ROOT/crews.sh" lead "$member")"
space "$TMP/wt/repo-b-1" "$T Project · $T-2 · repo-b" >/dev/null
expect "a coder of the sub-ticket joins the project" "$T Project | ├ repo-a · $T-2 · sub one | └ $T-2 · repo-b"
"$HERDR" workspace rename "$lead" "$T Renamed" >/dev/null
expect "the lead is renamed" "$T Renamed | ├ repo-a · $T-2 · sub one | └ $T-2 · repo-b"
"$HERDR" worktree open --cwd "$TMP/repo-b" --path "$TMP/wt/repo-b-2" --label "$T Renamed · $T-3 · sub two" --no-focus >/dev/null
expect "a second sub-ticket joins the renamed lead" "$T Renamed | ├ repo-a · $T-2 · sub one | ├ $T-2 · repo-b | └ repo-b · $T-3 · sub two"

echo "$((total - failed))/$total passed"
[ "$failed" -eq 0 ]
