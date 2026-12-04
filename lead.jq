def name: split($sep) | if length > 1 and (.[0] | length) > 0 then .[0] else join($sep) end;
[.result.workspaces[] | select(.worktree == null)] as $w
| ($w | map(.workspace_id) | index($id)) as $i
| if $i == null then empty
  elif ($w[$i].label | test("^[├└] ")) or (($w[$i + 1].label // "") | test("^[├└] "))
  then [$w[:$i + 1] | reverse[] | .label | select(test("^[├└] ") | not)][0] // empty | name
  elif $leads | index($id) then $w[$i].label | name
  else empty end
