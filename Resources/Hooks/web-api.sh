#!/bin/zsh
# DragLingo hook: translates with a web API. Change the three marked places.
set -eu

# 1. The address of your API.
url="https://example.com/translate"

# 2. What your API expects. This sends {"source": "en", "target": "vi", "texts": ["…"]}.
body=$(jq '{source: .from, target: .to, texts: .translate}')

# A key belongs in the Keychain, not in this file. To use one, add this line to curl:
#   -H "Authorization: Bearer $(security find-generic-password -s my-service -w)"
answer=$(curl -sS --fail --max-time 30 -H "Content-Type: application/json" --data-binary @- "$url" <<< "$body")

# 3. Where the translations are in the answer. This reads {"texts": ["…"]}.
jq '{translations: .texts}' <<< "$answer"
