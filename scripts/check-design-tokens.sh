#!/usr/bin/env bash
# Design token drift: the colors in the code equal the color tokens of design/tokens.json, light and dark, on Android
# (core-ui's Color.kt and Theme.kt) and on iOS (DesignSystem's Colors.xcassets and TrailColor.swift), and no production
# Kotlin under androidApp/ reads a Material color role that has no token. Reads text and builds nothing. The gate and
# CI's tooling job run it for every diff, light ones too (docs/epics/theme-tokens.md, O3, O8, O14 and D6).
#
#   scripts/check-design-tokens.sh [--repo <dir>]   check this script's checkout, or <dir>
#   scripts/check-design-tokens.sh --self-test      run the cases in scripts/check-design-tokens-fixtures/
#
# Exit 0 equal, 1 drift (one line per finding on stderr: file, role, theme, the value found and the value expected),
# 2 for a usage error or an input that is missing or not in the expected shape, never a pass. The logic, and the shape
# it expects, is in check-design-tokens.py (python3 standard library, present on macOS and ubuntu-latest).
set -uo pipefail

if ! command -v python3 >/dev/null 2>&1; then
    echo "check-design-tokens: python3 not found" >&2
    exit 2
fi
exec python3 -I "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-design-tokens.py" "$@"
