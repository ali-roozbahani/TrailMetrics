#!/usr/bin/env bash
# Swift-visible API check: the API that the iOS app sees of the production TrailMetricsShared framework
# must equal the committed dump in config/swift-api/ (owner decision of 2026-12-09, queue 6, item 6). The
# dump is the framework's Objective-C header (Kotlin/Native's export, every class, method and SKIE suspend
# wrapper Swift can call) and SKIE's Swift interface (the Swift-only additions: typed flows, sealed-class
# enums), so a change of what Swift sees shows in a diff of the PR instead of only in review. The gate (step
# "swift api dump", right after "production framework check") and CI's ios-build job run it on the
# framework scripts/build-kmp-framework.sh builds.
#
#   scripts/check-swift-api.sh [<xcframework>]            compare; default: the debug path SharedKit links
#   scripts/check-swift-api.sh --update [<xcframework>]   write the dump from the framework (a PR that changes
#                                                         the API commits it and lists the change under
#                                                         "Swift-visible API")
#   scripts/check-swift-api.sh --self-test                fake frameworks in a scratch directory
#
# Both files are read from the simulator slice. The Swift interface's `// swift-` comment lines (the
# compiler version and flags, which change with Xcode, not with the API) are dropped from both sides; nothing
# else is normalized. Measured on 2026-12-09 (Xcode 27.2): three clean builds gave byte-identical files.
# Exit 0 equal (or written), 1 different (the first 60 lines of the diff on stdout), 2 a usage error or a
# missing framework or dump, which callers treat as a failure, never as a pass.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_XCFRAMEWORK="shared/build/XCFrameworks/debug/TrailMetricsShared.xcframework"
DUMP_DIR="${SWIFT_API_DUMP_DIR:-$ROOT/config/swift-api}"
USAGE="usage: scripts/check-swift-api.sh [--update] [<xcframework>] | --self-test"

# slice <xcframework>: the simulator slice's framework directory.
slice() {
    local fw
    for fw in "$1"/*simulator*/TrailMetricsShared.framework; do
        [ -d "$fw" ] && { echo "$fw"; return 0; }
    done
    return 1
}

