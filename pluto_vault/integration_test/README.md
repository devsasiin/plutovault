# Isolated device checks

`isolated_vault_test.dart` drives the Flutter UI against a unique temporary synthetic vault, with a fake backup destination. It does not use the installed vault path or native picker. The retry scenario taps the passphrase field after a failed operation: `integration_test` uses the platform IME, so `tester.enterText` alone can target a stale connection after the field was disabled and re-enabled. It also dismisses the keyboard before tapping a button the keyboard might cover.

`native_backup_picker_test.dart` invokes Android's **real** document picker and waits for a human or host automation to operate it. Run it only on a disposable Android emulator, after confirming its Downloads contains no files you need. It writes one synthetic encrypted `PlutoVault-backup.pluto` into Downloads; the temporary vaults are deleted by the test. The host must select **Save**, then select that backup on import. The separate cancellation test expects **Back** for both the save and open dialogs. Each test can be selected with `--plain-name` and is opt-in:

```sh
flutter test integration_test/native_backup_picker_test.dart -d <disposable-emulator-id> --no-pub --dart-define=PLUTO_NATIVE_PICKER_TEST=true --plain-name 'Android native picker export and import in isolation'
flutter test integration_test/native_backup_picker_test.dart -d <disposable-emulator-id> --no-pub --dart-define=PLUTO_NATIVE_PICKER_TEST=true --plain-name 'Android native picker cancellation leaves files untouched'
```

Never run on a physical device or the user's existing emulator without explicitly arranging an isolated environment. Do not print a real passphrase, read an installed vault, or clear its app container. The picker tests use synthetic data but exercise only the picker and storage API, **not** the in-app picker UI, physical-device behavior or actual OS backgrounding.
