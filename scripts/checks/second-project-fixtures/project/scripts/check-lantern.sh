#!/bin/sh
# The second project's own check: `lint` fails on a line with TODO-FAIL in src/, `format` on a tab in src/.
echo "$1" >> "${LANTERN_STEPS:-/dev/null}"
case "$1" in
    lint) if grep -n 'TODO-FAIL' src/*.js; then echo "!! lint: a planted failure"; exit 1; fi ;;
    format) if grep -n "$(printf '\t')" src/*.js; then echo "!! format: a tab"; exit 1; fi ;;
    *) echo "usage: scripts/check-lantern.sh lint|format" >&2; exit 2 ;;
esac
echo "lantern $1: clean"
