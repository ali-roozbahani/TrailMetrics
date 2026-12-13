#!/usr/bin/env bash
# Which performance measurement a diff calls for (owner decision of 2026-12-12, W6 of
# docs/epics/workflow-speed-and-rules.md): a measurement is made when the diff touches what it measures, and before a
# release. What to do with the answer: docs/performance/README.md, "When to measure". The gate prints it and never
# measures or fails on it.
#
#   scripts/perf/measure-scope.sh --base <ref>       the files of `git diff --no-renames <ref> HEAD`
#   scripts/perf/measure-scope.sh --files <path>...  the given paths instead
#   scripts/perf/measure-scope.sh --self-test
#
# Output: two lines, then one line per file that calls for a measurement, with the reason:
#   cold-start: <android|ios|both|none>
#   first-map-frame: <android|ios|both|none>
#     <file>  (<measurement> <platform>: <reason>)
# Exit 0; 2 for a usage error or a diff that cannot be read.
#
# The map is the list of cases in scope_of_path. What it leaves out on purpose: tests, Markdown, and the files that only
# draw the Route screen (RouteScreen.kt, RouteView.swift), which change with every label; what the screen loads at the
# start is in its view model. Bash 3.2 compatible.
set -u

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
USAGE="usage: scripts/perf/measure-scope.sh --base <ref> | --files <path>... | --self-test"
usage() { echo "$USAGE" >&2; exit 2; }

# scope_of_path <path>: one line per measurement, `<cold-start|first-map-frame> <android|ios|both> <reason>`.
scope_of_path() {
    local name="${1##*/}"
    case "$1" in
        *.md | */src/test/* | */src/androidTest/* | */src/*Test/* | */Tests/* | iosApp/TrailMetricsUITests/*) return ;;
    esac
    case "$1" in
        androidApp/app/src/main/AndroidManifest.xml) echo "cold-start android the app's manifest" ;;
        androidApp/app/src/main/keepRules/* | androidApp/app/build.gradle.kts) echo "cold-start android R8 and the build types" ;;
        androidApp/app/src/main/res/values*/themes.xml) echo "cold-start android the launch window" ;;
        androidApp/app/src/main/kotlin/*/di/* | androidApp/app/src/main/kotlin/*/navigation/*) echo "cold-start android the app's wiring and navigation root" ;;
        androidApp/app/src/main/kotlin/*)
            case "$name" in
                TrailMetricsApplication.kt | MainActivity.kt | WarmUp.kt) echo "cold-start android the app's start" ;;
                AppTheme.kt | AppThemeViewModel.kt) echo "cold-start android the theme's root" ;;
            esac ;;
        androidApp/feature-route/src/main/kotlin/*)
            case "$1" in */RouteViewModel.kt | */di/*) echo "cold-start android what the Route screen loads first" ;; esac ;;
        androidApp/core-ui/src/main/kotlin/*/core/map/*) echo "first-map-frame android the map's files" ;;
        iosApp/TrailMetrics/TrailMetricsApp.swift | iosApp/TrailMetrics/ContentView.swift | iosApp/TrailMetrics/StartupSignposts.swift | \
            iosApp/TrailMetrics/CrashReporting/* | iosApp/TrailMetrics/Info.plist) echo "cold-start ios the app's start" ;;
        iosApp/TrailMetrics/WindowTheme.swift | iosApp/Packages/Route/Sources/Route/AppThemeModel.swift) echo "cold-start ios the theme's root" ;;
        iosApp/TrailMetrics.xcodeproj/project.pbxproj | iosApp/TrailMetrics.xcodeproj/*/Package.resolved) echo "cold-start ios the Xcode build settings and packages" ;;
        iosApp/Packages/Route/Sources/Route/RouteViewModel.swift) echo "cold-start ios what the Route screen loads first" ;;
        iosApp/Packages/Route/Sources/Route/RouteMap*.swift) echo "first-map-frame ios the map's files" ;;
        shared/src/androidMain/* | data/src/androidMain/kotlin/*/di/*) echo "cold-start android the Koin start" ;;
        shared/src/iosMain/* | data/src/iosMain/kotlin/*/di/*) echo "cold-start ios the Koin start" ;;
        shared/src/commonMain/* | data/src/commonMain/kotlin/*/di/*) echo "cold-start both the Koin start" ;;
        data/src/commonMain/kotlin/*/settings/ThemeModeRepositoryImpl.kt) echo "cold-start both the theme read at the start" ;;
        gradle/libs.versions.toml) echo "cold-start both a library version" ;;
    esac
}

