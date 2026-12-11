#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:$PATH"

if [ "$SENDER" = "front_app_switched" ]; then
  APP="$INFO"
else
  APP="$(yabai -m query --windows --window 2>/dev/null | jq -r '.app // empty' 2>/dev/null)"
fi

sketchybar --set "$NAME" label="${APP:-Desktop}"
