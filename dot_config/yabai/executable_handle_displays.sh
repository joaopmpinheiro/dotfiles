#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

LOCK_DIR="/tmp/yabai_handle_displays.lock"
PID_FILE="$LOCK_DIR/pid"
RERUN_FILE="/tmp/yabai_handle_displays.rerun"
MODE="${1:---settled}"

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  old_pid="$(cat "$PID_FILE" 2>/dev/null)"
  if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
    cur_rerun="$(cat "$RERUN_FILE" 2>/dev/null)"
    if [ "$cur_rerun" != "--immediate" ] && [ "$cur_rerun" != "--settled" ]; then
      printf '%s' "$MODE" > "$RERUN_FILE"
    fi
    exit 0
  fi
  rm -rf "$LOCK_DIR"
  mkdir "$LOCK_DIR" 2>/dev/null || exit 0
fi
echo "$$" > "$PID_FILE"
trap 'rm -rf "$LOCK_DIR"' EXIT

reconcile() {
  case "$1" in
    --immediate) ;;
    --space-event) sleep 0.2 ;;
    *) sleep 0.4 ;;
  esac

  local BUILTIN_UUID="37D8832A-2D66-02CA-B9F7-8F30A301B230"
  local spaces_json displays_json display_count sole_uuid builtin_disp labels_changed=0
  spaces_json="$(yabai -m query --spaces 2>/dev/null)" || return 0
  displays_json="$(yabai -m query --displays 2>/dev/null)" || return 0
  [ -z "$spaces_json" ] || [ -z "$displays_json" ] && return 0

  IFS=$'\t' read -r display_count sole_uuid builtin_disp < <(
    printf '%s' "$displays_json" | jq -r --arg u "$BUILTIN_UUID" '
      [length, (.[0].uuid // ""), (first(.[] | select(.uuid == $u)).index // 0)] | @tsv
    '
  )

  case "$display_count" in ''|*[!0-9]*) return 0 ;; esac
  case "$builtin_disp" in ''|*[!0-9]*) return 0 ;; esac
  [ "$display_count" -gt 0 ] || return 0
  printf '%s' "$spaces_json" | jq -e 'type == "array"' >/dev/null 2>&1 || return 0

  local follow_lbl=""
  # 1. Enforce canonical S -> D -> W order (1..5 unlabeled on external/main, S/D/W on built-in/tail)
  while IFS=$'\t' read -r op a b; do
    case "$op" in
      MOVE)   yabai -m window "$a" --space "$b" >/dev/null 2>&1 ;;
      CLEAR)  yabai -m space "$a" --label "" >/dev/null 2>&1; labels_changed=1 ;;
      LABEL)  yabai -m space "$a" --label "$b" >/dev/null 2>&1; labels_changed=1 ;;
      FOLLOW) follow_lbl="$a" ;;
    esac
  done < <(
    printf '%s' "$spaces_json" | jq -r --argjson disp_count "$display_count" --argjson builtin_disp "$builtin_disp" '
      ([.[] | select(."is-native-fullscreen" | not)] | sort_by(.index)) as $reg |
      (if ($disp_count > 1 and $builtin_disp > 0) then
        [$reg[] | select(.display == $builtin_disp)]
      else
        ($reg | sort_by((if .display == 1 then 0 else 1 end), .index) | .[:5] | map(.index)) as $main5 |
        [$reg[] | select(.index as $i | ($main5 | index($i)) == null)]
          | sort_by((if .display > 1 then 0 else 1 end), .index)
      end) as $tail |
      (["S", "D", "W"]) as $lbls |
      ([range(0; [$lbls | length, $tail | length] | min) | {lbl: $lbls[.], dst: $tail[.].index}]) as $targets |
      (
        (all($targets[]; . as $t | ($reg[] | select(.index == $t.dst)).label == $t.lbl)) and
        (all($reg[]; . as $s | (any($targets[]; .dst == $s.index)) or $s.label == ""))
      ) as $ok |
      if $ok then empty else
        ([$reg[] | select(."has-focus" and (.label == "S" or .label == "D" or .label == "W"))][0]) as $foc |
        (
          [$targets[] as $t | $reg[] | select(.label == $t.lbl and .index != $t.dst) | .windows[] | "MOVE\t\(.)\t\($t.dst)"] +
          [$reg[] | select(.label != "") | "CLEAR\t\(.index)"] +
          [$targets[] | "LABEL\t\(.dst)\t\(.lbl)"] +
          (if ($foc != null and any($targets[]; .lbl == $foc.label and .dst != $foc.index)) then ["FOLLOW\t\($foc.label)\t"] else [] end)
        )[]
      end
    '
  )

  # 2. External bar padding (built-in notch display already gets safeAreaInsets from yabai)
  if [ "$display_count" -eq 1 ] && [ "$sole_uuid" = "$BUILTIN_UUID" ]; then
    yabai -m config external_bar off:0:0 >/dev/null 2>&1
  elif [ "$display_count" -eq 2 ] && [ "$builtin_disp" -gt 1 ]; then
    yabai -m config external_bar main:37:0 >/dev/null 2>&1
  else
    yabai -m config external_bar all:37:0 >/dev/null 2>&1
  fi

  # 3. Refresh dedicated workspace rules only when needed, applying only those 3 rules
  [ "$labels_changed" -eq 1 ] && spaces_json="$(yabai -m query --spaces 2>/dev/null)"
  local rules_json rules_stale=0
  rules_json="$(yabai -m rule --list 2>/dev/null)"
  if ! jq -ne --argjson s "$spaces_json" --argjson r "${rules_json:-[]}" '
    def sp($l): (first($s[] | select(.label == $l)).index // -1);
    def rl($l): (first($r[] | select(.label == $l)).space // -2);
    (sp("S") == -1 or rl("spotify") == sp("S")) and
    (sp("D") == -1 or rl("discord") == sp("D")) and
    (sp("W") == -1 or rl("whatsapp") == sp("W"))
  ' >/dev/null 2>&1; then
    rules_stale=1
  fi

  if [ "$1" != "--space-event" ] || [ "$labels_changed" -eq 1 ] || [ "$rules_stale" -eq 1 ]; then
    yabai -m rule --remove "spotify" >/dev/null 2>&1
    yabai -m rule --remove "discord" >/dev/null 2>&1
    yabai -m rule --remove "whatsapp" >/dev/null 2>&1
    yabai -m rule --add label="spotify" app=".*Spotify.*" space=S >/dev/null 2>&1
    yabai -m rule --add label="discord" app=".*Discord.*" space=D >/dev/null 2>&1
    yabai -m rule --add label="whatsapp" app=".*WhatsApp.*" space=W >/dev/null 2>&1
    if [ "$1" != "--space-event" ] || [ "$labels_changed" -eq 1 ]; then
      yabai -m rule --apply "spotify" >/dev/null 2>&1
      yabai -m rule --apply "discord" >/dev/null 2>&1
      yabai -m rule --apply "whatsapp" >/dev/null 2>&1
    fi
  fi

  [ -n "$follow_lbl" ] && "$HOME/.config/yabai/focus_space.sh" "$follow_lbl" >/dev/null 2>&1
  sketchybar --trigger space_change >/dev/null 2>&1
  [ "$labels_changed" -eq 1 ] && sketchybar --trigger space_windows_change >/dev/null 2>&1
}

reconcile "$MODE"

while [ -f "$RERUN_FILE" ]; do
  rerun_mode="$(cat "$RERUN_FILE" 2>/dev/null)"
  rm -f "$RERUN_FILE"
  reconcile "${rerun_mode:---space-event}"
done
