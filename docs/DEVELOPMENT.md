# Development

## Requirements to build

- macOS 26+, Xcode (to build)
- English and Vietnamese in System Settings → General → Language & Region → Translation Languages

## Build and run

```sh
./scripts/build-app.sh
open build/DragLingo.app
```

The first time you press ⌥⇧T, macOS asks for **Screen Recording** permission. Turn it
on, then quit and reopen the app.

### Signing

macOS ties that permission to the app's signature. `build-app.sh` signs with a self-signed
code signing certificate named `EzTranslate Local Signing` if your login keychain has one,
so the permission survives rebuilds. To create one: Keychain Access → Certificate Assistant →
Create a Certificate, type "Code Signing".

Without it the app is ad-hoc signed and every rebuild loses the permission. If the switch is
on but the app still asks, quit it, run `tccutil reset ScreenCapture io.github.duckyluckvn.draglingo`, and
allow it again.

## Release

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist` and push.
2. On GitHub: **Actions → Release → Run workflow**. Pushing a matching tag (`v0.12.0`) works too.

Releases are signed with a self-signed certificate named `DragLingo Release`, kept only in the
repository secrets `SIGNING_CERTIFICATE` (base64 p12) and `SIGNING_PASSWORD`. If it is replaced, users
must allow Screen Recording again once.

GitHub builds the DMG and publishes it on the Releases page. `./scripts/make-dmg.sh` makes the same
file locally in `build/`.

## Develop

`swift test` runs the tests (needs both translation languages installed).

- `Sources/DragLingoCore`: text recognition, line joining, language detection, translation, in-place layout and colors
- `Sources/DragLingo`: shortcut, area selection, in-place and text views, settings
- `Translator.swift` picks the engine; `AIService.swift` lists the services and `ChatTranslator.swift` talks to all but Gemini; `ScriptTranslator.swift` runs hooks (format and examples in `Resources/Hooks`); `Glossary.swift` lists the app labels; `PictureText.swift` handles text over games and photos; `UpdateInstaller.swift` replaces the app with a release signed by the same certificate, so changing the certificate means everyone updates by hand once
- `swift scripts/make-icon.swift` regenerates the app icon, menu bar icon and logo