# report: reads NUL-separated paths from stdin and prints the answer.
report() {
    local path line kind platform reason cold_android=0 cold_ios=0 map_android=0 map_ios=0 lines=""
    while IFS= read -r -d '' path; do
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            kind="${line%% *}"; line="${line#* }"; platform="${line%% *}"; reason="${line#* }"
            case "$kind $platform" in
                "cold-start android") cold_android=1 ;;
                "cold-start ios") cold_ios=1 ;;
                "cold-start both") cold_android=1; cold_ios=1 ;;
                "first-map-frame android") map_android=1 ;;
                "first-map-frame ios") map_ios=1 ;;
            esac
            lines="$lines  $path  ($kind $platform: $reason)
"
        done <<< "$(scope_of_path "$path")"
    done
    word() { case "$1$2" in 11) echo both ;; 10) echo android ;; 01) echo ios ;; *) echo none ;; esac; }
    echo "cold-start: $(word $cold_android $cold_ios)"
    echo "first-map-frame: $(word $map_android $map_ios)"
    printf '%s' "$lines"
}

self_test() {
    local fails=0 tmp out rc K=kotlin/dev/roozbahani/trailmetrics
    # want <name> <cold start> <first map frame> <path>...
    want() {
        local name="$1" cold="$2" map="$3"; shift 3
        out="$(bash "$SELF" --files "$@")"; rc=$?
        if [ "$rc" = 0 ] && [ "$(printf '%s\n' "$out" | head -n 2)" = "cold-start: $cold
first-map-frame: $map" ]; then echo "ok   $name"; else echo "FAIL $name: exit $rc" >&2; printf '%s\n' "$out" | sed 's/^/       /' >&2; fails=$((fails + 1)); fi
    }
    want "Android's Application class" android none androidApp/app/src/main/$K/TrailMetricsApplication.kt
    want "Android's MainActivity" android none androidApp/app/src/main/$K/MainActivity.kt
    want "Android's navigation root" android none androidApp/app/src/main/$K/navigation/TrailMetricsBottomBar.kt
    want "Android's manifest" android none androidApp/app/src/main/AndroidManifest.xml
    want "R8's keep rules" android none androidApp/app/src/main/keepRules/rules.keep
    want "Android's build types" android none androidApp/app/build.gradle.kts
    want "Android's launch window" android none androidApp/app/src/main/res/values-night/themes.xml
    want "Android's theme root" android none androidApp/app/src/main/$K/AppTheme.kt
    want "iOS's entry point" ios none iosApp/TrailMetrics/TrailMetricsApp.swift
    want "iOS's root view" ios none iosApp/TrailMetrics/ContentView.swift
    want "the Xcode build settings" ios none iosApp/TrailMetrics.xcodeproj/project.pbxproj
    want "iOS's theme root" ios none iosApp/Packages/Route/Sources/Route/AppThemeModel.swift
    want "the Koin start in shared" both none shared/src/commonMain/$K/shared/di/KoinInit.kt
    want "the Koin start of iOS" ios none shared/src/iosMain/$K/shared/di/KoinInitIos.kt
    want "a data module's definitions" both none data/src/commonMain/$K/data/di/CommonModule.kt
    want "the theme read at the start" both none data/src/commonMain/$K/data/settings/ThemeModeRepositoryImpl.kt
    want "a library version" both none gradle/libs.versions.toml
    want "what Route loads first, Android" android none androidApp/feature-route/src/main/$K/feature/route/RouteViewModel.kt
    want "what Route loads first, iOS" ios none iosApp/Packages/Route/Sources/Route/RouteViewModel.swift
    want "the map's files, Android" none android androidApp/core-ui/src/main/$K/core/map/TrailMap.kt
    want "the map's files, iOS" none ios iosApp/Packages/Route/Sources/Route/RouteMapView.swift
    want "both platforms and both measurements" both both iosApp/TrailMetrics/ContentView.swift androidApp/app/src/main/$K/MainActivity.kt \
        iosApp/Packages/Route/Sources/Route/RouteMapPlan.swift androidApp/core-ui/src/main/$K/core/map/RoutePolyline.kt
    want "nothing that a measurement sees" none none README.md docs/a.md androidApp/app/README.md androidApp/feature-history/src/main/$K/feature/history/DetailsScreen.kt \
        androidApp/feature-route/src/main/$K/feature/route/RouteScreen.kt iosApp/Packages/Route/Sources/Route/RouteView.swift iosApp/Packages/Tracking/Sources/Tracking/TrackingView.swift scripts/pre-push-check.sh
    want "tests" none none androidApp/app/src/test/$K/MainActivityThemeTest.kt shared/src/commonTest/$K/shared/di/KoinGraphCheck.kt \
        iosApp/Packages/Route/Tests/RouteTests/RouteMapPlanTests.swift iosApp/TrailMetricsUITests/LaunchUITests.swift data/src/androidHostTest/$K/data/di/UseCaseModuleTest.kt

    tmp="$(mktemp -d)"
    # shellcheck disable=SC2064 # expanded now: tmp is local
    trap "rm -rf -- '$tmp'" EXIT
    g() { git -C "$tmp" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    if git init -q "$tmp" && mkdir -p "$tmp/iosApp/TrailMetrics" && echo a >"$tmp/iosApp/TrailMetrics/ContentView.swift" && g add -A && g commit -q -m a \
        && g mv iosApp/TrailMetrics/ContentView.swift iosApp/TrailMetrics/Other.swift && g commit -q -m b; then
        out="$(cd "$tmp" && bash "$SELF" --base HEAD~1)"
        if [ "$(printf '%s\n' "$out" | sed -n 3p)" = "  iosApp/TrailMetrics/ContentView.swift  (cold-start ios: the app's start)" ]; then echo "ok   --base reads the diff, a renamed file under its old name too"; else echo "FAIL --base: $out" >&2; fails=$((fails + 1)); fi
        (cd "$tmp" && bash "$SELF" --base no-such-ref) >/dev/null 2>&1; rc=$?
        if [ "$rc" = 2 ]; then echo "ok   a base that cannot be read exits 2"; else echo "FAIL a base that cannot be read exits $rc" >&2; fails=$((fails + 1)); fi
    else
        echo "FAIL no scratch repository" >&2; fails=$((fails + 1))
    fi
    for out in "" "--base" "--files" "--bogus"; do
        bash "$SELF" $out >/dev/null 2>&1; rc=$?
        if [ "$rc" = 2 ]; then echo "ok   usage error: '$out'"; else echo "FAIL '$out' exits $rc" >&2; fails=$((fails + 1)); fi
    done
    if [ "$fails" = 0 ]; then echo "measure-scope self-test: all passed"; else echo "measure-scope self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
}

case "${1:-}" in
    --self-test) [ $# -eq 1 ] || usage; self_test; exit $? ;;
    --files) shift; [ $# -ge 1 ] || usage; printf '%s\0' "$@" | report ;;
    --base)
        [ $# -eq 2 ] || usage
        LIST="$(mktemp)" || exit 2
        trap 'rm -f "$LIST"' EXIT
        git diff --no-ext-diff --no-renames --name-only -z --end-of-options "$2" HEAD >"$LIST" 2>/dev/null \
            || { echo "measure-scope: cannot read the diff from $2" >&2; exit 2; }
        report <"$LIST" ;;
    *) usage ;;
esac
