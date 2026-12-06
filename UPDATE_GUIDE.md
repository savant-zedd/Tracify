# Tracify in-app updates (GitHub Releases)

## One-time setup
1. Open `lib/update/update_config.dart` and set `owner` to your GitHub username
   (and `repo` if the repository isn't named `Tracify`). Or build with
   `--dart-define=TRACIFY_GH_OWNER=yourname --dart-define=TRACIFY_GH_REPO=Tracify`.
   Until an owner is set the updater does nothing, and the app works as before.
2. The repository must be public.

## Publishing an update
1. In `pubspec.yaml` raise the version AND the build number, e.g. `version: 1.2.0+3`
   (the number after `+` is Android's versionCode and must always go up).
2. `flutter build apk --release`
3. On GitHub: Releases > Draft a new release.
   - Tag: `v1.2.0+3` (same as pubspec). Tracify reads the build number from the part after `+`.
     No `+N` in the tag? Add a line `versionCode: 3` to the notes, or Tracify falls back to comparing 1.2.0 with the installed version name.
   - Attach `build/app/outputs/flutter-apk/app-release.apk` (rename it, e.g. `Tracify-1.2.0.apk`).
   - Write the notes in Markdown. Bullets (`- fixed ...`) become the "What's New" list; the first plain sentence becomes the short description.
   - Click **Publish release** (drafts and pre-releases are ignored).
4. Checksum (recommended): GitHub adds a SHA-256 to every uploaded asset automatically and Tracify uses it.
   You can also add a line `SHA-256: <64 hex characters>` to the notes, or upload `Tracify-1.2.0.apk.sha256`.
   PowerShell: `Get-FileHash .\Tracify-1.2.0.apk -Algorithm SHA256`

## Signing: read this before the first release
Android only installs an update if it is signed with the SAME key as the installed app.
Right now `android/app/build.gradle.kts` signs release builds with the *debug* key
(`signingConfig = signingConfigs.getByName("debug")`). That key lives on your PC
(`C:\Users\<you>\.android\debug.keystore`). Updates built on that same PC keep working;
a build made on another PC or by GitHub Actions will be rejected by Android.
- Back up `debug.keystore` now, or
- create a proper release keystore and switch the signing config. That is a one-time change:
  phones that have the debug-signed app must uninstall and reinstall once (data is lost unless backed up with Settings > Backup).

## What the user sees
- At app start (at most every 6 hours, only online, never while a focus session is running, only on Home)
  a centered modal appears if a newer build exists. "Maybe Later" hides that release until a newer one is published.
- Settings > Check for updates re-checks any time and shows the same modal.
- Download progress, checksum verification, then Android's own installer asks for confirmation.
  The first time, Android asks to allow Tracify to "install unknown apps".
