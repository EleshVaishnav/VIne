#!/bin/sh
# VIne launcher wrapper around tools/macos/victory.sh so VIne commands and
# existing VICTORY_* / victory.sh scripts stay 100% compatible.
exec sh "$(dirname "$0")/victory.sh" "$@"
