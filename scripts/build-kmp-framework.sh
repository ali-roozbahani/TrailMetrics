#!/bin/sh
# Builds the TrailMetricsShared.xcframework that iosApp/Packages/SharedKit links, but only
# when one of its inputs changed since the last successful build, or the other variant is in
# place. The single entry point for building that framework, in Xcode, locally and in CI: the
# TrailMetrics scheme's Build pre-action, the app target's "Build KMP Shared Framework" phase and
# scripts/pre-push-check.sh call this script, and so do the CI job ios-build (production variant, then
# --variant uitest for the package tests and the variant's API check) and the gate's iOS UI tests step.
#
# Usage: scripts/build-kmp-framework.sh [--build-phase] [--variant production|uitest|release]
#        scripts/build-kmp-framework.sh --self-test
#   --build-phase  Called from inside the Xcode build. By then Xcode has already copied the
#                  XCFramework and compiled the Swift packages against it, so a rebuild here is
#                  too late for this build: rebuild, then fail with an error asking for another
#                  build instead of linking the stale copy. Normally the scheme pre-action has
#                  already built it (a failing pre-action fails the build) and this mode only
#                  checks the hash. It fires when the pre-action didn't run at all.
#   --variant      Which framework to put at the debug path. Without it: uitest when Xcode's
#                  CONFIGURATION is Debug-UITest, release when it is Release (an Archive builds
#                  Release), production otherwise (pre-action and --build-phase alike). Callers outside Xcode pass --variant uitest when they need the
#                  variant (CI's ios-build job, the gate's iOS UI tests step); every other
#                  step builds production.
#   --self-test    Runs this script (or $BUILD_KMP_FRAMEWORK_SCRIPT, to show a broken copy failing) in a scratch tree
#                  with a fake gradlew and a fake scripts/check-variant-api.sh, under every shell found among /bin/sh,
#                  /bin/bash and the first bash on PATH: a first build runs Gradle, an unchanged run skips it, a changed
#                  input, the other variant, CONFIGURATION=Debug-UITest or CONFIGURATION=Release rebuilds, --build-phase after a rebuild exits 1
#                  with its message (0 when up to date), an unknown option or variant exits 2 without Gradle. Exit 0 when
#                  every case passed, 1 otherwise.
#
# Variants (ADR-002, "Amendment"):
#   production  :shared's framework, what every normal Debug and Release build links.
#   uitest      The test-only variant built by :shared-uitest: the same Swift module with the
#               same API plus the UI-test seam (package dev.roozbahani.trailmetrics.uitest). It
#               is copied over the production framework's debug path, so SharedKit/Package.swift
#               stays as it is, and only after its API passed scripts/check-variant-api.sh.
#   release     :shared's framework in Kotlin's release configuration
#               (:shared:assembleTrailMetricsSharedReleaseXCFramework), what a Release build and an
#               Archive link: optimized, and its link uses no prebuilt Kotlin/Native caches. Copied over
#               the debug path as uitest is. The gate and CI build Debug only, so they never build it;
#               switching between Debug and Release in Xcode rebuilds each time (the stamp's variant).
# The stamp records the variant next to the input hash, so switching from one variant to the
# other always rebuilds and copies, and a normal build never links a variant left behind.
set -eu

usage() {
  echo "error: $1" >&2
  echo "usage: scripts/build-kmp-framework.sh [--build-phase] [--variant production|uitest|release]" >&2
  exit 2
}

# --- self-test -----------------------------------------------------------------------------------

# st_tree <dir>: a scratch tree with every input the script hashes, a copy of the script under test, a fake gradlew
# that appends its arguments to .gradle-calls and writes a framework holding a file named after its module, and a fake
# scripts/check-variant-api.sh that appends to .api-calls.
st_tree() {
  tree="$1"
  for module in domain data core shared shared-uitest; do
    mkdir -p "$tree/$module/src/commonMain/kotlin"
    echo "// $module" > "$tree/$module/src/commonMain/kotlin/Source.kt"
    echo "// $module build" > "$tree/$module/build.gradle.kts"
  done
  mkdir -p "$tree/gradle/wrapper" "$tree/scripts"
  for file in settings.gradle.kts build.gradle.kts gradle.properties gradle/libs.versions.toml \
      gradle/wrapper/gradle-wrapper.properties; do
    echo "# $file" > "$tree/$file"
  done
  cp "$ST_UNDER_TEST" "$tree/scripts/build-kmp-framework.sh"
  cat > "$tree/gradlew" <<'FAKE'
#!/bin/sh
echo "$*" >> .gradle-calls
for task in "$@"; do
  case "$task" in
    :shared:*Release*) module=shared; kind=release ;;
    :shared:*) module=shared; kind=debug ;;
    :shared-uitest:*) module=shared-uitest; kind=debug ;;
    *) continue ;;
  esac
  mkdir -p "$module/build/XCFrameworks/$kind/TrailMetricsShared.xcframework"
  : > "$module/build/XCFrameworks/$kind/TrailMetricsShared.xcframework/built-by-$module-$kind"
