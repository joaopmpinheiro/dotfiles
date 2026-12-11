#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:$PATH"
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

SPACES_JSON="$(yabai -m query --spaces 2>/dev/null)" || exit 0
[ -z "$SPACES_JSON" ] && exit 0

HIDDEN_SPACES="[]"
if [ -d /tmp/yabai_idle_apps/hidden ]; then
  HIDDEN_SPACES="$(
    for f in /tmp/yabai_idle_apps/hidden/*; do
      [ -f "$f" ] || continue
      sed -n 's/^SPACES="\([^"]*\)"/\1/p' "$f" 2>/dev/null | tr ',' '\n'
    done | awk '/^[0-9]+$/ {print $1}' | jq -Rsc 'split("\n") | map(select(length > 0) | tonumber) | unique' 2>/dev/null
  )"
  [ -z "$HIDDEN_SPACES" ] && HIDDEN_SPACES="[]"
fi

args=()
while IFS= read -r line; do
  [ -z "$line" ] && continue
  sid="${line%% *}"
  color="${line#* }"
  args+=(--set "$sid" label.color="$color")
done < <(printf '%s' "$SPACES_JSON" | jq -r --arg fg "$FG" --arg muted "$MUTED" --arg dim "$DIM" --argjson hidden "$HIDDEN_SPACES" '
  ([.[] | select(."is-native-fullscreen" | not)]) as $reg |
  (first($reg[] | select(.label == "S" or .label == "D" or .label == "W")).display // 0) as $sdw_disp |
  [$reg[] | select((.label // "") == "")]
  | sort_by((if $sdw_disp > 0 and .display == $sdw_disp then 1 else 0 end), .index)
  | .[:5]
  | to_entries[]
  | .value.index as $sidx
  | (if .value."has-focus" then $fg elif (.value.windows | length > 0) or (($hidden | index($sidx)) != null) then $muted else $dim end) as $color
  | "space.\(.key + 1) \($color)"
' 2>/dev/null)

if [ ${#args[@]} -gt 0 ]; then
  sketchybar "${args[@]}"
fi
