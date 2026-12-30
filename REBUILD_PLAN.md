# Pocket rebuild from literal OpenPhoneUse v0.0.10 — feature sections & break audit

Branch: `arena/2463e1d3-phoneusev2`
Baseline: `joungminsung/OpenPhoneUse` tag `v0.0.10` (`550d6d8015b2e3c15abe2e6e6a951a8c21c7057d`, pre-Skydive)
Fork target: `rykerlie/Pocket` branch `arena/13847527-pocket` @ `bbae762` ("Add one-build Accessibility regression test switches")

## What was done

1. **Literal baseline** — commit `31d08c3`: exact byte-for-byte copy of all 627 files of upstream v0.0.10 (`diff -rq` clean).
2. **One feature section at a time** — commits `3c7c4f0` .. `d755698` (S1..S10). Each checkpoint is the exact historical tree of the corresponding Pocket commit, replayed on top of the literal v0.0.10 baseline. Every checkpoint was verified with `diff -rq` against the matching Pocket tree.
3. **Final parity** — `d755698` is byte-for-byte identical to Pocket `bbae762` for the whole tree (code, resources, manifest, Gradle, CI, docs). Verified with `diff -rq` (zero differences).
   Branch HEAD adds only A/B testing tooling on top, not app code: `REBUILD_PLAN.md`, `TESTING.md`, `scripts/build-ab-apk.sh`, and `.github/workflows/build-apk.yml` (adapted for side-by-side builds). Verify: `git diff --stat d755698 HEAD` lists exactly these four files, and `diff -rq app` against Pocket `bbae762` is empty.
4. **Build identity** — checkpoint source is identical, but the A/B APKs are not byte-identical to the fork's own build. `scripts/build-ab-apk.sh` changes `applicationId` (`com.phoneuse.rebuild.sN`), `versionCode`/`versionName`, `app_name`, and five own-package constants (`BuildConfig.APPLICATION_ID`). It also signs the release variant with the debug key, because CI has no release keystore. R8 minify and resource shrink stay on, as in upstream and the fork. S0 was built as a debug variant until commit `de7e988`; the S0 APK from before that commit is not a valid baseline.

## Feature sections (chronological, from the fork's own commit history)

| Section | Commit on this branch | Pocket commit range | Feature section | Accessibility-boundary delta |
|---|---|---|---|---|
| S0 | `31d08c3` | v0.0.10 | Literal upstream baseline (pre-Skydive) | 3 `TYPE_ACCESSIBILITY_OVERLAY` windows (blocker, border, dock); no Shizuku; no settings writes. Service declaration and `res/xml/accessibility_config.xml` are the reference. |
| S1 | `3c7c4f0` | `2494523`..`08ea8a4` | Fork seed: Termux/Tavily/ReadDocument tool modules, PDF OCR, screen-control toggle, APK CI | Manifest adds `com.termux.permission.RUN_COMMAND` + `TermuxResultReceiver`. No accessibility window or service change. |
| S2 | `b76df4d` | `b694ad6`..`c52eb88` | Directional swipes, drag/spread tap, canvas analysis, tap verification, bounded live updates in chat & takeover | Tool/prompt/UI only. |
| S3 | `37e875d` | `46ce53e`..`756ff16` | Developer diagnostics, timing & tool traces, overlay debug lines | No service/window change. |
| S4 | `2c2f6bb` | `75deb40`..`ac02b31` | Parallel chat, goals, second answerer (`nonScreenRunner`) | No service/window change. |
| S5 | `524e153` | `4216051`..`3054cc3` | Adaptive screen grid, local OCR, approval prompts | New agent tools only. |
| **S6** | **`25eb9d4`** | `8ffb849`..`9b77efc` | **Collapsible control panel + restore bubble + text-only takeover design** | **FIRST window-boundary change: 4th `TYPE_ACCESSIBILITY_OVERLAY` window (`restoreBubble`) added on every `addWindows()`; capture/blocker frame waits and `FLAG_NOT_TOUCHABLE` toggles expanded to 4 views.** |
| **S7** | **`d7bfa15`** | `c6bdfc5`..`80e06a3` | **Opt-in / automatic Shizuku accessibility recovery** | **FIRST settings-writing code: Shizuku provider + `INTERACT_ACROSS_USERS_FULL` in manifest; 2 s monitor thread that writes `settings put secure enabled_accessibility_services` and `accessibility_enabled 1`.** |
| S8 | `a69faeb` | `f50e48a`..`9f94536` | Indexed text-only screen control + transient warnings + unified text-only screen | `onAccessibilityEvent` gains Toast/Snackbar/announcement capture; `ScreenOcr` runs two on-device ML Kit recognizers per text-only read. |
| **S9** | **`e9e548e`** | `687c453`..`ee1fcb8` | **Shizuku health monitor + failure snapshots** | **Explicit periodic forced rebind: every 2 s health probe, 3 UNHEALTHY ⇒ `forceRebind()` (`REBIND_SCRIPT` removes the component from `enabled_accessibility_services`, `sleep 1`, re-adds it and sets `accessibility_enabled 1`), cooldown 30 s.** |
| S10 | `d755698` | `3eca77b`..`bbae762` | One-shot recovery, reconnect wait, overlay mitigations, A/B test switches | Periodic monitor startup removed; `recoverOnce` skips settings writes when the component is already listed; `AgentRunner` and `ToolExecutor` still call `recoverOnce` and wait up to 25 s, releasing/recreating the overlay on reconnect. |

`accessibility_config.xml`, `PhoneUseAccessibilityService`'s service declaration, and `disableSelf()`/`stopSelf()` are unchanged from v0.0.10 in every section (0 calls).

## Where it breaks — code evidence

