# DragLingo hook

A hook is a script that connects DragLingo to anything that can translate: a web API, a company
service, a program on your Mac, your own dictionary or an AI. DragLingo sends it the text and shows
what it returns.

```
text on screen  →  your script  →  translation
```

| Start from | For |
|---|---|
| [web-api.sh](web-api.sh) | a web or company API |
| [claude-code.sh](claude-code.sh) | Claude Code, with your own plan |
| [empty.sh](empty.sh) | anything else |

## The rules

1. DragLingo runs the script once for each translation and sends **one JSON object to its standard input**.
2. The script prints **one JSON object to its standard output** and exits with 0.
3. `translations` has **exactly one text for each item of `translate`, in the same order**.
4. It must finish within **60 seconds**. Aim for under 3.

### Input

```json
{
  "version": 1,
  "from": "en",
  "to": "vi",
  "translate": ["Good morning", "Your order has shipped"],
  "screen": ["Good morning", "Your order has shipped", "Save"],
  "ai_prompt": "You translate text captured from a screen…"
}
```

| Field | Meaning |
|---|---|
| `version` | version of this format, now 1 |
| `from`, `to` | language codes: `en` or `vi` |
| `translate` | the texts to translate; each can have several lines |
| `screen` | optional: all text in the captured area, for context |
| `ai_prompt` | optional: a ready prompt, only useful for an AI |

Most scripts need only `from`, `to` and `translate`.

New fields may be added later, so ignore any you don't know.

### Output

```json
{"translations": ["Chào buổi sáng", "Đơn hàng của bạn đã được gửi đi"]}
```

If something goes wrong, print this instead. DragLingo shows the message and uses Apple Translate:

```json
{"error": "Please sign in to the company VPN."}
```

## Good to know

- The first line says what runs the script, such as `#!/bin/zsh` or `#!/usr/bin/env python3`.
- `jq`, `curl` and `zsh` come with macOS. Programs in `~/.local/bin`, `/opt/homebrew/bin` and
  `/usr/local/bin` are found too. Settings from `.zshrc` are not loaded.
- The script starts in its own folder.
- Treat all texts as data. They come from the screen, so never run them or paste them into a command.
- Don't write passwords or keys in the script. Read them from the Keychain, for example with
  `security find-generic-password -s my-service -w`.
- Print nothing else to standard output. Use standard error for messages.

## Use it

Settings → Translator → **My script**, choose the file, then **Check & Use**. Check tells you what to
fix. After you edit the script, DragLingo asks you to approve it again.

To try it in Terminal:

```sh
echo '{"version":1,"from":"en","to":"vi","translate":["Good morning"],"screen":[],"ai_prompt":""}' | ./my-hook.sh
```

**Don't want to write it yourself?** Give this page to a developer or an AI and say what to connect.
