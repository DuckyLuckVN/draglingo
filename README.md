<img src="Resources/Logo.png" width="128" alt="">

# DragLingo

**Drag over any text. See it translated.**

![Press the shortcut, drag over text, and the translation replaces it](Resources/Demo.gif)

- **Free.** No account.
- **Private.** Works offline, on your Mac, unless you turn on Google Gemini.
- **English ↔ Vietnamese**, detected for you.

## Install

Needs a Mac with an Apple chip and macOS 26 or newer.

1. Download the DMG from the [latest release](https://github.com/DuckyLuckVN/draglingo/releases/latest), open it, and drag DragLingo to Applications.
2. Open it. macOS blocks it the first time, because the app is not registered with Apple: go to
   System Settings → Privacy & Security and click **Open Anyway**.
3. Press **⌥⇧T**, allow **Screen Recording**, then quit and reopen the app.

After an update macOS may ask for Screen Recording again. If the switch is already on but the app
still asks, remove DragLingo from that list and add it back.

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

## Use

Press **⌥⇧T** (or menu bar icon → Translate Area) and drag over some text.
A hint follows the pointer until you start. `Esc` or a right-click cancels.

- **In place** (default): the translation is painted over the original text, matching its
  color, size, bold, italic and alignment. Style is judged per paragraph, not per word.
- **As text**: a card with the full text, easier for selecting across paragraphs.

In both views:

- **Original | Translated** switches sides; `Space` does the same.
- The text is real text: drag or double-click to select, right-click for Look Up, Share and
  more. In place, a selection stays within one paragraph, and the original side is a picture.
- `⌘C` copies the selection, or everything on the side being shown when nothing is selected.
- **Copy image** (or `⇧⌘C`) copies the selected area as a picture, original or translated,
  whichever side is shown.
- Drag the toolbar, or any spot without text, to move the result.
- **Pin** (or `P`) keeps it on screen, above other windows, while you translate more. Pin as many
  as you like. In place, the toolbar hides until the pointer is over the result. A pin stays at
  its place on the screen, so it does not follow scrolling, and pins are gone when the app quits.

- **Minimize** (or `M`) hides a result and keeps it pinned.

Pinned results are listed at the right edge of the drag screen. Hover to preview one, click to
bring it back where it was, or start dragging anywhere else to translate.

`Esc` or ✕ closes the result, and so does a click outside unless it is pinned. Menu bar icon →
Close All Pinned clears them all.

## Settings

Menu bar icon → Settings… (`⌘,`):

- **Launch at login** (off by default)
- **Shortcut**: click, then press new keys; `Esc` cancels
- **Translator**: see below
- **Translate**: detect the language, or always translate to Vietnamese or English
- **Open results**: in the last used view, in place, or as text
- **Toolbar position**: above or below the selected area, at the left, center or right. It uses the
  other side when there is no room.
- **Copy translation automatically** (off by default)
- Status of the Screen Recording permission and the translation languages

### Translators

| | Where the text goes | Notes |
|---|---|---|
| Apple Translate (default) | stays on your Mac | steady, sometimes literal |
| Apple Intelligence | stays on your Mac | often more natural, may change details; must be on in System Settings |
| Google Gemini | captured text is sent to Google, never the picture | needs internet and your own key |

Common app labels (Save, Log out…) come from a built-in list first. If the chosen translator
fails, Apple Translate is used and the result shows a warning icon.

**Gemini key:** choosing Google Gemini asks for your own key from <https://aistudio.google.com/apikey>
and switches only once Google accepts it. The key is saved in
`~/Library/Application Support/DragLingo/gemini-key.json`, never in this project or the app. Only
your Mac account can open that file, but other programs you run can read it. To prevent that, turn on
**Ask for Touch ID or password**: the key is then encrypted by the Mac's Secure Enclave and unlocked
once each time the app is opened. Settings also shows the key's last four characters, with Check,
Replace and Delete.

On the free tier Google may use the text to improve its
products and human reviewers may read it, so don't use it for private or work text. Without
billing set up, going over the free limit gives an error, not a charge.

## Release

1. Raise `CFBundleShortVersionString` in `Resources/Info.plist` and push.
2. On GitHub: **Actions → Release → Run workflow**. Pushing a matching tag (`v0.12.0`) works too.

GitHub builds the DMG and publishes it on the Releases page. `./scripts/make-dmg.sh` makes the same
file locally in `build/`.

## Develop

`swift test` runs the tests (needs both translation languages installed).

- `Sources/DragLingoCore`: text recognition, line joining, language detection, translation, in-place layout and colors
- `Sources/DragLingo`: shortcut, area selection, in-place and text views, settings
- `Translator.swift` picks the engine; each engine has its own file; `Glossary.swift` lists the app labels
- `swift scripts/make-icon.swift` regenerates the app icon, menu bar icon and logo

## License

[MIT](LICENSE)
