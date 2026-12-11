#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

MOVE_WINDOW=0
if [ "${1:-}" = "--move" ]; then
  MOVE_WINDOW=1
  shift
fi

TARGET="${1:-}"
[ -z "$TARGET" ] && exit 1

resolve_space() {
  SPACES_JSON="$(yabai -m query --spaces 2>/dev/null)" || return 1
  [ -z "$SPACES_JSON" ] && return 1
  IFS=$'\t' read -r RESOLVED_INDEX DESKTOP_RANK TARGET_DISP CUR_FOCUSED_DISP IS_VISIBLE HAS_FOCUS CUR_VISIBLE_IDX < <(
    printf '%s' "$SPACES_JSON" | jq -r --arg t "$TARGET" --arg r_idx "$RECENT_IDX" '
      (sort_by(.index)) as $all |
      ([$all[] | select(."is-native-fullscreen" | not)]) as $reg |
      (first($reg[] | select(.label == "S" or .label == "D" or .label == "W")).display // 0) as $sdw_disp |
      ([$reg[] | select((.label // "") == "")] | sort_by((if $sdw_disp > 0 and .display == $sdw_disp then 1 else 0 end), .index)) as $unlabeled |
      (if $t == "recent" then
         ($r_idx | tonumber)
       elif ($t | test("^[1-5]$")) then
         ($unlabeled[($t | tonumber) - 1].index // null)
       else
         (first($all[] | select(.label == $t or (.index | tostring) == $t)).index // null)
       end) as $idx |
      if $idx == null then empty else
        ($all[] | select(.index == $idx)) as $sp |
        (($reg | map(.index) | index($idx)) // -1) as $r |
        ((first($all[] | select(."has-focus")).display) // $sp.display) as $fdisp |
        ((first($all[] | select(.display == $sp.display and ."is-visible")).index) // $idx) as $vidx |
        "\($idx)\t\($r + 1)\t\($sp.display)\t\($fdisp)\t\($sp."is-visible")\t\($sp."has-focus")\t\($vidx)"
      end
    '
  ) || true
}

RECENT_IDX=""
if [ "$TARGET" = "recent" ]; then
  RECENT_IDX="$(yabai -m query --spaces --space recent 2>/dev/null | jq -r '.index // empty')"
  [ -z "$RECENT_IDX" ] && exit 0
fi

resolve_space || exit 1
if [ -z "${RESOLVED_INDEX:-}" ] && [ "$TARGET" != "recent" ]; then
  # Self-heal if Mission Control spaces were added while SIP blocked space_created
  "$HOME/.config/yabai/handle_displays.sh" --immediate >/dev/null 2>&1
  resolve_space || exit 1
fi

[ -z "${RESOLVED_INDEX:-}" ] && exit 1

MOVED_WID=""
if [ "$MOVE_WINDOW" -eq 1 ]; then
  MOVED_WID="$(yabai -m query --windows --window 2>/dev/null | jq -r '.id // empty')"
  [ -n "$MOVED_WID" ] && yabai -m window "$MOVED_WID" --space "$RESOLVED_INDEX" 2>/dev/null
fi

if [ "$HAS_FOCUS" = "true" ]; then
  if [ "$MOVE_WINDOW" -eq 0 ]; then
    case "$TARGET" in
      S) pgrep -f "/Applications/Spotify.app/Contents/MacOS/" >/dev/null 2>&1 || open -a Spotify >/dev/null 2>&1 & ;;
      D) pgrep -f "/Applications/Discord.app/Contents/MacOS/" >/dev/null 2>&1 || open -a Discord >/dev/null 2>&1 & ;;
      W) pgrep -f "/Applications/WhatsApp.app/Contents/MacOS/" >/dev/null 2>&1 || open -a WhatsApp >/dev/null 2>&1 & ;;
    esac
  fi
  exit 0
elif [ "$IS_VISIBLE" = "true" ]; then
  yabai -m display --focus "$TARGET_DISP" 2>/dev/null
elif [ "$DESKTOP_RANK" -ge 1 ] && [ "$DESKTOP_RANK" -le 10 ]; then
  KEYCODES=("" "0x12" "0x13" "0x14" "0x15" "0x17" "0x16" "0x1A" "0x1C" "0x19" "0x1D")
  # Focus target display before switching so macOS keeps focus on it after transition
  [ "$CUR_FOCUSED_DISP" != "$TARGET_DISP" ] && yabai -m display --focus "$TARGET_DISP" 2>/dev/null
  skhd -k "ctrl + alt + cmd - ${KEYCODES[$DESKTOP_RANK]}"
else
  # shortcut: native-fullscreen recent spaces and >10 desktops step via Ctrl+Left/Right, add symbolic hotkeys 128+ if >10 regular desktops are used
  [ "$CUR_FOCUSED_DISP" != "$TARGET_DISP" ] && yabai -m display --focus "$TARGET_DISP" 2>/dev/null
  DELTA=$((RESOLVED_INDEX - CUR_VISIBLE_IDX))
  DIR="right"
  if [ "$DELTA" -lt 0 ]; then
    DIR="left"
    DELTA=$((-DELTA))
  fi
  for ((i = 0; i < DELTA; i++)); do
    skhd -k "ctrl - $DIR"
  done
fi

if [ "$MOVE_WINDOW" -eq 0 ]; then
  case "$TARGET" in
    S) pgrep -f "/Applications/Spotify.app/Contents/MacOS/" >/dev/null 2>&1 || open -a Spotify >/dev/null 2>&1 & ;;
    D) pgrep -f "/Applications/Discord.app/Contents/MacOS/" >/dev/null 2>&1 || open -a Discord >/dev/null 2>&1 & ;;
    W) pgrep -f "/Applications/WhatsApp.app/Contents/MacOS/" >/dev/null 2>&1 || open -a WhatsApp >/dev/null 2>&1 & ;;
  esac
fi

"$HOME/.config/yabai/idle_apps.sh" --sync >/dev/null 2>&1 &

if [ -n "$MOVED_WID" ]; then
  (
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      [ "$(yabai -m query --spaces --space "$RESOLVED_INDEX" 2>/dev/null | jq -r '."is-visible"')" = "true" ] && break
      sleep 0.05
    done
    yabai -m window --focus "$MOVED_WID" 2>/dev/null
  ) &
fi
