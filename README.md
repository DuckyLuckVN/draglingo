# EzTranslate

macOS menu bar app: press **⌥⇧T**, drag over any text on screen, read the translation.
English ↔ Vietnamese, direction auto-detected. Free, offline, no API key: text
recognition and translation both run on your Mac.

## Requirements

- macOS 26+, Xcode (to build)
- English and Vietnamese in System Settings → General → Language & Region → Translation Languages

## Build and run

```sh
./scripts/build-app.sh
open build/EzTranslate.app
```

The first time you press ⌥⇧T, macOS asks for **Screen Recording** permission. Turn it
on, then quit and reopen the app.

### Signing

macOS ties that permission to the app's signature. `build-app.sh` signs with a self-signed
code signing certificate named `EzTranslate Local Signing` if your login keychain has one,
so the permission survives rebuilds. To create one: Keychain Access → Certificate Assistant →
Create a Certificate, type "Code Signing".

Without it the app is ad-hoc signed and every rebuild loses the permission. If the switch is
on but the app still asks, quit it, run `tccutil reset ScreenCapture local.eztranslate`, and
allow it again.

## Use

Press **⌥⇧T** (or menu bar icon → Translate Area) and drag over some text. `Esc` cancels.

- **In place** (default): the translation is painted over the original text.
- **As text**: a card with the full text, easier for selecting across paragraphs.

In both views:

- **Original | Translated** switches sides; `Space` does the same.
- The text is real text: drag or double-click to select, right-click for Look Up, Share and
  more. In place, a selection stays within one paragraph, and the original side is a picture.
- `⌘C` copies the selection, or everything on the side being shown when nothing is selected.

`Esc` or a click outside closes it.

## Settings

Menu bar icon → Settings… (`⌘,`):

- **Launch at login** (off by default)
- **Shortcut**: click, then press new keys; `Esc` cancels
- **Translate**: detect the language, or always translate to Vietnamese or English
- **Open results**: in the last used view, in place, or as text
- **Copy translation automatically** (off by default)
- Status of the Screen Recording permission and the translation languages

## Develop

`swift test` runs the tests (needs both translation languages installed).

- `Sources/EzTranslateCore`: text recognition, line joining, language detection, translation, in-place layout and colors
- `Sources/EzTranslate`: shortcut, area selection, in-place and text views, settings
- To change the translation engine, edit `Sources/EzTranslateCore/Translator.swift`
- `swift scripts/make-icon.swift` regenerates the app icon
