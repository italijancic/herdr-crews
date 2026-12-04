#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
HERDR="${HERDR_BIN_PATH:-herdr}"
SOCKET="${HERDR_SOCKET_PATH:-$HOME/.config/herdr/herdr.sock}"
STATE="${HERDR_PLUGIN_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/herdr/plugins/herdr-crews}"
CONFIG="${HERDR_PLUGIN_CONFIG_DIR:-}/config"

separator=" · "
if [ -f "$CONFIG" ]; then
  value="$(sed -n 's/^separator=//p' "$CONFIG" | tail -1)"
  value="${value#\"}"
  [ -n "$value" ] && separator="${value%\"}"
fi

request() {
  printf '%s\n' "$1" | nc -U -w 2 "$SOCKET"
}

repos() {
  local id cwd dir
  "$HERDR" pane list | jq -r '[.result.panes[] | select(.cwd)] | group_by(.workspace_id)[] | first | "\(.workspace_id)\t\(.cwd)"' |
    while IFS=$'\t' read -r id cwd; do
      dir="$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || continue
      jq -nc --arg id "$id" --arg repo "$(basename "$(dirname "$dir")")" '{($id): $repo}'
    done | jq -sc 'add // {}'
}

leads() {
  if [ -f "$STATE/leads.json" ]; then cat "$STATE/leads.json"; else echo '[]'; fi
}

plan() {
  local members='{}'
  [ -f "$STATE/members.json" ] && members="$(cat "$STATE/members.json")"
  "$HERDR" workspace list | jq -c --arg sep "$separator" --argjson members "$members" --argjson leads "$(leads)" --argjson repos "$(repos)" -f "$ROOT/plan.jq"
}

mark() {
  local id="${2:-$(jq -r '.workspace_id // empty' <<<"${HERDR_PLUGIN_CONTEXT_JSON:-{\}}")}"
  id="${id:-${HERDR_WORKSPACE_ID:-}}"
  [ -n "$id" ] || { echo "no workspace" >&2; exit 2; }
  mkdir -p "$STATE"
  leads | jq -c --arg id "$id" --arg mode "$1" --argjson open "$("$HERDR" workspace list | jq -c '[.result.workspaces[].workspace_id]')" \
    '(if $mode == "unmark" or ($mode == "toggle" and index($id)) then . - [$id] else . + [$id] | unique end) | map(select(. as $l | $open | index($l)))' >"$STATE/leads.tmp"
  mv "$STATE/leads.tmp" "$STATE/leads.json"
}

adopt() {
  local pane tab=""
  for pane in $("$HERDR" pane list | jq -r --arg id "$1" '.result.panes[] | select(.workspace_id == $id) | .pane_id'); do
    if [ -z "$tab" ]; then
      tab="$("$HERDR" pane move "$pane" --new-workspace --label "$2" --no-focus | jq -r '.result.move_result.created_tab.tab_id // empty')"
      [ -n "$tab" ] || return 0
    else
      "$HERDR" pane move "$pane" --tab "$tab" --split right --no-focus >/dev/null
    fi
  done
}

apply() {
  local result steps step moved=1
  result="$(plan)" || return 1
  jq -c .members <<<"$result" >"$STATE/members.tmp" && mv "$STATE/members.tmp" "$STATE/members.json"
  steps="$(jq -c .steps <<<"$result")"
  [ "$steps" = "[]" ] && return 2
  while read -r step; do
    case "$(jq -r .type <<<"$step")" in
      move)
        request "$(jq -c '{id: "herdr-crews", method: "workspace.move_block", params: {workspace_ids: .ids, before_workspace_id: .before}}' <<<"$step")" >/dev/null
        moved=0
        ;;
      adopt)
        adopt "$(jq -r .id <<<"$step")" "$(jq -r .label <<<"$step")"
        moved=0
        ;;
      rename)
        "$HERDR" workspace rename "$(jq -r .id <<<"$step")" "$(jq -r .label <<<"$step")" >/dev/null
        ;;
    esac
  done < <(jq -c '.[]' <<<"$steps")
  return $moved
}

sync() {
  local i
  for i in 1 2 3 4 5 6 7 8; do
    apply
    [ $? -eq 0 ] || return 0
  done
}

case "${1:-sync}" in
  plan) plan | jq . ;;
  sync)
    mkdir -p "$STATE"
    lock="$STATE/lock"
    if ! mkdir "$lock" 2>/dev/null; then
      if [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
        rmdir "$lock" 2>/dev/null
        mkdir "$lock" 2>/dev/null || exit 0
      else
        touch "$STATE/dirty"
        exit 0
      fi
    fi
    trap 'rmdir "$lock" 2>/dev/null' EXIT
    while :; do
      rm -f "$STATE/dirty"
      sync
      [ -e "$STATE/dirty" ] || break
    done
    ;;
  lead)
    "$HERDR" workspace list | jq -r --arg sep "$separator" --argjson leads "$(leads)" --arg id "${2:-${HERDR_WORKSPACE_ID:-}}" -f "$ROOT/lead.jq"
    ;;
  mark|unmark|toggle)
    mark "$1" "${2:-}"
    exec bash "$0" sync
    ;;
  wait)
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      free="$("$HERDR" workspace list | jq -c '[.result.workspaces[] | select(.worktree == null) | .workspace_id]')"
      found="$("$HERDR" pane list | jq -c --arg cwd "${2%/}" --argjson free "$free" 'first(.result.panes[] | select(.cwd == $cwd) | select(.workspace_id as $id | $free | index($id)) | {workspace_id, pane_id})')"
      [ -n "$found" ] && { echo "$found"; exit 0; }
      sleep 1
    done
    exit 1
    ;;
  *) echo "usage: crews.sh [sync|plan|lead [workspace]|mark [workspace]|unmark [workspace]|wait <directory>]" >&2; exit 2 ;;
esac
