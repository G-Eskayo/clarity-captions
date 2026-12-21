# Install size with no models inside (#387), then without FluidAudio (#340)

| | Size on disk |
|---|---|
| 1.1 Release build, 2026-10-29, both models inside (`install-size-2026-10-29.md`) | 765 MB |
| No models inside (#387), Release archive | 19.0 MB (19,045,341 bytes; the program itself is 16 MB) |
| **And without FluidAudio (#340), Release archive** | **5.1 MB** (5,050,904 bytes; the program itself is 3.5 MB) |

What each phone then downloads (packed size, then size on disk):

| Caption language | Downloads | App and packs on disk |
|---|---|---|
| English and Parakeet's 17 other languages | 493 + 94 MB (498 + 97) | about 600 MB |
| Hebrew | 37 + 94 MB (39 + 97) | about 141 MB |
| Japanese, Korean, Chinese (Apple's engine) | 94 MB (97) | about 102 MB |

**How:** M4 Mac mini, `xcodebuild archive`, Release, `CODE_SIGNING_ALLOWED=NO`, every file in the `.app` summed; packs from
`scripts/package-asset-packs.sh`. **Not measured:** the App Store's thinned size, which needs a signed upload; whether an
older version of a pack stays on disk during an update; and the copy Core ML prepares for each phone.
