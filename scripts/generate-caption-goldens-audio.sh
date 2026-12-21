#!/bin/bash
set -e

# Generate deterministic speech fixtures for caption engine golden testing.
# Requires macOS say command. Run once to commit the fixtures; tests read the committed files.

OUTPUT_DIR="fixtures/golden/captions/audio"
mkdir -p "$OUTPUT_DIR"

# Hebrew speech with voice Carmit (built-in on macOS, the voice the app will use for Hebrew captions)
/usr/bin/say \
  -v Carmit \
  --data-format=LEF32@16000 \
  -o "$OUTPUT_DIR/zipformer-he-speech.wav" \
  "שלום עולם. זהו בדיקה עבור מנוע ההכרה בדיבור שלנו. תמיד טוב לבדוק עם טקסט בעברית כדי לוודא שהכל עובד כמו שצריך."

# English speech with voice Samantha (Parakeet model language, common on macOS)
/usr/bin/say \
  -v Samantha \
  --data-format=LEF32@16000 \
  -o "$OUTPUT_DIR/parakeet-en-speech.wav" \
  "The quick brown fox jumps over the lazy dog. Now is the time for all good people to come to the aid of their country. How much wood would a woodchuck chuck if a woodchuck could chuck wood."

echo "Generated caption fixtures:"
ls -lh "$OUTPUT_DIR"/
