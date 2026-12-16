# Pluto Vault — project guide for coding agents

## Where to start

- Flutter app and commands live in `pluto_vault/`. Read `pluto_vault/README.md` and `pluto_vault/DEVELOPMENT_STATUS.md` before planning work. The latter is the milestone log and records what has actually been verified; this file is the short, persistent orientation, not a replacement for it.
- Check `git status` before editing. Much of the current implementation is uncommitted; treat existing changes and unfamiliar files as user work. Do not revert, delete, commit, or push them without an explicit request.
- Treat completed milestones as stable baselines: do not revisit or change their behavior just to tidy up later work. If a bug, security issue, compatibility need, or explicit requirement makes a change necessary, keep it scoped, add regression coverage, and record why the completed behavior changed and what was reverified. Do not silently rewrite or erase the historical milestone record.
- Keep a detailed record for each milestone in `DEVELOPMENT_STATUS.md`: scope and decisions, implemented behavior and key files, preservation/security invariants, tests and platform/device evidence, known limitations, completion status/date, and next steps. Distinguish proposed work from verified completion and user-reported observations from automated tests. Append dated corrections or follow-ups instead of retroactively claiming the old milestone covered them.
- After a verified milestone or a user-reported device test, update `DEVELOPMENT_STATUS.md` with the date, platform, what was observed versus inferred, remaining gaps, and next step. Update this guide only when enduring architecture or safety rules change. Do not claim automated or device verification that was not performed.

## Product and architecture

- Offline-first, privacy-first investment tracker for macOS, iOS, and Android. No mandatory account, cloud, or backend. Early investment scope is INR-based; future ledger math must be decimal-safe and derived from transactions.
- Primary vault: `Vault.pluto` in the app's Documents directory, with `Vault.pluto.previous` as the explicitly recoverable prior generation. Storage code is under `pluto_vault/lib/core/storage/`; envelope/KDF/crypto policy under `lib/core/security/`; separately versioned payload schema under `lib/data/models/`.
- New primary files use authenticated envelope v2, AES-256-GCM with Argon2id and an independently versioned payload. Legacy formats and recovery exports are distinct from portable backups. Creation passphrases must be 15–128 characters; rejected input gets visible red feedback and remains obscured for correction. Clear inputs on accepted submission, lock, or backgrounding.
- `lib/features/vault/vault_session.dart` owns access state and locking; `vault_gate.dart` handles create, unlock, import, export and blocked-file UI. The dashboard and portfolio subtree exists only while unlocked. `lib/core/theme/vault_theme.dart` holds the supplied five-blue palette (`#003366`, `#00509E`, `#007ACC`, `#66A3FF`, `#CCE0FF`); error text is red.

## Non-negotiable data safety

- Never overwrite, delete, rename over, silently fall back from, or automatically migrate an existing/legacy/unreadable vault. A damaged primary must not silently open an older generation. Previous-generation restore is explicit and only into a missing primary path.
- Portable backup export reauthenticates, re-encrypts and verifies a separate file; import is explicit, authenticates the backup, and is allowed only when *both* local vault generations are absent. Import does not merge, replace, or alter its source. Legacy recovery exports cannot be imported as portable backups.
- Do not read or manipulate the user's installed/archived vault or backup to test code. Use synthetic fixtures in temporary isolated locations. Never print, log, commit, or request a real passphrase, plaintext vault, or backup. Do not uninstall the app or clear its container as a troubleshooting shortcut.

## Workflow and verification

- Keep changes consistent with surrounding Flutter/Dart code. For relevant changes run `dart format`, `flutter analyze --no-pub`, and the full `flutter test --no-pub` suite from `pluto_vault/`; test crypto/storage preservation and UI safety with synthetic fixtures. Build for the affected platform where practical, and distinguish a build from a device launch.
- macOS backup export creates a unique `pluto-backup-*` folder. On iOS the document picker handles import/export; the iOS Podfile disables unused photo/audio picker pods while retaining document support.
- On 2026-12-16 the user reported a successful **Mac export → AirDrop → iPhone Files import**, without first creating an iPhone vault, followed by working lock/unlock. This is a user-observed device smoke test, not proof of all failure cases or Android behavior. The older Flutter 3.41.6 SDK also showed a known physical-iPhone debug `DartWorker` crash; consult the milestone log before diagnosing or upgrading tooling.
