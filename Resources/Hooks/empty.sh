#!/bin/zsh
# DragLingo hook: an empty start. It returns every text unchanged.
set -eu

# What DragLingo sends: {"version": 1, "from": "en", "to": "vi", "translate": ["…"], "screen": ["…"]}
input=$(cat)

# Put your own API, program or dictionary here.
# Print one translation for each item of "translate", in the same order.
jq '{translations: .translate}' <<< "$input"
