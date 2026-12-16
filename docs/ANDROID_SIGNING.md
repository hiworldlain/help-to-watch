# Android Release Signing

Android only installs an update over an existing app when both APKs are signed
with the **same key**. The release workflow therefore signs every APK with one
persistent keystore that is stored in GitHub secrets. Never regenerate it: if
the keystore is lost, every user has to uninstall and reinstall the app.

## 1. Create the keystore (once)

Run this on your own computer (needs a JDK, which includes `keytool`):

```bash
keytool -genkeypair -v \
  -keystore helptowatch-release.jks \
  -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias helptowatch
```

`keytool` asks for a password and your name details. With PKCS12 the key
password is the same as the store password.

**Back up `helptowatch-release.jks` and its password somewhere safe** (for
example a password manager). Do not commit it; `*.jks` is already in
`.gitignore`.

## 2. Add the repository secrets

In GitHub open **Settings → Secrets and variables → Actions → New repository
secret** and add these four secrets:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | The keystore file, base64-encoded (see below) |
| `ANDROID_KEYSTORE_PASSWORD` | The keystore password |
| `ANDROID_KEY_ALIAS` | `helptowatch` (or the alias you chose) |
| `ANDROID_KEY_PASSWORD` | The key password (same as the keystore password for PKCS12) |

Get the base64 value as a single line:

```bash
# macOS
base64 -i helptowatch-release.jks | tr -d '\n' | pbcopy
# Linux
base64 -w 0 helptowatch-release.jks
# Windows (PowerShell)
[Convert]::ToBase64String([IO.File]::ReadAllBytes("helptowatch-release.jks")) | Set-Clipboard
```

Or with the GitHub CLI:

```bash
base64 -w 0 helptowatch-release.jks | gh secret set ANDROID_KEYSTORE_BASE64
gh secret set ANDROID_KEYSTORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS --body helptowatch
gh secret set ANDROID_KEY_PASSWORD
```

## 3. Release

Push a `v*` tag or run the **Release** workflow by hand. The Android job stops
with a clear error if any of the four secrets is missing or the passwords do
not match the keystore.

## Note for existing installs

Releases made before this change were each signed with a throwaway key, so a
phone that has one of those builds must uninstall it once before installing the
first build signed with the persistent key. Every update after that installs
normally.
