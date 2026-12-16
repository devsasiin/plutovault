# Pluto Vault — development status

## Milestone record policy

Completed milestones are stable baselines, not a backlog for incidental rewrites. Change completed behavior only for a justified bug, security or compatibility fix, or explicit product requirement; keep the change narrow, add regression tests, and document the reason and re-verification in a dated follow-up. Preserve historical evidence rather than silently editing prior completion claims. For each new milestone record its scope, design decisions, implemented behavior and key files, preservation/security constraints, automated verification and device observations, limitations, completion status/date, and next steps. Mark unverified work as such.

## Product decisions

- Privacy-first, offline-first Flutter/Dart app for macOS, iOS and Android; users own their local financial data. No mandatory cloud, account or backend.
- Initial investments are INR-based. Financial modules must use a documented decimal-safe representation and derive totals from the transaction ledger.
- Use one encrypted local vault file initially. No database is needed at the current scale; reassess only with evidence from file size and save performance.
- Build on AES-256-GCM and Argon2id. Platform credential storage is for future optional device unlock, not the only way to recover portable backups.

## Milestone 1: preservation and legacy recovery

- Dashboard vault inspection is read-only; the destructive legacy save button and decrypted JSON display were removed.
- Known inputs: historical Base64-encoded JSON, matching plain JSON, and the shipped fixed-key CBC prototype. Detection checks both expected lists and supported schema markers without defaulting missing fields to empty. A malformed, unsupported, oversized or unreadable vault is not rewritten. CBC cannot provide proof of authenticity.
- The explicit desktop recovery command writes a separate password-protected AES-GCM export to a unique directory, reopens it from disk, and checks that its decrypted JSON text exactly matches the validated legacy payload. It never installs or replaces a primary file. No new dependency was added.
- The audited macOS file was a readable, empty CBC test fixture. The historical padding failure cannot be attributed to that file; its original failing input and build settings were not available. No installed vault was migrated or modified in this milestone.

## Milestone 2: authenticated format and atomic primary storage

Objective: make the vault safe to reopen and update before exposing storage to the app UI. The storage boundary is in `lib/core/storage/`, the format policy and crypto orchestration are in `lib/core/security/`, and regression tests are in `test/vault_file_service_test.dart` and `test/vault_manager_test.dart`. No new packages were added.

- New writes use envelope v2 with AES-256-GCM authenticated header data. Version, purpose, cipher, and the pinned Argon2id profile (64,000 KiB, 3 iterations, 2 lanes, 32-byte output) and salt are bound to the payload. Nonce, tag, canonical Base64, and file size are checked before expensive derivation. The file cap is 16 MiB. The inner primary schema is independently versioned and rejects missing or unknown top-level fields instead of defaulting to empty.
- V2 distinguishes primary vaults from recovery exports. The existing v1 no-header-AAD exports remain readable through the explicit recovery payload API, never as a primary; do not rename either recovery format over `Vault.pluto`. New exports use v2 and preserve the original payload text, including legacy fields the primary schema does not yet model.
- `VaultFileService` stages and flushes encrypted files on the same filesystem, verifies the staged content from disk, and renames it into place without first deleting the primary. It retains the last authenticated generation in `Vault.pluto.previous`. Saves require the revision from the last open; stale saves are rejected instead of overwriting someone else's edits. Writers serialize within one isolate and use a stable advisory lock between cooperating processes.
- An interrupted staging directory is ignored. There is no fallback on a wrong password or damaged primary. The explicit restore API authenticates the previous generation and publishes it only into a missing primary path. New creation is also blocked while a previous copy exists. If the primary is unreadable, preserve it before any manual move or recovery. Do not modify vault files while an app writer is active.
- Scope: this milestone provides the storage API, not in-app create/unlock/import. The dashboard remains read-only. The process-interruption checks were run on macOS; file flush and atomic rename do not prove persistence of directory changes after a sudden power loss. Mobile filesystem behavior and device-level power-loss behavior are unverified. No installed vault was opened or changed.

## Milestone 3: in-app access and locking

- Fresh installs can create an encrypted vault with a confirmed passphrase. On a later launch, the app requires the passphrase before showing the dashboard or portfolio. Passphrases are not persisted; accepted submissions and backgrounded fields are cleared. Synchronously rejected validation (e.g., a 14-character creation passphrase) shows a red error and keeps obscured inputs for correction; leaving the foreground still clears them.
- Lock manually, after five minutes of inactivity, or when Flutter reports that the app has left the foreground. Locking discards the unlocked snapshot and protected navigation. An in-progress write may finish on disk after lock, but its result cannot unlock the UI.
- Legacy, unreadable, and unsupported files block creation. The previous generation is offered only if the primary is missing, and restoring it requires an explicit action and successful authentication. The app never chooses it as a fallback.

## Milestone 4: portable encrypted backup and import

