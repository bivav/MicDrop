# Releasing

## Which number

`VERSION` is the number of every app. It doesn't change with every pull request, only when a batch of changes is worth a name:

- **0.3.0:** something new, or something that works differently.
- **0.2.1:** only faults were fixed.
- **1.0.0:** the first one meant for other people.

Between two versions, the commit at the end of Settings says [which build](../shared/features/settings.md#version) a phone has.
`git show 59a1c81` shows it. With a + it also had changes that weren't committed.

## Every release

Push no tag `v*` before [Once](#once-before-the-first-release) is done. Every one starts a release, and without the `release`
environment GitHub makes one itself that waits for nobody.

1. Change `VERSION`, say what is new in `CHANGELOG.md`, run `shared/generate` and, on a Mac with Android 15 and 16 emulators running, `./build.sh`. GitHub
   doesn't check the iPhone app or Android 16. Merge that to `master`.
2. Tag that commit and push the tag: `git tag v0.2.0 && git push origin v0.2.0`.
3. GitHub runs its checks, then waits for the owner to approve the `release` environment. It then signs the APK and
   publishes it as a pre-release, with its SHA-256 and a proof of which commit it was built from.

Anyone can check a download: `gh attestation verify MicDrop-0.2.0.apk --repo bivav/MicDrop`.

There is no download for the iPhone, because Apple doesn't allow one without a paid account.

## Once, before the first release

The signing key decides who can update the app. If it is lost, everyone has to uninstall MicDrop first, and loses their
History. If it leaks, somebody else can make an update that phones accept.

1. Make the key on the owner's Mac, with a long random password from a password manager:

   ```bash
   keytool -genkeypair -storetype PKCS12 -keystore ~/micdrop.p12 -alias micdrop -keyalg RSA -keysize 4096 -validity 20000 -dname "CN=MicDrop"
   ```

2. Keep the file and its password in the password manager.
3. On GitHub, under Settings > Environments, make `release`: the owner as required reviewer, and only tags `v*`. Add the
   secrets `KEYSTORE_BASE64` (`base64 -i ~/micdrop.p12 | pbcopy`) and `KEYSTORE_PASSWORD` there, not to the repository.
4. Put the certificate's fingerprint in `apps/android/certificate.sha256`, in lower case without colons:

   ```bash
   keytool -list -v -keystore ~/micdrop.p12 | sed -n 's/.*SHA256: //p' | tr -d ':' | tr A-F a-f
   ```

5. Delete `~/micdrop.p12` once the copy in the password manager has been opened successfully.
