#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

HIDE_DELAY=60
QUIT_DELAY=600
STATE_DIR="/tmp/yabai_idle_apps"
TIMERS_DIR="$STATE_DIR/timers"
HIDDEN_DIR="$STATE_DIR/hidden"
LOCK_DIR="$STATE_DIR/sync.lock"
LOCK_PID="$LOCK_DIR/pid"

mkdir -p "$TIMERS_DIR" "$HIDDEN_DIR"

is_quit_app() {
  case "$1" in
    *Spotify*|*Discord*|*WhatsApp*) return 0 ;;
    *) return 1 ;;
  esac
}

is_skip_app() {
  case "$1" in
    Finder|Raycast|"System Settings"|"System Preferences"|"Archive Utility"|Calculator|Calendar|"Activity Monitor")
      return 0
      ;;
    *) return 1 ;;
  esac
}

descendant_pids() {
  local root="$1"
  ps -eo pid=,ppid= 2>/dev/null | awk -v r="$root" '
    {
      c[$2] = c[$2] " " $1
    }
    END {
      q[1] = r
      head = 1; tail = 1
      while (head <= tail) {
        p = q[head++]
        if (seen[p]++) continue
        print p
        n = split(c[p], arr, " ")
        for (i = 1; i <= n; i++) {
          if (arr[i] != "") q[++tail] = arr[i]
        }
      }
    }
  '
}

kill_timer() {
  local pid="$1" tf="$TIMERS_DIR/$1.pid" tpid
  if [ -f "$tf" ]; then
    tpid="$(cat "$tf" 2>/dev/null)"
    [ -n "$tpid" ] && kill "$tpid" 2>/dev/null || true
    rm -f "$tf"
  fi
}

has_visible_window() {
  local pid="$1" wjson
  wjson="$(yabai -m query --windows 2>/dev/null)" || return 1
  printf '%s' "$wjson" | jq -e --argjson p "$pid" 'any(.[]; .pid == $p and ."is-visible" == true)' >/dev/null 2>&1
}

is_app_busy() {
  local pid="$1" app="$2" assertions p pids
  pids="$(descendant_pids "$pid")"
  assertions="$(pmset -g assertions 2>/dev/null)"
  if [ -n "$assertions" ]; then
    while IFS= read -r p; do
      [ -z "$p" ] && continue
      if printf '%s\n' "$assertions" | grep -Eq "(Created for PID: ${p}\.|pid ${p}\()"; then
        return 0
      fi
    done <<< "$pids"
  fi

  case "$app" in
    *Spotify*)
      local state
      state="$(osascript -e 'tell application "Spotify" to player state as string' 2>/dev/null)"
      [ "$state" = "playing" ] && return 0
      ;;
  esac
  return 1
}

hide_via_jxa() {
  osascript -l JavaScript -e 'ObjC.import("AppKit"); var a = $.NSRunningApplication.runningApplicationWithProcessIdentifier('"$1"'); if (!a.isNil() && !a.active) a.hide();' >/dev/null 2>&1
}

unhide_via_jxa() {
  osascript -l JavaScript -e 'ObjC.import("AppKit"); var a = $.NSRunningApplication.runningApplicationWithProcessIdentifier('"$1"'); if (!a.isNil()) a.unhide();' >/dev/null 2>&1
}

quit_via_jxa() {
  osascript -l JavaScript -e 'ObjC.import("AppKit"); var a = $.NSRunningApplication.runningApplicationWithProcessIdentifier('"$1"'); if (!a.isNil() && !a.active) a.terminate();' >/dev/null 2>&1
}

read_hidden_field() {
  local file="$1" key="$2"
  sed -n "s/^${key}=\"\\(.*\\)\"\$/\\1/p" "$file" 2>/dev/null | head -n 1
}

restore_throttled() {
  local tpids="$1" tp
  for tp in $tpids; do
    [ -n "$tp" ] && kill -0 "$tp" 2>/dev/null && taskpolicy -B -p "$tp" >/dev/null 2>&1 || true
  done
}

restore_pid() {
  local pid="$1" hf="$HIDDEN_DIR/$1" tpids
  kill_timer "$pid"
  if [ -f "$hf" ]; then
    tpids="$(read_hidden_field "$hf" "THROTTLED_PIDS")"
    restore_throttled "$tpids"
    unhide_via_jxa "$pid"
    rm -f "$hf"
    sketchybar --trigger space_windows_change >/dev/null 2>&1 || true
  fi
}

collect_throttled_pids() {
  local pid="$1" app="$2" p cmd out=""
  case "$app" in
    *Ghostty*|*Terminal*|*iTerm*)
      printf ''
      return 0
      ;;
    *Spotify*)
      while IFS= read -r p; do
        [ -z "$p" ] && continue
        cmd="$(ps -p "$p" -o args= 2>/dev/null)"
        case "$cmd" in
          *"Spotify Helper (Renderer)"*) out="${out:+$out }$p" ;;
        esac
      done < <(descendant_pids "$pid")
      printf '%s' "$out"
      return 0
      ;;
    *)
      while IFS= read -r p; do
        [ -z "$p" ] && continue
        out="${out:+$out }$p"
      done < <(descendant_pids "$pid")
      printf '%s' "$out"
      return 0
      ;;
  esac
}

