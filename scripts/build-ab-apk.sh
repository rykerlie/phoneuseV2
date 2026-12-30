#!/usr/bin/env bash
# Build one section (S0..S10) as a side-by-side test APK.
# Each APK gets its own applicationId, app label and version, so installing it
# NEVER updates com.phoneuse (your real Pocket/OpenPhoneUse app) or another section.
#
# Usage:
#   ./scripts/build-ab-apk.sh S6 [output-dir]
#   ./scripts/build-ab-apk.sh --all [output-dir]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -A COMMITS=(
  [S0]=31d08c3 [S1]=3c7c4f0 [S2]=b76df4d [S3]=37e875d [S4]=2c2f6bb
  [S5]=524e153 [S6]=25eb9d4 [S7]=d7bfa15 [S8]=a69faeb [S9]=e9e548e [S10]=d755698
)

patch_section() {
  local work="$1" sec="$2"
  local id="com.phoneuse.rebuild.$(echo "$sec" | tr '[:upper:]' '[:lower:]')"
  local num="${sec#S}"
  local label="Rebuild $sec (test)"

  python3 - "$work" "$id" "$num" "$label" <<'PY'
import os, re, sys
work, app_id, num, label = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
root = os.path.join(work, "app", "src", "main")

def sub(path, pairs):
    p = os.path.join(work, path)
    if not os.path.isfile(p): return
    s = open(p).read()
    for old, new in pairs:
        s2 = re.sub(old, new, s, count=1)
        if s2 == s:
            raise SystemExit(f"PATCH FAILED in {path}: pattern not found: {old}")
        s = s2
    open(p, "w").write(s)

def ensure_buildconfig_import(path):
    """BuildConfig lives in the namespace package (com.phoneuse), so files in
    sub-packages need an explicit import before the patched constant compiles."""
    p = os.path.join(work, path)
    if not os.path.isfile(p): return
    s = open(p).read()
    if "import com.phoneuse.BuildConfig" in s: return
    lines = s.split("\n")
    for i, line in enumerate(lines):
        if line.startswith("package "):
            lines.insert(i + 1, "\nimport com.phoneuse.BuildConfig")
            break
    else:
        lines.insert(0, "import com.phoneuse.BuildConfig")
    open(p, "w").write("\n".join(lines))

sub("app/build.gradle.kts", [
    # Match the original release build: R8 minify + shrink stay ON. Only the
    # signing key changes, because CI has no release keystore (debug key used).
    (r'signingConfig = signingConfigs\.findByName\("release"\)', 'signingConfig = signingConfigs.getByName("debug")'),
    (r'applicationId = "com\.phoneuse"', f'applicationId = "{app_id}"'),
    (r'versionCode = \d+', f'versionCode = {100 + num}'),
    (r'versionName = "[^"]+"', f'versionName = "0.0.56-rebuild-s{num}"'),
])
sub("app/src/main/res/values/strings.xml", [
    (r'(<string name="app_name"[^>]*>)[^<]*(</string>)', r'\g<1>' + label + r'\g<2>'),
])
# Own-package checks must follow the test applicationId, otherwise the agent
# treats its own UI as a target app in Text-Only mode.
sub("app/src/main/java/com/phoneuse/agent/AgentLoop.kt", [
    (r'val NO_TIP_PACKAGES = setOf\("com\.phoneuse",', 'val NO_TIP_PACKAGES = setOf(BuildConfig.APPLICATION_ID,'),
])
sub("app/src/main/java/com/phoneuse/agent/RiskJudge.kt", [
    (r'const val OWN_PACKAGE = "com\.phoneuse"', 'val OWN_PACKAGE: String = BuildConfig.APPLICATION_ID'),
])
sub("app/src/main/java/com/phoneuse/routine/RoutineEngine.kt", [
    (r'val ownPackage: String = "com\.phoneuse"', 'val ownPackage: String = BuildConfig.APPLICATION_ID'),
])
sub("app/src/main/java/com/phoneuse/service/AccessibilityTreeReader.kt", [
    (r'const val OWN_PACKAGE = "com\.phoneuse"', 'val OWN_PACKAGE: String = BuildConfig.APPLICATION_ID'),
])
sub("app/src/main/java/com/phoneuse/service/IdleWaiter.kt", [
    (r'private const val OWN_PACKAGE = "com\.phoneuse"', 'private val OWN_PACKAGE: String = BuildConfig.APPLICATION_ID'),
])
for _f in (
    "app/src/main/java/com/phoneuse/agent/AgentLoop.kt",
    "app/src/main/java/com/phoneuse/agent/RiskJudge.kt",
    "app/src/main/java/com/phoneuse/routine/RoutineEngine.kt",
    "app/src/main/java/com/phoneuse/service/AccessibilityTreeReader.kt",
    "app/src/main/java/com/phoneuse/service/IdleWaiter.kt",
):
    ensure_buildconfig_import(_f)
PY
}

build_one() {
  local sec="$1" out="$2" commit="${COMMITS[$1]}"
  local work
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' RETURN
  echo "=== Building $sec ($commit) -> com.phoneuse.rebuild.$(echo "$sec" | tr '[:upper:]' '[:lower:]') ==="
  git -C "$REPO_ROOT" archive "$commit" | tar -x -C "$work"
  patch_section "$work" "$sec"
  # CI-only: some fork checkpoints pin the Gradle JVM to 1 GB, which R8 cannot
  # finish in release mode. Raise the heap in this temporary copy only; app
  # source is untouched.
  sed -i 's/^org\.gradle\.jvmargs=.*/org.gradle.jvmargs=-Xmx4096m -XX:MaxMetaspaceSize=768m -Dfile.encoding=UTF-8/' "$work/gradle.properties"
  (cd "$work" && ./gradlew assembleRelease --no-daemon --max-workers=1 --stacktrace)
  mkdir -p "$out"
  cp "$work/app/build/outputs/apk/release/app-release.apk" "$out/rebuild-$sec.apk"
  echo "WROTE $out/rebuild-$sec.apk (package com.phoneuse.rebuild.$(echo "$sec" | tr '[:upper:]' '[:lower:]'))"
}

if [[ "${1:-}" == "--all" ]]; then
  OUT="${2:-$REPO_ROOT/ab-apks}"
  for s in S0 S1 S2 S3 S4 S5 S6 S7 S8 S9 S10; do build_one "$s" "$OUT"; done
else
  SEC="${1:-}"
  if [[ -z "${COMMITS[$SEC]+x}" ]]; then
    echo "Usage: $0 S0|S1|...|S10 [--all] [output-dir]" >&2
    exit 2
  fi
  build_one "$SEC" "${2:-$REPO_ROOT/ab-apks}"
fi
