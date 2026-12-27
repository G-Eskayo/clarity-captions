# Signing the Android app for Google Play (#437)

Google Play uses two keys. **Play App Signing** keeps the key that signs what phones install; Google holds it and you
never see it. You keep only the **upload key**, which proves an upload came from you. If the upload key is lost or
leaked, Google can reset it (support form, a day or two). The app-signing key can't be lost because Google keeps it.

Nothing about either key goes in the repo: no keystore, no password, no `keystore.properties`. The build reads four
environment variables and refuses a release build without them.

## 1. Make the upload key (once, on the Mac mini)

```sh
mkdir -p ~/Keys/seal-speak-android && chmod 700 ~/Keys/seal-speak-android
keytool -genkeypair -v -keystore ~/Keys/seal-speak-android/upload.jks -alias upload \
  -keyalg RSA -keysize 4096 -validity 10000 -storetype PKCS12 \
  -dname "CN=Seal Speak upload key"
chmod 600 ~/Keys/seal-speak-android/upload.jks
```

`keytool` asks for a password twice. Choose a long one and keep it in the login keychain:

```sh
security add-generic-password -a seal-speak-android -s seal-upload-key -w   # it asks for the password
```

**Back it up.** Copy `upload.jks` to the encrypted backup you already keep, and the password to your password manager.
Keep it off iCloud Drive and out of `~/Documents` (both sync to the laptop).

Why there: `~/Keys` is outside every repo and outside the synced folders, so no commit, no sync, and no helper's
worktree can pick it up.

## 2. Build a signed bundle

```sh
cd android && source env.sh
export SEAL_UPLOAD_KEYSTORE=~/Keys/seal-speak-android/upload.jks
export SEAL_UPLOAD_KEY_ALIAS=upload
export SEAL_UPLOAD_STORE_PASSWORD="$(security find-generic-password -a seal-speak-android -s seal-upload-key -w)"
./gradlew bundleRelease -Pseal.versionCode=2
# → app/build/outputs/bundle/release/app-release.aab
```

`SEAL_UPLOAD_KEY_PASSWORD` defaults to the store password (PKCS12 keys use one password for both).

**Version codes:** every upload needs a higher `-Pseal.versionCode` than the last one, even for internal testing. Play
refuses a repeat. The version name follows it: `1.1.0-android.<code>`.

## 3. Turn on Play App Signing (once, when the developer account exists)

1. Play Console → **Create app** → Seal Speak, app, paid.
2. **Test and release → Setup → App signing:** pick **Use Google-generated key**. That's the default, and right for us.
3. Upload the first `app-release.aab` to **Internal testing**. Play reads the upload key's certificate from it and keeps
   it as the upload key from then on.
4. Write down the SHA-256 of both certificates from the App signing page, and add them to the owner notes.

The package name `com.gileskayo.captions` can't be changed after this first upload. It is the iPhone app's bundle id.

## 4. If the upload key is lost or leaked

Play Console → **App signing → Request upload key reset**. Make a new key with step 1, export its certificate
(`keytool -export -rfc -keystore upload.jks -alias upload -file upload_certificate.pem`), and attach that file to the
request. Phones notice nothing because the app-signing key stays the same.

## What MARVIN did and didn't do

- The local tests (#437) used a **throwaway key** at `/Volumes/MARVIN-Cold/build-cache/android-437/keys/throwaway-upload.jks`,
  outside the repo (its random password beside it, both readable by this user only, valid 30 days). It must never be
  uploaded: Play would then treat it as the real upload key.
- No Google account, no Play Console app, no upload. All of that is the owner's to do.