- From the unlocked dashboard, choose **Export encrypted backup** and re-enter the current passphrase. The app verifies the committed revision, encrypts a separate portable file with fresh salt and nonce, and verifies that it decrypts to the exact original payload. The selected destination receives only encrypted bytes. On macOS, choose a folder; each export creates its own `pluto-backup-*` subfolder.
- Where neither local generation exists, choose **Choose encrypted backup**, select a portable backup, and enter the passphrase used at export. Import authenticates and validates the backup, then reseals and verifies a new primary vault. The source stays unchanged. Import never merges, replaces or migrates a local file. The authenticated backup purpose distinguishes it from primary vaults and legacy recovery exports; do not rename backups into the vault slot.
- No mandatory network or new packages. Pick a local folder or file provider to keep backups offline. The Mac-to-iPhone document-picker path has been user-tested; iPhone-originated export, Android pickers, other file providers, and OS backup/snapshot policy still need verification. Locking drops application references; it does not guarantee erasure of Dart strings from memory or conceal OS screenshots.

## Preserving and recovering a legacy file

1. Quit any older build that can overwrite the file. Keep the original and work from a duplicate in a private local location. A plaintext, Base64 or old prototype CBC copy must be treated as readable financial data. Do not sync it or commit it to Git.
2. From the Flutter app directory, run the command below with the duplicate file and an **existing**, private output directory. The new passphrase is entered twice with terminal echo disabled; do not put it in the command line. Use a unique passphrase and keep it somewhere safe.

   ```sh
   flutter pub get --enforce-lockfile
   dart run tool/recover_vault.dart "/path/to/legacy-copy.pluto" "/path/to/private-output"
   ```

3. Success produces `pluto-recovery-*/Recovered.pluto`, a standalone encrypted export. Keep it and the original. Do not rename it over the installed `Vault.pluto`: legacy recovery exports are not portable backups and are not accepted by in-app import. Early unversioned payloads are preserved as-is, including unknown fields and number formatting, for explicit schema migration later. The command does not claim to recover unknown CBC configurations or previously overwritten data. If it cannot read the file, look for older copies or backups, never overwrite the source to try again.

## Security work still required

- Add password change, explicit legacy schema migration, optional Keychain/Keystore-backed unlock, and OS backup and snapshot controls. Assess memory handling, KDF latency and native storage and picker behavior on representative devices, including platform-specific directory durability if power-loss guarantees are needed.
- Clean up unused and overlapping dependencies after agreeing the primary architecture. Current vault libraries are `path_provider`, `cryptography`, and `encrypt` (legacy read only); the new recovery code reuses them. Riverpod/go_router, charts, and the platform secure-storage workflow remain unintegrated.

## Testing and next steps

- Milestone verification on Flutter 3.41.6 stable / Dart 3.11.4: `flutter analyze --no-pub` reported no issues; `flutter test --no-pub --coverage` passed all 57 tests. A terminal smoke test verified hidden password entry, no output on password mismatch, and a successful encrypted export with an unchanged synthetic source.
- Run `flutter analyze` and `flutter test` before advancing a milestone. Preservation tests use synthetic files only. A clean macOS debug build succeeded after removing the unused `flutter_secure_storage` dependency: CocoaPods had been querying the iOS `Flutter` pod through its shared Darwin podspec during macOS resolution. Native launch and mobile builds were not verified. Android SDK licenses were outstanding at audit time.
- Milestone 2 verification: `flutter analyze --no-pub` reported no issues; `flutter test --no-pub --coverage` passed all 68 tests. The suite exercises non-empty restart, tampering and wrong-password rejection, revision conflicts, stage failure, explicit previous-generation restore and v1 export compatibility. A macOS process smoke test killed a writer after it flushed the staged file; a competing writer was rejected, both existing generations stayed intact, and a later write succeeded.
- Milestone 3 verification: clean analysis, 74 passing tests, and a macOS debug build. Session and widget tests use synthetic stores; no installed vault was opened or changed.
- Milestone 4 verification: clean analysis, macOS debug build, and 83 passing tests, including exact-payload round trips, both local path guards, tamper rejection, cancellation/lock safety, and non-overwriting exports. The macOS build includes the user-selected file entitlement. Native picker and mobile device flows were not exercised.
- **2026-12-16 user-reported device smoke test:** The user exported an encrypted backup on macOS, AirDropped it to an iPhone, selected it in Files and imported it **without first creating an iPhone vault**. The user then reported that locking and unlocking the iPhone vault worked. This confirms the reported Mac → iPhone import/reopen path on those devices, not iPhone-originated export, Android behavior, tamper/failure handling on device, or automated device testing. No passphrase or vault file was collected.
- **2026-12-16 iOS build/debug notes:** `ios/Podfile` explicitly targets iOS 13 and disables unused `file_picker` photo/audio pods while retaining document support; `pod install` and an unsigned iPhone debug build succeeded. A signed device launch subsequently hit a `DartWorker` `EXC_BAD_ACCESS (code=50)` on Flutter 3.41.6, matching the documented Flutter physical-device debug/JIT issue. This is distinct from the successful user-reported import/lock/unlock and should not be treated as vault corruption; no SDK upgrade has been performed here.
- **Next milestone:** test native create, unlock, background-lock, iPhone-originated backup export, error paths, and Android access/backup on isolated installs; then start the investment ledger.
- After secure unlock and backup, build and test the portfolio/transaction ledger and holdings calculations, then stocks, funds, SIP/MIP, manual prices, analytics, watchlists, goals, and reports. Choose market data providers and chart licensing only when needed.
- Suggested milestone commit: `Authenticate vault envelopes and save primary vault atomically`.
