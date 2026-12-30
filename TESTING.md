# Side-by-side A/B testing instructions (safe: will NOT update your installed apps)

## Why these builds cannot update your app

Your real Pocket / OpenPhoneUse app is installed as package `com.phoneuse`.
`scripts/build-ab-apk.sh` builds each checkpoint (S0..S10) in a temporary directory with a **different package identity**:

| Section | APK file | applicationId | App label shown in Settings |
|---|---|---|---|
| S0 | `ab-apks/rebuild-S0.apk` | `com.phoneuse.rebuild.s0` | `Rebuild S0 (test)` |
| S1 | `ab-apks/rebuild-S1.apk` | `com.phoneuse.rebuild.s1` | `Rebuild S1 (test)` |
| … | … | … | … |
| S10 | `ab-apks/rebuild-S10.apk` | `com.phoneuse.rebuild.s10` | `Rebuild S10 (test)` |

Unique `applicationId` + debug signing means Android treats each one as a **separate app**. Installing them adds new apps side by side; it never updates, replaces, or reads the data of `com.phoneuse`. Each also has `versionCode = 100+N` and `versionName = 0.0.56-rebuild-sN`, so the version is visibly distinct. The script patches the test checkout's 5 own-package constants to `BuildConfig.APPLICATION_ID` so Text-Only mode behaves correctly under the test package. The branch source itself stays byte-identical to Pocket `bbae762`.

## Prerequisites

- GitHub Actions on this repository (`.github/workflows/build-apk.yml`, adapted from Pocket's workflow).
- `gh` CLI authenticated, `adb` available and USB debugging enabled on the phone.
- Optionally the `DEBUG_KEYSTORE_BASE64` repository secret (base64 of `~/.android/debug.keystore`, same format as Pocket). **Not required** for side-by-side builds: without it Gradle auto-generates a debug key, and each APK's unique `applicationId` still prevents updating `com.phoneuse`. To set it: `gh secret set DEBUG_KEYSTORE_BASE64 < debug.keystore.b64`.

## 1. Build on GitHub Actions (recommended)

The workflow is named `Build Android APK` and takes a `section` input (`S0`..`S10` or `all`). Build S0 first:

```bash
gh workflow run "Build Android APK" --ref arena/2463e1d3-phoneusev2 -f section=S0
```

Wait for the run, then download the artifact:

```bash
gh run list --workflow "Build Android APK" --limit 1
gh run download <run-id>      # gives ab-apks/rebuild-S0.apk (or all 11 with -f section=all)
```

Build all 11 checkpoints in one run:

```bash
gh workflow run "Build Android APK" --ref arena/2463e1d3-phoneusev2 -f section=all
```

The workflow checks out full git history (`fetch-depth: 0`), sets up Java 21 + Android SDK, builds each section in an isolated temp directory with `scripts/build-ab-apk.sh`, verifies via `aapt`/`apksigner` that every APK's package is `com.phoneuse.rebuild.sN` (and **fails** if anything is `com.phoneuse`), and uploads the APKs as an artifact. It never uploads to a GitHub release and never touches `com.phoneuse`.

### One-time setup on this new repository

GitHub only lists dispatchable workflows from the **default branch** (`main`), so copy the workflow there once, then dispatch with `--ref`:

```bash
gh api repos/rykerlie/phoneuseV2/contents/.github/workflows/build-apk.yml \
  -f message='Add side-by-side A/B APK build workflow' \
  -f content="$(base64 -w0 .github/workflows/build-apk.yml)" \
  -f branch=main
gh workflow run "Build Android APK" --ref arena/2463e1d3-phoneusev2 -f section=S0
```

## 1b. Build locally instead (optional)

With Android Studio / JDK 21 + Android SDK locally:

```bash
cd /home/user/phoneuseV2
./scripts/build-ab-apk.sh S0        # or --all for all 11
```

## 2. Verify the package identity before installing (optional but recommended)

```bash
AAPT="$(find "$ANDROID_HOME/build-tools" -name aapt -type f | sort -V | tail -n1)"
"$AAPT" dump badging ab-apks/rebuild-S0.apk | head -3
```

Expected: `package: name='com.phoneuse.rebuild.s0' versionCode='100' versionName='0.0.56-rebuild-s0'`, `application-label:'Rebuild S0 (test)'`.
**Do not install** if the package shows `com.phoneuse`.

## 3. Install and set up ONE section at a time

```bash
adb install ab-apks/rebuild-S0.apk
```

**Important — only one Accessibility service at a time:**
1. In phone Settings → Accessibility → Downloaded services, **turn OFF your real Pocket / OpenPhoneUse** service (and any other previously installed `Rebuild Sx (test)` service). Two enabled services would both receive events and draw overlays, invalidating the test.
2. Turn ON `Rebuild S0 (test)` and allow it to draw over other apps / any prompts it asks for.
3. Open `Rebuild S0 (test)`, configure the same model/API key and settings as your real app, and enable Developer diagnostics if available.

## 4. Run the fixed test task

Run the **same task prompt** for 5–10 minutes (or until ≥3 disconnect cycles occur). Keep phone, network, Shizuku state, and task identical across sections. Record:
- whether the red screen border and bottom AI controls stay visible without gaps;
- unbind/destroy/connect cycle timestamps (Developer diagnostics);
- whether the task repeats actions or fails;
- API request count around any gap.

## 5. Advance one section at a time

```bash
adb install ab-apks/rebuild-S1.apk     # then enable ONLY Rebuild S1 (test) in Accessibility
# ... repeat S2, S3, ... up to S10
```

**The first section where the disconnects appear is the regression section.**
- S0..S5 should behave like upstream v0.0.10 (no Shizuku, no extra overlay window).
- S6 is the first section with the 4th restore-bubble Accessibility window and the text-only takeover design.
- S7/S9 are the first sections with Shizuku settings writes and the forced-rebind loop.
- S10 is the exact current fork code.

Stop at the first breaking section and tell me which one it is. I will then make the minimal fix on top of `d755698` (S10), keeping all other fork code — including the text screen takeover design — byte-for-byte unchanged, and give you a safe side-by-side APK of the fix.

## Optional: run unit tests for a section without Gradle install

The build script uses `assembleDebug`; to also run unit tests on a section's patched tree, add `testDebugUnitTest` to the Gradle invocation in `scripts/build-ab-apk.sh` (or run `./gradlew testDebugUnitTest` directly on an unpatched checkout of the section commit).