- **S1–S5 (clean on the Accessibility boundary):** no new Accessibility-owned window, no settings write, no change to `onServiceConnected`/`onUnbind`/`onDestroy`, and `accessibility_config.xml` is byte-identical to v0.0.10.
- **S6 — first structural change to the overlay that owns the red border and bottom AI controls** (commit `25eb9d4`, from Pocket `8ffb849` "Add collapsible screen-control panel with restore bubble"):
  - `app/src/main/java/com/phoneuse/overlay/OverlayManager.kt`: `addWindows()` now adds `restoreBubble` as a 4th `TYPE_ACCESSIBILITY_OVERLAY` window (S0 has 3: blocker, border, dock). Its params use `FLAG_NOT_FOCUSABLE | FLAG_LAYOUT_IN_SCREEN` without `DOCK_BASE_FLAGS` (`FLAG_NOT_TOUCH_MODAL`), and the window is created on *every* takeover even while hidden (`alpha = 0f`, `FLAG_NOT_TOUCHABLE`).
  - `hiddenForCapture()` and `awaitBlockerApplied()` now await frame commits for `restoreBubble` too, and `applyState()` toggles its flags/alpha on every state change.
  - The `omitRestoreBubble` switch exists only from S10 (`d755698`, `AccessibilityTestMode`), not in S6. To isolate the 4th window at S6, the window must be removed from `addWindows()` by hand, or the test is run on the S10 build with the switch set.
- **S7 — first code that writes Android Accessibility settings** (`d7bfa15`, from `c6bdfc5` + `4153e03`): `app/src/main/java/com/phoneuse/shizuku/AccessibilityRepairUserService.kt` runs a 2 s monitor loop with `REPAIR_SCRIPT` (`settings --user current put secure enabled_accessibility_services ...`, `settings --user current put secure accessibility_enabled 1`). Manifest adds `rikka.shizuku.ShizukuProvider` (`android:permission="android.permission.INTERACT_ACROSS_USERS_FULL"`) and `<queries> moe.shizuku.privileged.api </queries>`.
- **S8 — new work inside the Accessibility event callback**: `PhoneUseAccessibilityService.onAccessibilityEvent()` adds `TransientUiMessages` capture on `TYPE_ANNOUNCEMENT` and Toast/Snackbar events (`S10` lines ~112–122). `ScreenOcr.recognize()` creates two ML Kit recognizers (Latin + Chinese) per text-only screen read from `ToolExecutor.prepareTextOnly()`.
- **S9 — strongest code-level candidate for repeated disconnects; not yet confirmed on a device** (`e9e548e`, from `687c453` + `1294c14`): `AccessibilityRepairUserService.startMonitoring()` checks runtime health every 2 s; after `RUNTIME_FAILURES_BEFORE_REBIND = 3` it calls `forceRebind()` with `REBIND_COOLDOWN_MS = 30_000L`. `REBIND_SCRIPT` removes the app's component from `enabled_accessibility_services`, `sleep 1`, and re-adds it — an app-initiated unbind/rebind cycle that necessarily removes all `TYPE_ACCESSIBILITY_OVERLAY` windows (red border + bottom AI controls) while the task is active.
- **S10 (final fork, still failing) — the remaining regression surface**:
  - `AccessibilityRepairUserService.recoverOnce()` (starts line 89) now skips both `repair()` and `forceRebind()` when the component is already listed; so the S9 periodic loop is gone, but the *initial* unbind still has to come from elsewhere (S6/S8 or the platform).
  - `AgentRunner.kt` disconnect watcher (`connected.first { !it }`, line 500) calls `attemptShizukuRecovery()`, waits `ACCESSIBILITY_RECOVERY_WAIT_MS = 25_000L`, then on reconnect calls `overlay.releaseNow()` and `engage()` — new overlay windows mid-task.
  - `ToolExecutor.recoverAfterUnavailable()` (starts line 361) calls `recoverOnce` on `ServiceUnavailableException` and polls `refresh()` every 200 ms for 25 s, returning "STOPPED: Accessibility recovered; the interrupted action was not replayed" so the model issues another turn (extra API call / repeated action).
  - `OverlayManager.restoreBubble` (S6) and `PhoneUseAccessibilityService.onAccessibilityEvent` transient capture (S8) remain.

## Phone A/B protocol (one section at a time, no task cancellation)

Each checkpoint on this branch is a complete, installable project at a known commit. Install S0 first (literal v0.0.10), verify the task completes with the border/dock stable, then install S1, S2, ... in order and run the same fixed 5–10 minute task. The **first section where unbind/destroy/connect cycles appear** is the regression section. Because S6 is the first Accessibility-boundary change, if S5 is stable and S6 breaks, the fork's `omitRestoreBubble` switch (or removing the 4th window) isolates it without discarding task progress or stopping AI control. If S6 is stable and S7/S9 breaks, the Shizuku settings-writing/force-rebind path is the cause.

## Text screen takeover design (must be preserved)

The fork's text screen takeover is assembled across S6, S8 and S10 and is preserved byte-for-byte at `d755698`:
- `SettingsStore.ScreenContent.TEXT_ONLY` + `OverlayManager` collapsible dock / see-through / `RestoreBubble`;
- `ToolExecutor.TextOnlyElementAssembler` and `prepareTextOnly()` merging accessibility nodes with on-device Latin+Chinese OCR into one indexed list (`ScreenOcr.kt`, `TreeCompressor.uiElements`);
- `ScreenToolSpecs.forTextOnly()` and `AgentPrompt` text-only indexed-control instructions with recent-action ledger (`AgentLoop.textOnly`);
- `AgentEventReducer` / `OverlayUi` bounded live updates and takeover traces;
- `TransientUiMessages` + `PhoneUseAccessibilityService` transient event capture;
- `ToolExecutor` own-app-foreground rejection for text-only reads.
