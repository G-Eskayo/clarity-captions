#!/bin/sh
# Packs Seal's models as Apple-hosted Background Assets packs (#337, ADR 0029, ADR 0033 §4) for upload to App Store
# Connect. Hebrew is the first; each later language is one more line in PACKS below plus its pack.json.
#
#   scripts/package-asset-packs.sh                 # every pack, into build/asset-packs/<id>.aar
#   scripts/package-asset-packs.sh speech-he-zipformer-pal4-v1
#   OUT=/some/dir scripts/package-asset-packs.sh
#
# Each pack is one folder named after its id, at the root of the app's shared asset-pack namespace:
#   <id>/pack.json            the file list with sizes and sha256 (scripts/models/packs/<id>.pack.json)
#   <id>/<the model's files>  exactly the files in scripts/models/<variant>.sha256
# The app reads the folder with AssetPackManager.url(for: "<id>") and checks every file against pack.json before it
# uses it. The model comes from the folder fetch-asr-models.sh fills (checked against the same sha256 list), so the
# GitHub Release stays a build source and backup only: no user ever downloads from it.
#
# Download policy: onDemand for speech models (the app asks when a language is chosen), prefetch for speaker labels
# (Parakeet and Sortformer, #383). Platforms: iOS (iPhone and iPad), macOS for speaker labels. The Mac app ships
# both via App Store Connect (apple-hosted) and directly (scripts/release-mac.sh; no hosting available), so the app
# handles both channels (see CaptionEngineFactory.swift and project.yml).
# Uploading is the owner's step (App Store Connect, Transporter or `xcrun altool --upload-asset-pack`): see
# docs/beta/asset-packs.md.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build/asset-packs}"
STAGE="${TMPDIR:-/tmp}/seal-asset-packs.$$"
trap 'rm -rf "$STAGE"' EXIT

# id  variant (scripts/models/<variant>.sha256)  model folder (filled by fetch-asr-models.sh)  policy  platforms
PACKS="speech-he-zipformer-pal4-v1 he-zipformer-pal4 $ROOT/Apps/Spike/Resources/Models/HebrewZipformer onDemand iOS
speech-parakeet-ultra-pal6-v1 ultra-pal6 $ROOT/Apps/Spike/Resources/Models/ParakeetUltra onDemand iOS
diarizer-sortformer-pal6-v1 sortformer-pal6 $ROOT/Apps/Spike/Resources/Models/Sortformer prefetch iOS,macOS"

want="${1:-}"
mkdir -p "$OUT" "$STAGE"
echo "$PACKS" | while read -r id variant model policy platforms; do
    [ -z "$want" ] || [ "$want" = "$id" ] || continue
    manifest="$ROOT/scripts/models/packs/$id.pack.json"
    [ -f "$manifest" ] || { echo "missing $manifest" >&2; exit 1; }
    [ -d "$model" ] || { echo "missing $model: run scripts/fetch-asr-models.sh first" >&2; exit 1; }
    dir="$STAGE/$id"
    mkdir -p "$dir"
    # Only the listed files, each checked; anything else in the folder is left out.
    python3 -I - "$ROOT/scripts/models/$variant.sha256" "$model" "$dir" <<'PY'
import hashlib, os, shutil, sys
listing, src, dst = sys.argv[1:4]
for line in open(listing, encoding="utf-8"):
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    digest, size, rel = line.split(None, 2)
    path = os.path.join(src, rel)
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(1 << 20), b""):
            h.update(block)
    if os.path.getsize(path) != int(size) or h.hexdigest() != digest:
        sys.exit("does not match the sha256 list: " + rel)
    os.makedirs(os.path.dirname(os.path.join(dst, rel)), exist_ok=True)
    shutil.copyfile(path, os.path.join(dst, rel))
PY
    cp "$manifest" "$dir/pack.json"
    # Build platform list for JSON
    platform_json=$(echo "$platforms" | sed 's/,/", "/g' | sed 's/^/"/;s/$/"/')
    policy_json="{\"$policy\": {}}"
    cat > "$STAGE/$id.manifest.json" <<JSON
{
  "assetPackID": "$id",
  "downloadPolicy": $policy_json,
  "fileSelectors": [ { "directory": "$id" } ],
  "platforms": [ $platform_json ]
}
JSON
    (cd "$STAGE" && xcrun ba-package package "$id.manifest.json" --output-path "$OUT/$id.aar" --quiet)
    printf '%s: %s bytes packed from %s bytes of files\n' "$id" "$(stat -f %z "$OUT/$id.aar")" \
        "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["sizeOnDisk"])' "$manifest")"
done