watch_pid() {
  local pid="$1" app="$2" spaces_csv="$3"
  local tf="$TIMERS_DIR/$pid.pid" hf="$HIDDEN_DIR/$pid"
  trap '[ "$(cat "'"$tf"'" 2>/dev/null)" = "'"$$"'" ] && rm -f "'"$tf"'"' EXIT

  if [ ! -f "$hf" ]; then
    while true; do
      sleep "$HIDE_DELAY"
      kill -0 "$pid" 2>/dev/null || exit 0
      has_visible_window "$pid" && exit 0
      case "$app" in
        *Discord*|*WhatsApp*)
          if is_app_busy "$pid" "$app"; then
            continue
          fi
          ;;
      esac
      break
    done

    local fresh_spaces tpids tp
    fresh_spaces="$(yabai -m query --windows 2>/dev/null | jq -r --argjson p "$pid" '[.[] | select(.pid == $p and .subrole == "AXStandardWindow") | .space] | unique | join(",")' 2>/dev/null)"
    [ -n "$fresh_spaces" ] && spaces_csv="$fresh_spaces"

    tpids="$(collect_throttled_pids "$pid" "$app")"
    printf 'SPACES="%s"\nTHROTTLED_PIDS="%s"\nAPP="%s"\n' "$spaces_csv" "$tpids" "$app" > "$hf"
    hide_via_jxa "$pid"
    for tp in $tpids; do
      [ -n "$tp" ] && kill -0 "$tp" 2>/dev/null && taskpolicy -b -p "$tp" >/dev/null 2>&1 || true
    done
    sketchybar --trigger space_windows_change >/dev/null 2>&1 || true
  fi

  is_quit_app "$app" || exit 0

  sleep "$((QUIT_DELAY - HIDE_DELAY))"
  while true; do
    kill -0 "$pid" 2>/dev/null || { rm -f "$hf"; exit 0; }
    has_visible_window "$pid" && exit 0
    if is_app_busy "$pid" "$app"; then
      sleep "$QUIT_DELAY"
      continue
    fi
    local tpids
    tpids="$(read_hidden_field "$hf" "THROTTLED_PIDS")"
    restore_throttled "$tpids"
    rm -f "$hf"
    [ "$(cat "$tf" 2>/dev/null)" = "$$" ] && rm -f "$tf"
    quit_via_jxa "$pid"
    sketchybar --trigger space_windows_change >/dev/null 2>&1 || true
    exit 0
  done
}

sync_all() {
  if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    local old_pid
    old_pid="$(cat "$LOCK_PID" 2>/dev/null)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
      exit 0
    fi
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" 2>/dev/null || exit 0
  fi
  echo "$$" > "$LOCK_PID"
  trap 'rm -rf "$LOCK_DIR"' EXIT

  local spaces_json windows_json
  spaces_json="$(yabai -m query --spaces 2>/dev/null)" || exit 0
  windows_json="$(yabai -m query --windows 2>/dev/null)" || exit 0
  printf '%s' "$spaces_json" | jq -e 'type == "array"' >/dev/null 2>&1 || exit 0
  printf '%s' "$windows_json" | jq -e 'type == "array"' >/dev/null 2>&1 || exit 0

  local vis_spaces
  vis_spaces="$(printf '%s' "$spaces_json" | jq -r '[.[] | select(."is-visible") | .index] | join(",")')"

  local hf pid rec_spaces sp matched
  for hf in "$HIDDEN_DIR"/*; do
    [ -f "$hf" ] || continue
    pid="${hf##*/}"
    if ! kill -0 "$pid" 2>/dev/null; then
      kill_timer "$pid"
      rm -f "$hf"
      continue
    fi
    matched=0
    rec_spaces="$(read_hidden_field "$hf" "SPACES")"
    IFS=',' read -ra sp_arr <<< "$rec_spaces"
    for sp in "${sp_arr[@]}"; do
      [ -n "$sp" ] && case ",$vis_spaces," in *",$sp,"*) matched=1; break ;; esac
    done
    if [ "$matched" -eq 0 ] && printf '%s' "$windows_json" | jq -e --argjson p "$pid" 'any(.[]; .pid == $p and ."is-visible" == true)' >/dev/null 2>&1; then
      matched=1
    fi
    [ "$matched" -eq 1 ] && restore_pid "$pid"
  done

  local status app spaces_csv tf tpid
  while IFS=$'\t' read -r status pid app spaces_csv; do
    [ -z "$pid" ] && continue
    if [ "$status" = "VISIBLE" ]; then
      restore_pid "$pid"
      continue
    fi
    is_skip_app "$app" && continue
    if [ -f "$HIDDEN_DIR/$pid" ] && ! is_quit_app "$app"; then
      continue
    fi
    tf="$TIMERS_DIR/$pid.pid"
    if [ -f "$tf" ]; then
      tpid="$(cat "$tf" 2>/dev/null)"
      if [ -n "$tpid" ] && kill -0 "$tpid" 2>/dev/null; then
        continue
      fi
      rm -f "$tf"
    fi
    "$0" --watch "$pid" "$app" "$spaces_csv" </dev/null >/dev/null 2>&1 &
    echo "$!" > "$tf"
  done < <(
    printf '%s' "$windows_json" | jq -r '
      group_by(.pid)[] |
      (.[0].pid) as $pid |
      (.[0].app) as $app |
      ([.[] | select(.subrole == "AXStandardWindow" and (."is-sticky" | not))]) as $std |
      if ($std | length) == 0 then empty
      elif any(.[]; ."is-visible" == true) then
        "VISIBLE\t\($pid)\t\($app)\t"
      else
        "IDLE\t\($pid)\t\($app)\t\([$std[].space] | unique | join(","))"
      end
    ' 2>/dev/null
  )
}

case "${1:-}" in
  --sync)
    sync_all
    ;;
  --activated)
    [ -n "${2:-}" ] && restore_pid "$2"
    ;;
  --watch)
    [ -n "${2:-}" ] && watch_pid "$2" "${3:-}" "${4:-}"
    ;;
  --check-busy)
    if is_app_busy "${2:-}" "${3:-}"; then
      echo "busy"
      exit 0
    else
      echo "idle"
      exit 1
    fi
    ;;
  *)
    exit 1
    ;;
esac
