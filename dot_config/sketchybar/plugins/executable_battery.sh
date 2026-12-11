#!/usr/bin/env bash

export PATH="/opt/homebrew/bin:$PATH"

BATT_INFO="$(pmset -g batt)"
PERCENTAGE="$(printf '%s' "$BATT_INFO" | grep -Eo "\d+%" | cut -d% -f1)"
CHARGING="$(printf '%s' "$BATT_INFO" | grep 'AC Power')"

if [ -z "$PERCENTAGE" ]; then
  if [ -n "$CHARGING" ]; then
    sketchybar --set "$NAME" icon="" label=""
  fi
  exit 0
fi

case "${PERCENTAGE}" in
  9[0-9]|100) ICON="" ;;
  [6-8][0-9]) ICON="" ;;
  [3-5][0-9]) ICON="" ;;
  [1-2][0-9]) ICON="" ;;
  *) ICON="" ;;
esac

if [ -n "$CHARGING" ]; then
  ICON=""
fi

sketchybar --set "$NAME" icon="$ICON" label="${PERCENTAGE}%"
