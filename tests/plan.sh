#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.."
total=0
failed=0

check() {
  local name="$1" labels="$2" expected="$3" members="${4:-}" saved="${5:-}" repos="${6:-}" leads="${7:-[]}" actual
  [ -n "$members" ] || members="{}"
  [ -n "$repos" ] || repos="{}"
  total=$((total + 1))
  actual="$(jq -nc --arg labels "$labels" '{result: {workspaces: ($labels | split("|") | to_entries | map({workspace_id: "w\(.key)", label: (.value | ltrimstr("@"))} + if .value | startswith("@") then {worktree: {repo_name: "api"}} else {} end))}}' \
    | jq -c --arg sep " · " --argjson members "$members" --argjson repos "$repos" --argjson leads "$leads" -f plan.jq)"
  if [ "$(jq -c .steps <<<"$actual")" != "$expected" ] || { [ -n "$saved" ] && [ "$(jq -c .members <<<"$actual")" != "$saved" ]; }; then
    failed=$((failed + 1))
    printf 'FAIL %s\n  expected %s %s\n  actual   %s\n' "$name" "$expected" "$saved" "$actual"
  fi
}

check "no crew" "api|AI-1 · a|AI-2 · b" '[]' '{}' '{}'
check "crew already in place" "AI-1 · lead|├ a|└ b|other" '[]' '{"w1":"w0","w2":"w0"}' '{"w1":"w0","w2":"w0"}'
check "new members at the end" "AI-1 · lead|other|AI-1 · a|AI-1 · b" \
  '[{"type":"move","ids":["w0","w2","w3"],"before":"w1"},{"type":"rename","id":"w2","label":"├ a"},{"type":"rename","id":"w3","label":"└ b"}]' '{}' '{"w2":"w0","w3":"w0"}'
check "a member keeps the rest of its name" "AI-1 · lead|AI-1 · AI-2 · a" \
  '[{"type":"rename","id":"w1","label":"└ AI-2 · a"}]'
check "new member joins a crew" "AI-1 · lead|└ a|AI-1 · b" \
  '[{"type":"rename","id":"w1","label":"├ a"},{"type":"rename","id":"w2","label":"└ b"}]' '{"w1":"w0"}' '{"w1":"w0","w2":"w0"}'
check "a renamed lead keeps its crew" "FLA-New Landing|├ a|└ b" '[]' '{"w1":"w0","w2":"w0"}' '{"w1":"w0","w2":"w0"}'
check "new member joins a renamed lead" "FLA-New Landing|└ a|FLA-New Landing · b" \
  '[{"type":"rename","id":"w1","label":"├ a"},{"type":"rename","id":"w2","label":"└ b"}]' '{"w1":"w0"}' '{"w1":"w0","w2":"w0"}'
check "lead at the end of the list" "other|AI-1 · lead|x|AI-1 · a" \
  '[{"type":"move","ids":["w1","w3"],"before":"w2"},{"type":"rename","id":"w3","label":"└ a"}]'
check "lead closed: first member leads" "├ a|└ b" \
  '[{"type":"rename","id":"w0","label":"a"}]' '{"w0":"w9","w1":"w9"}' '{"w1":"w0"}'
check "last member closed" "AI-1 · lead|├ a" '[{"type":"rename","id":"w1","label":"└ a"}]' '{"w1":"w0"}'
check "alone again" "x|└ a" '[{"type":"rename","id":"w1","label":"a"}]' '{"w1":"w9"}' '{}'
check "two crews" "A · 1|B · 1|A · 2|B · 2" \
  '[{"type":"move","ids":["w0","w2"],"before":"w1"},{"type":"rename","id":"w2","label":"└ 2"},{"type":"rename","id":"w3","label":"└ 2"}]'
check "a git worktree stays out of the crew" "AI-1 · lead|x|@AI-1 · wt" '[]'
check "a git worktree loses its mark" "AI-1 · lead|@└ AI-1 · wt" '[{"type":"rename","id":"w1","label":"AI-1 · wt"}]'
check "a member shows its repository" "AI-1 · lead|AI-1 · a|AI-1 · web · b" \
  '[{"type":"rename","id":"w1","label":"├ api · a"},{"type":"rename","id":"w2","label":"└ web · b"}]' '' '' '{"w0":"api","w1":"api","w2":"web"}'
check "a git worktree with the name of a crew is adopted" "AI-1 · lead|└ a|@AI-1 · wt" \
  '[{"type":"adopt","id":"w2","label":"AI-1 · wt"}]' '{"w1":"w0"}'
check "a git worktree with the name of a space without separator is adopted" "New landing|@New landing · wt|@other · wt" \
  '[{"type":"adopt","id":"w1","label":"New landing · wt"}]'
check "a space joins a lead without separator" "New landing|x|New landing · a" \
  '[{"type":"move","ids":["w0","w2"],"before":"w1"},{"type":"rename","id":"w2","label":"└ a"}]' '' '{"w2":"w0"}'
check "a marked lead with a separator adopts a git worktree" "AI-1 · lead|@AI-1 · wt" \
  '[{"type":"adopt","id":"w1","label":"AI-1 · wt"}]' '' '' '' '["w0"]'
check "a marked lead does not join itself" "AI-1 · lead|AI-1 · a" \
  '[{"type":"rename","id":"w1","label":"└ a"}]' '' '{"w1":"w0"}' '' '["w0"]'
check "label without a name before the separator" " · a| · b" '[]'

echo "$((total - failed))/$total passed"
[ "$failed" -eq 0 ]
