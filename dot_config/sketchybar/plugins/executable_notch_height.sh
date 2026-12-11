#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

detect_notch_height() {
  local h
  h="$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var screens = ObjC.unwrap($.NSScreen.screens); var maxTop = 0; for (var i = 0; i < screens.length; i++) { var t = screens[i].safeAreaInsets.top; if (t > maxTop) maxTop = t; } maxTop > 0 ? Math.floor(maxTop) + 1 : 37' 2>/dev/null)"
  case "$h" in
    ''|*[!0-9]*) h=37 ;;
  esac
  if [ "$h" -lt 20 ] || [ "$h" -gt 64 ]; then
    h=37
  fi
  printf '%s\n' "$h"
}

if [ "${1:-}" = "--print" ]; then
  detect_notch_height
  exit 0
fi

[ "${SENDER:-}" = "display_change" ] && sleep 0.2
NOTCH_HEIGHT="$(detect_notch_height)"
sketchybar --bar notch_display_height="$NOTCH_HEIGHT"
