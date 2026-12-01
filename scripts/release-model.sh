#!/bin/bash
# Release a speech model variant as a GitHub pre-release asset, zipped with SHA256 verification.
# Used for Parakeet Ultra (ultra-pal6) and Hebrew Zipformer (he-zipformer-pal4) model releases.
#
#   scripts/release-model.sh VARIANT              fetch, zip, verify, print the zip path
#   scripts/release-model.sh VARIANT --publish    also create a GitHub pre-release
#
# VARIANT: one of ultra-pal6 (Parakeet Ultra, 6-bit) or he-zipformer-pal4 (Hebrew Zipformer, 4-bit)
# Fetches the model folder from the cold store (via marvin-cold ensure), verifies its SHA256
# against scripts/models/$VARIANT.sha256, zips it with the name expected by fetch-asr-models.sh,
# and optionally publishes it to GitHub as a pre-release (not the latest).
#
# Needs: marvin-cold on PATH (and cold-store access), gh CLI (defaults to ~/.agents/bin/gh),
# and an Internet connection for gh. The manifest must exist in scripts/models/$VARIANT.sha256.
#
# Environment:
#   GH         Path to gh CLI (default: $HOME/.agents/bin/gh)
#   OUT        Output directory for the zip (default: $TMPDIR/seal-model-release-$VARIANT)
#
set -euo pipefail

VARIANT="${1:?usage: scripts/release-model.sh VARIANT [--publish]}"
PUBLISH="${2:-}"

case "$VARIANT" in
    ultra-pal6) NAME="ParakeetUltra" ;;
    he-zipformer-pal4) NAME="HebrewZipformer" ;;
    *) echo "release-model: VARIANT must be ultra-pal6 or he-zipformer-pal4" >&2; exit 2 ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MANIFEST="$ROOT/scripts/models/$VARIANT.sha256"
OUT="${OUT:-${TMPDIR:-/tmp}/seal-model-release-$VARIANT}"
REPO="G-Eskayo/clarity-captions"
GH="${GH:-$HOME/.agents/bin/gh}"

fail() { echo "release-model: $*" >&2; exit 1; }

# Preflight: manifest exists, cold store is reachable.
[ -f "$MANIFEST" ] || fail "manifest not found: $MANIFEST"
command -v marvin-cold >/dev/null || fail "marvin-cold not on PATH"

echo "fetching $NAME ($VARIANT) from cold store..."
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/seal-model-stage.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

# Fetch from cold store and verify SHA256 before anything else.
marvin-cold ensure "$VARIANT/$NAME" || fail "cold store: cannot fetch $VARIANT/$NAME (no access or not available)"
SRC="$HOME/edacc-eval/models/release/$VARIANT/$NAME"
[ -d "$SRC" ] || fail "cold store: $VARIANT/$NAME not in $SRC after ensure"

# Verify SHA256: same check the fetch script uses, run inline here (no shell sourcing).
python3 -I - "$MANIFEST" "$SRC" <<'PY'
import hashlib, os, sys
manifest, folder = sys.argv[1:3]
want = {}
for line in open(manifest):
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    digest, size, rel = line.split(None, 2)
    want[rel] = (digest, int(size))
if not want:
    sys.exit("manifest is empty: " + manifest)
have = set()
for base, dirs, files in os.walk(folder):
    for f in files:
        if f == ".DS_Store":
            continue
        have.add(os.path.relpath(os.path.join(base, f), folder))
problems = ["missing " + r for r in sorted(set(want) - have)] + ["unexpected " + r for r in sorted(have - set(want))]
for rel in sorted(set(want) & have):
    path = os.path.join(folder, rel)
    digest, size = want[rel]
    if os.path.getsize(path) != size:
        problems.append("size mismatch " + rel)
        continue
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    if h.hexdigest() != digest:
        problems.append("checksum mismatch " + rel)
if problems:
    print("\n".join(problems[:20]), file=sys.stderr)
    sys.exit(1)
