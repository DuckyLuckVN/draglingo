# Guide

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
- The toolbar names the translator that was used.
- Drag the toolbar, or any spot without text, to move the result.
- **Pin** (or `P`) keeps it on screen, above other windows, while you translate more. Pin as many
  as you like. In place, the toolbar hides until the pointer is over the result. A pin stays at
  its place on the screen, so it does not follow scrolling. Pins come back after quitting,
  restarting or updating, until you remove them.
- **Minimize** (or `M`) hides a result and keeps it pinned.

Pinned results are listed at the right edge of the drag screen. Hover to preview one, click to
bring it back where it was, or start dragging anywhere else to translate.

`Esc`, ✕ or a click outside closes a result. A pin is only removed by ✕, by unpinning it, or by
**Remove All**; `Esc` minimizes it.

Pins are private files on this Mac, in `~/Library/Application Support/DragLingo/Pins`, and hold the
picture and its text. macOS keeps them when you delete the app, so remove your pins first, or delete
the `DragLingo` folder there. That folder also holds your translator keys.

## Welcome guide

It opens the first time, in English or Vietnamese. Open it again with menu bar icon → **How to Use**.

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
- **Tell me about new versions** (on by default): asks GitHub once a day for the latest version number
  and shows a message once for each new version. It sends nothing about you or your text. Turn it off
  here or in the message itself; then GitHub is not asked at all.

## Update

Menu bar icon → **Check for Updates…**, then click **Update**. The same button is in Settings and in the
message about a new version. DragLingo downloads it, checks that
it has the same certificate, replaces itself and reopens, and shows each step. You can cancel while it downloads. Settings, keys and pins stay. If anything fails, the old version stays.

**Install them automatically** (off by default) does this without asking, when nothing is open.

By hand: quit DragLingo, download the new version, drag it to Applications and choose **Replace**.

### Games, videos and photos

Over a picture, the original text is softly blurred away and the translation gets an outline, so no
plain boxes cover the scene. The text is also read several times to catch mistakes. Some pixel fonts
are still misread; selecting just the text helps.

### Translators

| | Where the text goes | Notes |
|---|---|---|
| Apple Translate (default) | stays on your Mac | steady, sometimes literal |
| Apple Intelligence | stays on your Mac | often more natural, may change details; must be on in System Settings |
| Ollama, LM Studio (Beta) | stays on your Mac | free; you install the app and a model |
| Google Gemini | sent to Google | your own free key |
| OpenAI (Beta) | sent to OpenAI | your own key, paid by use |
| DeepSeek (Beta) | sent to DeepSeek, which may train on it | your own key, paid by use |
| OpenRouter (Beta) | sent to OpenRouter and the company running the model | your own key, paid by use |
| Custom (Beta) | sent to the address you enter | any service that works like OpenAI's |
| My script (Beta) | wherever your script sends it | an API, a program or anything else |

Only the text is sent, never the picture. **Beta** means nobody has tried it with a real account or
model yet; please report problems.

Common app labels (Save, Log out…) come from a built-in list first. If the chosen translator
fails, Apple Translate is used and the result shows a warning icon.

**Setting one up:** choose it in Settings, paste your key (Ollama and LM Studio need none) and click
**Check & Use**. It switches only once the service has answered. A fast model is chosen for you; change
it under **Model**. Ollama models that run on Ollama's servers are not listed.

**My script (hook):** connects anything else that translates: a web or company API, a program on your
Mac, or an AI such as Claude Code with your own plan. Choose **My script** and start from an example;
[the hook guide](../Resources/Hooks/HOOK.md) explains the format. A script can do anything
your Mac account can, so only use one you trust. DragLingo won't run it after it changes until you
approve it again.

**Your keys** are saved in `~/Library/Application Support/DragLingo/`, one file per service, never in
this project or the app. Only your Mac account can open them, but other programs you run can read them.
To prevent that, turn on **Ask for Touch ID or password**: the key is then encrypted by the Mac's Secure
Enclave and unlocked once each time the app is opened.

**Gemini's free tier:** Google may use the text to improve its products and people may read it, so
don't use it for private or work text. Without billing set up, going over the limit gives an error,
not a charge.

## Screen Recording keeps asking

After an update macOS may ask again. If the switch is already on but the app still asks, remove
DragLingo from the Screen Recording list and add it back.
