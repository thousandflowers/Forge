# Notarization

Forge is ad-hoc signed and not notarized, which is why macOS stops its first
launch. Everything needed to change that is in the repository and switched
off. It turns on by itself when the secrets below exist.

## What you need

1. An Apple Developer Program membership (99 USD a year).
2. A **Developer ID Application** certificate, made in Xcode (Settings,
   Accounts, Manage Certificates) or at developer.apple.com.
3. An app-specific password for your Apple ID, from account.apple.com,
   Sign-In and Security.

## On GitHub

Export the certificate with its private key from Keychain Access as a `.p12`,
then add five secrets to the repository (Settings, Secrets and variables,
Actions):

| Secret | What it is |
| --- | --- |
| `DEVELOPER_ID_P12` | The `.p12`, as `base64 -i DeveloperID.p12` prints it |
| `DEVELOPER_ID_P12_PASSWORD` | The password you gave the export |
| `NOTARY_APPLE_ID` | Your Apple ID's email |
| `NOTARY_TEAM_ID` | The ten characters of your team, from developer.apple.com, Membership |
| `NOTARY_PASSWORD` | The app-specific password |

The next tag pushed is signed with the hardened runtime, notarized, and
stapled. Nothing else changes: with `DEVELOPER_ID_P12` missing, the release
workflow skips those steps and builds what it builds today.

## On your Mac

```bash
export CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
export NOTARY_APPLE_ID="you@example.com" NOTARY_TEAM_ID="TEAMID" NOTARY_PASSWORD="abcd-efgh-ijkl-mnop"
./Scripts/build_app.sh && ./Scripts/make_dmg.sh && ./Scripts/notarize.sh
```

`Scripts/notarize.sh` ends by asking Gatekeeper about the result, so a
disk image it accepts is one a stranger's Mac will open.

## Afterwards

- Take the "First launch" section out of the README and the site, and
  `Resources/dmg/Open Me First.txt` out of the disk image (and its line in
  `Scripts/make_dmg.sh`, `Scripts/dmg_layout.sh` and the release workflow's
  check).
- Take the caveat out of `Casks/forge.rb`.

## Not checked yet

None of this has run against Apple's notary: there is no Developer ID to run
it with. The first signed release is the test. What is most likely to need a
second look is the hardened runtime: Forge asks for no entitlements, and if
something it does turns out to need one (speech recognition has not, on an
ad-hoc build), `Scripts/build_app.sh` is where `--entitlements` goes.
