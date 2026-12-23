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
# and, with --base, one line `  <file>  (not counted: only comments or blank lines changed)` per file that is left out so.
# Exit 0; 2 for a usage error or a diff that cannot be read.
#
# With --base, a listed file that changed only in comments and blank lines calls for nothing (owner decision of
# 2026-12-23): such lines produce no code. Every other changed line calls, an import too. The two versions of the file are
# compared whole, without their comments, so a `//` inside a string is code, and a `/*` that takes code out is a change.
# What cannot be read for certain calls for the measurement: a new, deleted or renamed file, a file type that
# only_comments_changed does not know (the Xcode project, Package.resolved), a Swift raw string, any error.
# --files has no versions to compare and judges the path alone.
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

# only_comments_changed <base commit> <path>: exit 0 when the file at the base and at HEAD differ in comments and blank lines
# only. Any other exit, an error of python3 included, means that the change counts.
only_comments_changed() {
    python3 -I - "$1" "$2" <<'PY'
import re, subprocess, sys
import xml.etree.ElementTree as ET


class Unsure(Exception):
    pass


def read(commit, path):
    return subprocess.run(["git", "cat-file", "blob", commit + ":" + path], check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode("utf-8")


def code_only(text, swift):
    """Kotlin or Swift without its comments. A newline inside a string becomes NUL, so a string stays one line."""
    if re.search(r'#+["/]' if swift else r'\$\$+"', text):
        raise Unsure("a raw string, a regex literal or a multi-dollar string")
    out, stack, i = [], [], 0  # stack: ["string", quote] or ["code", open bracket, close bracket, depth]
    while i < len(text):
        c, top = text[i], stack[-1] if stack else None
        if top and top[0] == "string":
            quote = top[1]
            if c == '"' and quote == '"':
                stack.pop()
            elif text.startswith('"""', i) and quote == '"""':
                run = re.compile('"+').match(text, i).group()
                out.append(run)
                i += len(run)
                stack.pop()
                continue
            elif c == "\n" and quote == '"':
                raise Unsure("a string without its end")
            elif text.startswith("\\(" if swift else "${", i):
                stack.append(["code", "(", ")", 0] if swift else ["code", "{", "}", 0])
                out.append(text[i:i + 2])
                i += 2
                continue
            elif c == "\\" and (swift or quote == '"'):
                out.append(text[i:i + 2].replace("\n", "\0"))
                i += 2
                continue
            out.append("\0" if c == "\n" else c)
            i += 1
        elif text.startswith("//", i):
            end = text.find("\n", i)
            i = len(text) if end < 0 else end
        elif text.startswith("/*", i):
            depth, i = 1, i + 2
            out.append(" ")
            while depth:
                if i >= len(text):
                    raise Unsure("a comment without its end")
                if text.startswith("/*", i):
                    depth, i = depth + 1, i + 2
                elif text.startswith("*/", i):
                    depth, i = depth - 1, i + 2
                else:
                    if text[i] == "\n":
                        out.append("\n")
                    i += 1
        elif c == '"':
            quote = '"""' if text.startswith('"""', i) else '"'
            stack.append(["string", quote])
            out.append(quote)
            i += len(quote)
        elif c in "'`":
            literal = re.compile(r"`[^`\n]+`" if c == "`" else r"'(\\u[0-9a-fA-F]{4}|\\.|[^\\'\n])'").match(text, i)
            if not literal or (swift and c == "'"):
                raise Unsure("a quote that is no literal")
            out.append(literal.group())
            i = literal.end()
        else:
            if top and c == top[1]:
                top[3] += 1
            elif top and c == top[2]:
                if top[3] == 0:
                    stack.pop()
                else:
                    top[3] -= 1
            out.append(c)
            i += 1
    if stack:
        raise Unsure("a string without its end")
    return "".join(out)


def without_comments(text, name):
    if name.endswith((".kt", ".kts")):
        text = code_only(text, swift=False)
    elif name.endswith(".swift"):
        text = code_only(text, swift=True)
    elif name.endswith((".keep", ".toml")):
        if '"""' in text or "'''" in text:
            raise Unsure("a string over several lines")
        text = "\n".join(line for line in text.split("\n") if not line.lstrip().startswith("#"))
    elif name.endswith((".xml", ".plist")):
        if "<![CDATA[" in text:
            raise Unsure("a CDATA section")
        text = re.sub("<!--.*?-->", lambda m: "\n" * m.group().count("\n"), text, flags=re.S)
    else:
        raise Unsure("a file type without a rule")
    return [line.rstrip() for line in text.split("\n") if line.strip()]


def elements(text):
    """Every element with its texts: a blank line inside a text is a change, one between two elements is not."""
    return [(e.tag, e.attrib, *((t if t and t.strip() else "") for t in (e.text, e.tail))) for e in ET.fromstring(text).iter()]


try:
    path = sys.argv[2]
    before, after = read(sys.argv[1], path), read("HEAD", path)
    same = before != after and without_comments(before, path) == without_comments(after, path)
    if same and path.endswith((".xml", ".plist")):
        same = elements(before) == elements(after)
except Exception:  # fail safe: what cannot be read counts
    same = False
sys.exit(0 if same else 1)
PY
}

# report [<base commit>]: reads NUL-separated paths from stdin and prints the answer. With a base, a listed file that changed
# only in comments and blank lines is named and not counted.
report() {
    local base="${1:-}" scope path line kind platform reason cold_android=0 cold_ios=0 map_android=0 map_ios=0 lines=""
    while IFS= read -r -d '' path; do
        scope="$(scope_of_path "$path")"
        [ -n "$scope" ] || continue
        if [ -n "$base" ] && only_comments_changed "$base" "$path"; then
            lines="$lines  $path  (not counted: only comments or blank lines changed)
"
            continue
        fi
        while IFS= read -r line; do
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
        done <<< "$scope"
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

        # edit <calls|free> <name> <file> <before> <after>: commits both versions and asks --base about the change.
        edit() {
            local want="$1" name="$2" file="$3" got
            mkdir -p "$tmp/$(dirname "$file")"
            printf '%b' "$4" >"$tmp/$file" && g add -A && g commit -q --allow-empty -m before \
                && printf '%b' "$5" >"$tmp/$file" && g add -A && g commit -q -m after || { echo "FAIL $name: no commits" >&2; fails=$((fails + 1)); return; }
            out="$(cd "$tmp" && bash "$SELF" --base HEAD~1)"; got=calls
            case "$out" in "cold-start: none
first-map-frame: none
  $file  (not counted: only comments or blank lines changed)") got=free ;; "cold-start: none"*) got=unnamed ;; esac
            if [ "$got" = "$want" ]; then echo "ok   $want: $name"; else echo "FAIL $name: $got, not $want" >&2; printf '%s\n' "$out" | sed 's/^/       /' >&2; fails=$((fails + 1)); fi
        }
        local main="androidApp/app/src/main/$K/MainActivity.kt" app=iosApp/TrailMetrics/ContentView.swift
        edit free "a line comment and a blank line, Kotlin" "$main" 'a()\n' '// why\n\na() // here\n'
        edit free "a KDoc block with a nested comment" "$main" '/** old */\na()\n' '/**\n * new /* nested */ "\n */\na()\n'
        edit free "a comment next to strings, chars and templates" "$main" 'val q = \x27"\x27; b("${m["k"]} // no")\n' 'val q = \x27"\x27; b("${m["k"]} // no") // yes\n'
        edit free "a comment, Swift" "$app" 'Text("\\(a("//x"))")\n' '// why\nText("\\(a("//x"))")\n'
        edit calls "a string inside a Swift interpolation" "$app" 'Text("\\(a("//x"))")\n' 'Text("\\(a("//y"))")\n'
        edit free "a comment, Gradle" androidApp/app/build.gradle.kts 'android {}\n' '// why\nandroid {}\n'
        edit free "a comment, the version catalog" gradle/libs.versions.toml 'a = "1"\n' '# why\na = "1"\n'
        edit free "a comment, the keep rules" androidApp/app/src/main/keepRules/rules.keep '-keep class A\n' '# why\n\n-keep class A\n'
        edit free "a comment, the manifest" androidApp/app/src/main/AndroidManifest.xml '<a>\n<b/>\n</a>\n' '<a>\n<!-- why\n-->\n\n<b/>\n</a>\n'
        edit calls "an import, Kotlin" "$main" 'import a.B\na()\n' 'import a.B\nimport a.C\na()\n'
        edit calls "an import, Swift" "$app" 'import A\n' 'import A\nimport B\n'
        edit calls "a comment and a line of code" "$main" 'a()\n' '// why\na()\nb()\n'
        edit calls "code that a comment takes out" "$main" 'a()\nb()\n' 'a()\n/*\nb()\n*/\n'
        edit calls "code that comes back from a comment" "$main" 'a()\n// b()\n' 'a()\nb()\n'
        edit calls "a comment sign inside a string" "$main" 'a("http://x")\n' 'a("http://y")\n'
        edit calls "a comment sign inside a string of several lines" "$main" 'a("""\n// x\n""")\n' 'a("""\n// y\n""")\n'
        edit calls "a blank line inside a string of several lines" "$app" 'a("""\nx\n""")\n' 'a("""\nx\n\n""")\n'
        edit calls "a string inside a template" "$main" 'a("${b("//x")}")\n' 'a("${b("//y")}")\n'
        edit calls "a line that starts with a star" "$main" 'a(\n*b,\n)\n' 'a(\n*c,\n)\n'
        edit calls "a Swift raw string, which is not read" "$app" 'a(#"x"#)\n' '// why\na(#"x"#)\n'
        edit calls "a comment that never ends" "$main" 'a()\n' 'a()\n/* why\n'
        edit calls "a value behind a comment sign, the version catalog" gradle/libs.versions.toml 'a = "1#2"\n' 'a = "1#3"\n'
        edit calls "a blank line inside a text, the plist" iosApp/TrailMetrics/Info.plist '<a>x\ny</a>\n' '<a>x\n\ny</a>\n'
        edit calls "an attribute, the manifest" androidApp/app/src/main/AndroidManifest.xml '<a b="1"/>\n' '<!-- why --><a b="2"/>\n'
        edit calls "a comment in the Xcode project, which is not read" iosApp/TrailMetrics.xcodeproj/project.pbxproj 'a\n' '// why\na\n'
        g rm -q "$main" && g commit -q -m gone
        out="$(cd "$tmp" && bash "$SELF" --base HEAD~1 | head -n 1)"
        if [ "$out" = "cold-start: android" ]; then echo "ok   calls: a deleted file"; else echo "FAIL a deleted file: $out" >&2; fails=$((fails + 1)); fi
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
        BASE="$(git rev-parse --verify --quiet --end-of-options "$2^{commit}")" || { echo "measure-scope: cannot read the diff from $2" >&2; exit 2; }
        LIST="$(mktemp)" || exit 2
        trap 'rm -f "$LIST"' EXIT
        git diff --no-ext-diff --no-renames --name-only -z "$BASE" HEAD >"$LIST" 2>/dev/null \
            || { echo "measure-scope: cannot read the diff from $2" >&2; exit 2; }
        cd "$(git rev-parse --show-toplevel)" && report "$BASE" <"$LIST" ;;
    *) usage ;;
esac