# extract <framework dir> <out dir>: the two files, the Swift interface without its `// swift-` lines.
extract() {
    local fw="$1" out="$2" iface
    [ -f "$fw/Headers/TrailMetricsShared.h" ] || { echo "no Headers/TrailMetricsShared.h in $fw" >&2; return 2; }
    iface=""
    for f in "$fw"/Modules/TrailMetricsShared.swiftmodule/*.swiftinterface; do
        case "$f" in *.private.swiftinterface) continue ;; esac
        [ -f "$f" ] && { iface="$f"; break; }
    done
    [ -n "$iface" ] || { echo "no .swiftinterface in $fw/Modules/TrailMetricsShared.swiftmodule" >&2; return 2; }
    cp "$fw/Headers/TrailMetricsShared.h" "$out/TrailMetricsShared.h"
    grep -v '^// swift-' "$iface" > "$out/TrailMetricsShared.swiftinterface"
}

run() {
    local mode="$1" xcf="$2" fw tmp rc=0 f
    [ -d "$xcf" ] || { echo "no framework at $xcf: build it first (scripts/build-kmp-framework.sh)" >&2; return 2; }
    fw="$(slice "$xcf")" || { echo "no simulator slice in $xcf" >&2; return 2; }
    tmp="$(mktemp -d)" || return 2
    extract "$fw" "$tmp" || { rm -rf "$tmp"; return 2; }
    if [ "$mode" = update ]; then
        mkdir -p "$DUMP_DIR" && cp "$tmp/TrailMetricsShared.h" "$tmp/TrailMetricsShared.swiftinterface" "$DUMP_DIR/"
        rc=$?
        [ "$rc" = 0 ] && echo "wrote the Swift-visible API dump to ${DUMP_DIR#"$ROOT"/}"
        rm -rf "$tmp"
        return "$rc"
    fi
    for f in TrailMetricsShared.h TrailMetricsShared.swiftinterface; do
        if [ ! -f "$DUMP_DIR/$f" ]; then
            echo "no committed dump $DUMP_DIR/$f: run scripts/check-swift-api.sh --update" >&2
            rm -rf "$tmp"
            return 2
        fi
        if ! diff -q "$DUMP_DIR/$f" "$tmp/$f" >/dev/null; then
            echo "The Swift-visible API differs from config/swift-api/$f:"
            diff -u "$DUMP_DIR/$f" "$tmp/$f" | sed -n '3,62p'
            rc=1
        fi
    done
    rm -rf "$tmp"
    if [ "$rc" = 1 ]; then
        echo "If the change is intended: run scripts/check-swift-api.sh --update, commit config/swift-api/ and list the"
        echo "change under \"Swift-visible API\" in the PR description (tm-kmp-shared, \"@Throws policy\")."
        return 1
    fi
    echo "Swift-visible API equals the committed dump (config/swift-api/)."
}

self_test() {
    local t fails=0 rc out
    t="$(mktemp -d)" || { echo "self-test: no temp dir"; return 1; }
    # mkfw <xcf> <header text> <interface text> [<compiler line>]
    mkfw() {
        local fw="$1/ios-arm64-simulator/TrailMetricsShared.framework"
        mkdir -p "$fw/Headers" "$fw/Modules/TrailMetricsShared.swiftmodule"
        printf '%s\n' "$2" > "$fw/Headers/TrailMetricsShared.h"
        { printf '// swift-interface-format-version: 1.0\n// swift-compiler-version: %s\n' "${4:-Swift 6.4.2}"
          printf '%s\n' "$3"; } > "$fw/Modules/TrailMetricsShared.swiftmodule/arm64-apple-ios-simulator.swiftinterface"
        printf 'private\n' > "$fw/Modules/TrailMetricsShared.swiftmodule/arm64-apple-ios-simulator.private.swiftinterface"
    }
    expect() { # expect <name> <want rc> <args...>
        local name="$1" want="$2"; shift 2
        out="$(SWIFT_API_DUMP_DIR="$t/dump" bash "${BASH_SOURCE[0]}" "$@" 2>&1)"; rc=$?
        if [ "$rc" = "$want" ]; then echo "ok   $name (exit $rc)"
        else echo "FAIL $name: expected exit $want, got $rc: $(printf '%s' "$out" | head -c 300)"; fails=$((fails + 1)); fi
    }
    mkfw "$t/a.xcframework" '@interface TMSA' 'public class A'
    expect "no committed dump fails, never passes" 2 "$t/a.xcframework"
    expect "--update writes the dump" 0 --update "$t/a.xcframework"
    expect "the same framework equals the dump" 0 "$t/a.xcframework"
    mkfw "$t/b.xcframework" '@interface TMSA' 'public class A' 'Swift 7.0'
    expect "only the compiler line differs (another Xcode): equal" 0 "$t/b.xcframework"
    mkfw "$t/c.xcframework" $'@interface TMSA\n@interface TMSB' 'public class A'
    expect "a new class in the header fails" 1 "$t/c.xcframework"
    case "$out" in *"+@interface TMSB"*"--update"*) echo "ok   the failure shows the added line and how to update" ;;
        *) echo "FAIL the failure output: $out"; fails=$((fails + 1)) ;; esac
    mkfw "$t/d.xcframework" '@interface TMSA' $'public class A\npublic enum E'
    expect "a change of the Swift interface fails" 1 "$t/d.xcframework"
    expect "a missing framework fails, never passes" 2 "$t/none.xcframework"
    mkdir -p "$t/e.xcframework/ios-arm64-simulator/TrailMetricsShared.framework/Headers"
    expect "a slice without its files fails, never passes" 2 "$t/e.xcframework"
    expect "an unknown option is a usage error" 2 --fast
    rm -rf "$t"
    echo "check-swift-api self-test: $fails failed"
    [ "$fails" -eq 0 ]
}

cd "$ROOT" || exit 2
case "${1:-}" in
    --self-test) [ "$#" -eq 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test; exit $? ;;
    --update) [ "$#" -le 2 ] || { echo "$USAGE" >&2; exit 2; }; run update "${2:-$DEFAULT_XCFRAMEWORK}"; exit $? ;;
    -*) echo "$USAGE" >&2; exit 2 ;;
    *) [ "$#" -le 1 ] || { echo "$USAGE" >&2; exit 2; }; run check "${1:-$DEFAULT_XCFRAMEWORK}"; exit $? ;;
esac
