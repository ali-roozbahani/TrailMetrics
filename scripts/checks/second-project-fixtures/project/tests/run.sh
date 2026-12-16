#!/bin/sh
# The second project's tests: the page's one function is there and has its two states.
echo tests >> "${LANTERN_STEPS:-/dev/null}"
grep -q 'function lampState' src/lamp.js || { echo "FAILED: no lampState"; exit 1; }
grep -q "'lamp.on'" src/lamp.js && grep -q "'lamp.off'" src/lamp.js || { echo "FAILED: a state is missing"; exit 1; }
echo "2 tests passed"