print("OK: %d files verified in %s" % (len(want), folder))
PY

# Zip: NAME at the top level (required by fetch-asr-models.sh's unzip -d ... expectation).
rm -rf "$OUT" && mkdir -p "$OUT"
ZIPPED="$OUT/$NAME-$VARIANT.zip"
echo "zipping to $ZIPPED..."
cd "$STAGING"
cp -r "$SRC" "$NAME"
zip -qr "$ZIPPED" "$NAME"
rm -rf "$STAGING/$NAME"
echo "zipped: $ZIPPED"

# If --publish, create the GitHub pre-release (not latest).
if [ "$PUBLISH" = "--publish" ]; then
    echo "creating GitHub pre-release..."
    [ -x "$GH" ] || fail "gh not found at $GH"

    TAG="models-$VARIANT"
    # Draft release notes from the manifest and standard credit.
    case "$VARIANT" in
        ultra-pal6)
            NOTES="Parakeet Ultra speech-recognition model, compressed to 6-bit (pal6).

Size: ~43.0 MB (Core ML, 6-bit palettized weights)

**License:** CC BY 4.0 (Creative Commons Attribution 4.0 International)

**Creator:** Moondream ([moondream/parakeet-ultra](https://huggingface.co/moondream/parakeet-ultra)), a post-training of NVIDIA Parakeet TDT 0.6B v3

**Changes:** For Seal Speak, the encoder's weights were compressed to 6 bits (k-means palettization, per grouped channel, group 16). Nothing else was changed. The model is bundled in the application, with a \`NOTICE.txt\` beside it.

Bundled on iPhone, iPad, Duo, and Mac. Ships on-device; no network needed (#7, #10, #14).

Download: \`$NAME-$VARIANT.zip\`. Extract to \`Apps/Spike/Resources/Models/$NAME/\` for local builds."
            ;;
        he-zipformer-pal4)
            NOTES="Hebrew Zipformer speech-recognition model, compressed to 4-bit (pal4).

Size: ~38.7 MB (Core ML, 4-bit palettized weights, encoder only; decoder and joiner are 16-bit)

**License:** CC BY 4.0 (Creative Commons Attribution 4.0 International)

**Creator:** Yakov Kolani ([thewh1teagle/zipformer2-66m-streaming-he](https://huggingface.co/thewh1teagle/zipformer2-66m-streaming-he)), published by ivrit.ai ([ivrit-ai/zipformer2-66m-streaming-he](https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he)), fine-tuned from icefall's English streaming Zipformer on ivrit.ai Hebrew audio

**Changes:** For Seal Speak, the ONNX export (revision \`ee769a2\`) was converted to Core ML, and the encoder's linear and 1-D convolution weights were compressed to 4 bits (k-means palettization, per grouped channel, group 16); the input convolutions, decoder and joiner are 16-bit floats. Nothing else was changed. The model is bundled in the application, with a \`NOTICE.txt\` beside it.

Hebrew captions (#220): bundled on iPhone, iPad, Duo, and Mac. Ships on-device; no network needed.

Download: \`$NAME-$VARIANT.zip\`. Extract to \`Apps/Spike/Resources/Models/$NAME/\` for local builds."
            ;;
    esac

    # Create pre-release (not latest, so other releases stay marked as latest).
    "$GH" release create "$TAG" "$ZIPPED" -R "$REPO" --prerelease --title "$NAME ($VARIANT)" --notes "$NOTES" || fail "gh release create failed"

    # Confirm the pre-release doesn't become latest.
    IS_PRERELEASE=$("$GH" release view "$TAG" -R "$REPO" --json isPrerelease --jq .isPrerelease 2>/dev/null || echo "")
    [ "$IS_PRERELEASE" = "true" ] || fail "release created but not marked as pre-release"

    echo "published: https://github.com/$REPO/releases/tag/$TAG"
fi

echo "done: $ZIPPED"
