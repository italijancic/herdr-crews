def strip: sub("^[├└] "; "");
def key($sep): split($sep) | if length > 1 and (.[0] | length) > 0 then .[0] else null end;
def rest($sep): split($sep)[1:] | join($sep);
def show($repo; $sep): if $repo == null or (split($sep) | index($repo)) then . else $repo + $sep + . end;

[.result.workspaces[] | {id: .workspace_id, label, base: (.label | strip), repo: ($repos[.workspace_id] // null), free: (.worktree == null)}] as $all
| ($all | map(.id)) as $ids
| ($all | map({key: .id, value: .}) | from_entries) as $by
| def at: . as $id | $ids | index($id);
  [$all[] | select(.free) | {id, lead: ($members[.id] // null)} | select(.lead != null)] as $stored
| ($stored | map(.id)) as $stored_ids
| [$stored[] | select(.lead as $l | ($by[$l].free // false) and ($stored_ids | index($l) | not))] as $kept
| [$stored - $kept | group_by(.lead)[] | sort_by(.id | at) | .[0].id as $new | .[1:][] | {id, lead: $new}] as $adopted
| ($kept + $adopted) as $linked
| ($linked | map(.id) + map(.lead)) as $taken
| ([$linked | map(.lead) | unique[] | {id: ., key: ($by[.].base | key($sep) // .)}]
   + [$all[] | select(.free) | select(.id as $id | $taken | index($id) | not)
      | select((.base | key($sep) | not) or (.id as $id | $leads | index($id))) | {id, key: (.base | key($sep) // .)}]) as $lead_keys
| ($lead_keys | map(.id)) as $lead_ids
| [$all[] | select(.free) | select(.id as $id | ($taken + $lead_ids) | index($id) | not) | . + {k: (.base | key($sep))} | select(.k != null)] as $loose
| [$loose[] | .k as $k | first($lead_keys[] | select(.key == $k) | .id) as $lead | {id, lead: $lead, fresh: true}] as $joined
| ($joined | map(.id)) as $joined_ids
| [$loose | map(select(.id as $id | $joined_ids | index($id) | not)) | group_by(.k)[] | select(length > 1)
   | sort_by(.id | at) | .[0].id as $lead | .[1:][] | {id, lead: $lead, fresh: true}] as $founded
| ($lead_keys | map(.key)) as $crew_keys
| [$all[] | select(.free | not) | select(.base | key($sep) as $k | $k != null and ($crew_keys | index($k))) | {type: "adopt", id, label: .base}] as $adopts
| ($linked + $joined + $founded) as $links
| ($links | map(.id) + map(.lead) | unique) as $crew_ids
| [$links | map(.lead) | unique | sort_by(at)[] as $l
   | {lead: $by[$l],
      members: [$ids[] as $id | $links[] | select(.id == $id and .lead == $l)
        | $by[$id] as $w | $w + {name: (if .fresh then $w.base | rest($sep) else $w.base end | show($w.repo; $sep))}]}] as $crews
| [$crews[]
   | ([.lead.id] + (.members | map(.id))) as $block
   | ($block[0] | at) as $at
   | select($ids[$at:$at + ($block | length)] != $block)
   | {type: "move", ids: $block,
      before: ([$ids[$at + 1:][] | select(. as $id | $block | index($id) | not)] | first // null)}]
  as $moves
| [$crews[]
   | (.members | length) as $n
   | ({id: .lead.id, label: .lead.label, target: .lead.base}),
     (.members | to_entries[] | {id: .value.id, label: .value.label,
       target: ((if .key == $n - 1 then "└ " else "├ " end) + .value.name)})]
  + [$all[] | select(.label != .base) | select(.id as $id | $crew_ids | index($id) | not) | {id, label, target: .base}]
  | map(select(.label != .target) | {type: "rename", id, label: .target})
  as $renames
| {steps: ($adopts + $moves[:1] + $renames), members: ($links | map({key: .id, value: .lead}) | from_entries)}