done
FAKE
  printf '#!/bin/sh\necho "$*" >> .api-calls\n' > "$tree/scripts/check-variant-api.sh"
  chmod +x "$tree/gradlew" "$tree/scripts/check-variant-api.sh"
}

# st_run <shell> <tree> <args>...: runs the copy in the tree; sets st_exit, st_out and st_calls (the Gradle calls).
st_run() {
  st_shell="$1"
  st_dir="$2"
  shift 2
  : > "$st_dir/.gradle-calls"
  : > "$st_dir/.api-calls"
  st_out="$(cd "$st_dir" && env -u CONFIGURATION ${ST_CONFIGURATION:+CONFIGURATION="$ST_CONFIGURATION"} \
    "$st_shell" scripts/build-kmp-framework.sh "$@" 2>&1)" && st_exit=0 || st_exit=$?
  st_calls="$(cat "$st_dir/.gradle-calls")"
}

# st_case <name> <want exit> <want: gradle|none|both|release> <text the output contains, or ''>: checks the last st_run.
st_case() {
  st_problem=""
  [ "$st_exit" = "$2" ] || st_problem="exit $st_exit, expected $2"
  case "$3" in
    none) [ -z "$st_calls" ] || st_problem="${st_problem:+$st_problem; }Gradle ran: $st_calls" ;;
    gradle) [ "$st_calls" = ":shared:assembleTrailMetricsSharedDebugXCFramework" ] \
      || st_problem="${st_problem:+$st_problem; }Gradle calls '$st_calls', expected the production task once" ;;
    both) [ "$st_calls" = ":shared:assembleTrailMetricsSharedDebugXCFramework :shared-uitest:assembleTrailMetricsSharedDebugXCFramework" ] \
      || st_problem="${st_problem:+$st_problem; }Gradle calls '$st_calls', expected both frameworks once" ;;
    release) [ "$st_calls" = ":shared:assembleTrailMetricsSharedReleaseXCFramework" ] \
      || st_problem="${st_problem:+$st_problem; }Gradle calls '$st_calls', expected the release task once" ;;
  esac
  if [ -n "$4" ]; then
    case "$st_out" in
      *"$4"*) ;;
      *) st_problem="${st_problem:+$st_problem; }output lacks '$4'" ;;
    esac
  fi
  st_total=$((st_total + 1))
  if [ -n "$st_problem" ]; then
    st_failed=$((st_failed + 1))
    echo "    FAIL $1: $st_problem"
    printf '%s\n' "$st_out" | sed 's/^/         | /'
  else
    echo "    ok   $1"
  fi
}

# st_framework_is <tree> <module> [<kind>]: the framework at the debug path is the one <module> built in <kind>
# (debug unless given).
st_framework_is() {
  [ -f "$1/shared/build/XCFrameworks/debug/TrailMetricsShared.xcframework/built-by-$2-${3:-debug}" ]
}

