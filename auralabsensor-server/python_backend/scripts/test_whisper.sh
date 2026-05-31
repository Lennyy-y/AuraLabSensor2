#!/usr/bin/env bash
# Generates real speech audio (macOS native: say + afconvert), base64-encodes it,
# and POSTs it to the running backend's /query endpoint to exercise the Whisper STT path.
#
# Usage:
#   1. In one terminal:  cd python_backend && source .venv/bin/activate && uvicorn app.main:app --port 8000 --reload
#   2. In another:       ./scripts/test_whisper.sh
#
# Override the spoken phrase / component:
#   PHRASE="what does this ethernet port do" COMPONENT_ID=ETHERNET ./scripts/test_whisper.sh
set -euo pipefail

PHRASE="${PHRASE:-what does this USB data pin do}"
COMPONENT_ID="${COMPONENT_ID:-USB_DP}"
HOST="${HOST:-http://127.0.0.1:8000}"

TMPDIR_AUDIO="$(mktemp -d)"
AIFF="$TMPDIR_AUDIO/q.aiff"
WAV="$TMPDIR_AUDIO/q.wav"
trap 'rm -rf "$TMPDIR_AUDIO"' EXIT

echo "Speaking: \"$PHRASE\""
say -o "$AIFF" "$PHRASE"
# Convert to the format the backend requires: WAV, 16 kHz, mono, signed 16-bit PCM
afconvert -f WAVE -d LEI16@16000 -c 1 "$AIFF" "$WAV"

B64="$(base64 < "$WAV" | tr -d '\n')"

echo "Posting audio (${#B64} base64 chars) to $HOST/query ..."
curl -s -X POST "$HOST/query" \
  -H "Content-Type: application/json" \
  -d "{
    \"request_id\": \"whisper-test-1\",
    \"component_id\": \"$COMPONENT_ID\",
    \"audio_data_base64\": \"$B64\"
  }" | python3 -m json.tool
