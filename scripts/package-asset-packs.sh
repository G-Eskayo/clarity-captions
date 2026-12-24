#!/bin/sh
# Packs Seal's models as Apple-hosted Background Assets packs (#337, ADR 0029, ADR 0033 §4) for upload to App Store
# Connect. Each later language is one more line in PACKS below plus its pack.json.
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
# Download policy: a caption engine is onDemand (the app asks when its language is chosen). The speaker labels are
# prefetch, on install and update: everyone gets them (owner, #200 `speaker-pack`). Platforms: iOS (iPhone and iPad). The Mac app ships
# outside the App Store (scripts/release-mac.sh), where Apple hosting isn't available, so it keeps the model inside.
# Uploading is the owner's step (App Store Connect, Transporter or `xcrun altool --upload-asset-pack`): see
# docs/beta/asset-packs.md.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build/asset-packs}"
STAGE="${TMPDIR:-/tmp}/seal-asset-packs.$$"
trap 'rm -rf "$STAGE"' EXIT

# id  variant (scripts/models/<variant>.sha256)  model folder (filled by fetch-asr-models.sh)
MODELS="${MODELS:-$ROOT/Apps/Spike/Resources/Models}"
PACKS="speech-he-zipformer-pal4-v1 he-zipformer-pal4 $MODELS/HebrewZipformer
speech-el-parakeet-pal6-v1 el-parakeet-pal6 $MODELS/ParakeetGreek
speech-hi-indicconformer-pal4-v1 hi-indicconformer-pal4 $MODELS/HindiIndicConformer
speech-zh-xasr-pal6-v1 zh-xasr-pal6 $MODELS/MandarinXASR
speech-parakeet-ultra-pal6-v1 ultra-pal6 $MODELS/ParakeetUltra
diarizer-sortformer-pal6-v1 sortformer-pal6 $MODELS/Sortformer_v2.1.mlmodelc"

want="${1:-}"
mkdir -p "$OUT" "$STAGE"
echo "$PACKS" | while read -r id variant model; do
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
    case "$id" in
        diarizer-*) policy='"prefetch": { "installationEventTypes": [ "firstInstallation", "subsequentUpdate" ] }' ;;
        *) policy='"onDemand": {}' ;;
    esac
    cat > "$STAGE/$id.manifest.json" <<JSON
{
  "assetPackID": "$id",
  "downloadPolicy": { $policy },
  "fileSelectors": [ { "directory": "$id" } ],
  "platforms": [ "iOS" ]
}
JSON
    (cd "$STAGE" && xcrun ba-package package "$id.manifest.json" --output-path "$OUT/$id.aar" --quiet)
    printf '%s: %s bytes packed from %s bytes of files\n' "$id" "$(stat -f %z "$OUT/$id.aar")" \
        "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["sizeOnDisk"])' "$manifest")"
done