self_test() {
  set +e
  ST_UNDER_TEST="${BUILD_KMP_FRAMEWORK_SCRIPT:-$0}"
  case "$ST_UNDER_TEST" in /*) ;; *) ST_UNDER_TEST="$PWD/$ST_UNDER_TEST" ;; esac
  st_total=0
  st_failed=0
  st_scratch="$(mktemp -d)" || { echo "build-kmp-framework self-test: mktemp failed"; return 1; }
  trap 'rm -rf "$st_scratch"' EXIT
  st_shells=""
  for candidate in /bin/sh /bin/bash "$(command -v bash 2>/dev/null)"; do
    [ -n "$candidate" ] && [ -x "$candidate" ] || continue
    case " $st_shells " in *" $candidate "*) continue ;; esac
    st_shells="${st_shells:+$st_shells }$candidate"
  done
  echo "build-kmp-framework self-test of $ST_UNDER_TEST"
  for sh_path in $st_shells; do
    version="$("$sh_path" -c 'echo "${BASH_VERSION:-not bash}"' 2>/dev/null)"
    echo "--- $sh_path ($version)"
    tree="$st_scratch/$(echo "$sh_path" | tr '/' '_')"
    st_tree "$tree"
    ST_CONFIGURATION=""
    st_run "$sh_path" "$tree"
    st_case "first build runs Gradle and writes the stamp" 0 gradle "rebuilding shared framework (production)"
    grep -q '^production ' "$tree/shared/build/.xcode_kmp_stamp" 2>/dev/null && st_exit=0 || st_exit=1
    st_case "the stamp records the production variant" 0 gradle ""
    st_run "$sh_path" "$tree"
    st_case "unchanged second run skips Gradle" 0 none "is up to date, skipping Gradle build"
    echo "// changed" >> "$tree/domain/src/commonMain/kotlin/Source.kt"
    st_run "$sh_path" "$tree"
    st_case "a changed Kotlin input rebuilds" 0 gradle "rebuilding"
    echo "# changed" >> "$tree/gradle/libs.versions.toml"
    st_run "$sh_path" "$tree"
    st_case "a changed build file rebuilds" 0 gradle "rebuilding"
    st_run "$sh_path" "$tree" --variant uitest
    st_case "the other variant rebuilds both frameworks" 0 both "rebuilding shared framework (uitest)"
    st_framework_is "$tree" shared-uitest && [ -n "$(cat "$tree/.api-calls")" ] && st_exit=0 || st_exit=1
    st_case "the uitest variant passes the API check and is copied to the debug path" 0 both ""
    st_run "$sh_path" "$tree" --variant uitest
    st_case "an unchanged uitest run skips Gradle" 0 none "(uitest) is up to date"
    st_run "$sh_path" "$tree"
    st_case "back to production rebuilds" 0 gradle "rebuilding shared framework (production)"
    st_framework_is "$tree" shared && st_exit=0 || st_exit=1
    st_case "production's framework is at the debug path again" 0 gradle ""
    ST_CONFIGURATION=Debug-UITest
    st_run "$sh_path" "$tree"
    st_case "CONFIGURATION=Debug-UITest without --variant builds uitest" 0 both "(uitest)"
    ST_CONFIGURATION=""
    st_run "$sh_path" "$tree" --build-phase
    st_case "--build-phase after a rebuild (the variant switched back) exits 1 with its message" 1 gradle "build again"
    st_run "$sh_path" "$tree" --build-phase
    st_case "--build-phase when up to date exits 0" 0 none "is up to date"
    st_run "$sh_path" "$tree" --bogus
    st_case "an unknown option exits 2" 2 none "unknown argument '--bogus'"
    st_run "$sh_path" "$tree" --variant release
    st_case "the release variant runs the release task" 0 release "rebuilding shared framework (release)"
    st_framework_is "$tree" shared release && st_exit=0 || st_exit=1
    st_case "the release framework is copied to the debug path" 0 release ""
    st_run "$sh_path" "$tree" --variant release
    st_case "an unchanged release run skips Gradle" 0 none "(release) is up to date"
    st_run "$sh_path" "$tree"
    st_case "production after release rebuilds the debug framework" 0 gradle "(production)"
    st_framework_is "$tree" shared && st_exit=0 || st_exit=1
    st_case "production's framework is at the debug path after release" 0 gradle ""
    ST_CONFIGURATION=Release
    st_run "$sh_path" "$tree"
    st_case "CONFIGURATION=Release without --variant builds release" 0 release "(release)"
    ST_CONFIGURATION=""
    st_run "$sh_path" "$tree" --variant bogus
    st_case "an unknown variant exits 2" 2 none "unknown variant 'bogus'"
    fresh="$tree-fresh"
    st_tree "$fresh"
    st_run "$sh_path" "$fresh" --variant release
    st_case "a first build that is a release one succeeds" 0 release "rebuilding shared framework (release)"
    st_framework_is "$fresh" shared release && st_exit=0 || st_exit=1
    st_case "its framework is at the debug path" 0 release ""
  done
  echo "build-kmp-framework self-test: $((st_total - st_failed))/$st_total cases passed"
  [ "$st_total" -gt 0 ] && [ "$st_failed" -eq 0 ]
}

if [ "${1:-}" = "--self-test" ]; then
  [ $# -eq 1 ] || usage "--self-test takes no other argument"
  self_test
  exit $?
fi

cd "$(dirname "$0")/.."

BUILD_PHASE=false
VARIANT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --build-phase)
      BUILD_PHASE=true
      ;;
    --variant)
      [ $# -ge 2 ] || usage "--variant needs a value"
      [ -z "$VARIANT" ] || usage "--variant given twice"
      case "$2" in
        production|uitest|release) VARIANT="$2" ;;
        *) usage "unknown variant '$2'" ;;
      esac
      shift
      ;;
    *)
      usage "unknown argument '$1'"
      ;;
  esac
  shift
done
if [ -z "$VARIANT" ]; then
  case "${CONFIGURATION:-}" in
    Debug-UITest) VARIANT=uitest ;;
    Release) VARIANT=release ;;
    *) VARIANT=production ;;
  esac
fi

# The hash covers everything that changes the framework's content: Kotlin sources of the four
# exported modules and of shared-uitest (both variants hash the same inputs; the stamp's variant
# is what tells them apart), their build files, settings, the version catalog, the root build file
# (allWarningsAsErrors), gradle.properties (kotlin.native.*), the Gradle wrapper version and
# local.properties (BuildKonfig compiles DIRECTIONS_API_KEY into the iOS framework).
STAMP_FILE="shared/build/.xcode_kmp_stamp"
XCFRAMEWORK="shared/build/XCFrameworks/debug/TrailMetricsShared.xcframework"
SOURCE_DIRS="domain/src data/src core/src shared/src shared-uitest/src"
BUILD_FILES="settings.gradle.kts build.gradle.kts gradle.properties gradle/libs.versions.toml gradle/wrapper/gradle-wrapper.properties domain/build.gradle.kts data/build.gradle.kts core/build.gradle.kts shared/build.gradle.kts shared-uitest/build.gradle.kts"
OPTIONAL_FILES="local.properties"

VARIANT_XCFRAMEWORK="shared-uitest/build/XCFrameworks/debug/TrailMetricsShared.xcframework"
RELEASE_XCFRAMEWORK="shared/build/XCFrameworks/release/TrailMetricsShared.xcframework"

INPUT_LIST="$(mktemp)"
trap 'rm -f "$INPUT_LIST" "$INPUT_LIST.sums"' EXIT
find $SOURCE_DIRS -type f \( -name "*.kt" -o -name "*.kts" \) > "$INPUT_LIST"
for file in $BUILD_FILES; do
  if [ ! -f "$file" ]; then
    echo "error: KMP framework input $file is missing"
    exit 1
  fi
  echo "$file" >> "$INPUT_LIST"
done
for file in $OPTIONAL_FILES; do
  if [ -f "$file" ]; then
    echo "$file" >> "$INPUT_LIST"
  fi
done

# Content hash, not mtime: a touch or a branch round-trip that restores the same content
# doesn't force a Gradle run. Written to a file so a find/shasum failure stops the script.
sort -o "$INPUT_LIST" "$INPUT_LIST"
tr '\n' '\0' < "$INPUT_LIST" | xargs -0 shasum > "$INPUT_LIST.sums"
CURRENT_HASH="$(shasum < "$INPUT_LIST.sums" | awk '{print $1}')"

STAMP_VALUE="$VARIANT $CURRENT_HASH"
if [ -f "$STAMP_FILE" ] && [ -d "$XCFRAMEWORK" ] && [ "$(cat "$STAMP_FILE")" = "$STAMP_VALUE" ]; then
  echo "KMP shared framework ($VARIANT) is up to date, skipping Gradle build."
  exit 0
fi

echo "KMP source or framework variant changed, rebuilding shared framework ($VARIANT)..."
# Drop the stamp first and write it only after Gradle, the API check and the copy succeed
# (set -e), so a failed or interrupted build can never leave a stamp that matches a stale or
# partial framework. The framework at the debug path goes too, so Gradle always writes
# production's framework again even when the variant was copied over it.
rm -f "$STAMP_FILE"
rm -rf "$XCFRAMEWORK"
if [ "$VARIANT" = uitest ]; then
  # Production is built too: the API check compares the two.
  ./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework :shared-uitest:assembleTrailMetricsSharedDebugXCFramework
  scripts/check-variant-api.sh "$XCFRAMEWORK" "$VARIANT_XCFRAMEWORK" || exit 1
  rm -rf "$XCFRAMEWORK"
  cp -R "$VARIANT_XCFRAMEWORK" "$XCFRAMEWORK"
elif [ "$VARIANT" = release ]; then
  ./gradlew :shared:assembleTrailMetricsSharedReleaseXCFramework
  # Gradle makes the debug folder only for a debug build, which a fresh checkout has not had.
  mkdir -p "$(dirname "$XCFRAMEWORK")"
  cp -R "$RELEASE_XCFRAMEWORK" "$XCFRAMEWORK"
else
  ./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework
fi
echo "$STAMP_VALUE" > "$STAMP_FILE"

if [ "$BUILD_PHASE" = true ]; then
  echo "error: The KMP shared framework was out of date when this Xcode build started, so this" \
    "build compiled against the old copy. It is rebuilt now: build again. The shared TrailMetrics" \
    "scheme's Build pre-action normally prevents this; check that Xcode uses that scheme and not" \
    "a per-user copy (xcuserdata) without the pre-action."
  exit 1
fi
