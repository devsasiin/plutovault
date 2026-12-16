# Pluto Vault

An offline-first investment tracker in development for macOS, iOS, and Android.

Run `flutter run -d macos` from this directory to try the development build.
The app lets you create, unlock, and lock a local encrypted vault. From the
unlocked dashboard, use **Export encrypted backup** to make a portable copy.
**Choose encrypted backup** is available only when both local vault paths are
empty. Keep the backup passphrase: Pluto Vault cannot reset it.

If a legacy or unreadable vault is detected, leave it in place and preserve an
original copy before attempting recovery. Do not delete the app container or
rename an export over a local vault.

See [development status and legacy vault recovery](DEVELOPMENT_STATUS.md) for
what works today, how to recover an old vault without changing it, and the next
storage milestone.
