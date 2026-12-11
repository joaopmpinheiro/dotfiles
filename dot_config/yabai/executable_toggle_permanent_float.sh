#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
FLOATING_APPS_FILE="$HOME/.config/yabai/floating_apps.txt"

escape_regex() {
  local s="$1" out="" i c
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in [\\.\^\$\*\+\?\(\)\[\]\{\}\|]) out+="\\$c" ;; *) out+="$c" ;; esac
  done
  printf '%s' "$out"
}

rule_label() {
  local safe="${1//[^A-Za-z0-9]/_}"
  printf 'perm_float_%s' "${safe:-app}"
}

add_rule() {
  local label escaped
  label="$(rule_label "$1")"
  escaped="$(escape_regex "$1")"
  yabai -m rule --remove "$label" >/dev/null 2>&1
  yabai -m rule --add label="$label" app="^${escaped}$" manage=off >/dev/null 2>&1
}

if [ "${1:-}" = "--load" ]; then
  [ -f "$FLOATING_APPS_FILE" ] || exit 0
  while IFS= read -r app || [ -n "$app" ]; do
    [ -z "$app" ] || [[ "$app" == \#* ]] && continue
    add_rule "$app"
  done < "$FLOATING_APPS_FILE"
  exit 0
fi

app="$(yabai -m query --windows --window 2>/dev/null | jq -r '.app // empty')"
[ -z "$app" ] && exit 0

mkdir -p "$(dirname "$FLOATING_APPS_FILE")"
touch "$FLOATING_APPS_FILE"
label="$(rule_label "$app")"

if grep -Fxq -- "$app" "$FLOATING_APPS_FILE" 2>/dev/null; then
  tmp_file="$(mktemp "${FLOATING_APPS_FILE}.XXXXXX")"
  grep -Fxv -- "$app" "$FLOATING_APPS_FILE" > "$tmp_file" || true
  mv "$tmp_file" "$FLOATING_APPS_FILE"
  yabai -m rule --remove "$label" >/dev/null 2>&1
  want_floating="true"
  msg="$app: permanent float OFF"
else
  grep -Fxv -- "$app" "$FLOATING_APPS_FILE" > "${FLOATING_APPS_FILE}.tmp.$$" 2>/dev/null || true
  printf '%s\n' "$app" >> "${FLOATING_APPS_FILE}.tmp.$$"
  mv "${FLOATING_APPS_FILE}.tmp.$$" "$FLOATING_APPS_FILE"
  add_rule "$app"
  want_floating="false"
  msg="$app: permanent float ON"
fi

while IFS= read -r wid; do
  [ -z "$wid" ] && continue
  yabai -m window "$wid" --toggle float >/dev/null 2>&1
done < <(yabai -m query --windows 2>/dev/null | jq -r --arg app "$app" --argjson wf "$want_floating" '
  .[] | select(
    .app == $app
    and ."is-floating" == $wf
    and (."is-native-fullscreen" | not)
    and (.subrole != "AXDialog" and .subrole != "AXSystemDialog")
    and ((.title // "") | test("(Preferences|Settings)$") | not)
  ) | .id
')

osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "yabai"' -e 'end run' -- "$msg" >/dev/null 2>&1 &
