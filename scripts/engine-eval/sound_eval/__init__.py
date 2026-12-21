"""YAMNet against Apple's SoundAnalysis on the five sounds Seal captions (#161, docs/perf/sound-labels-yamnet-vs-apple.md).

The labels, the 0.65 threshold and the 3 s repeat rule are the app's (SoundLabel.swift, ADR 0016).
"""
from __future__ import annotations

LABELS = ["laughter", "applause", "doorbell", "phone_ringing", "knock"]
THRESHOLD = 0.65
DEBOUNCE_S = 3.0

# The same sound under each classifier's own name. "exact" is one name per label; Apple's is the app's own choice,
# except that SoundAnalysis spells it door_bell and the app looks for "doorbell". "wide" adds near names, the same ones
# on both sides, so neither classifier gets a looser test than the other.
MAPS = {
    "apple": {
        "exact": {"laughter": "laughter", "applause": "applause", "door_bell": "doorbell",
                  "telephone_bell_ringing": "phone_ringing", "knock": "knock"},
        "wide": {"giggling": "laughter", "snicker": "laughter", "belly_laugh": "laughter", "chuckle_chortle": "laughter",
                 "clapping": "applause", "ringtone": "phone_ringing", "telephone": "phone_ringing"},
    },
    "yamnet": {
        "exact": {"Laughter": "laughter", "Applause": "applause", "Doorbell": "doorbell",
                  "Telephone bell ringing": "phone_ringing", "Knock": "knock"},
        "wide": {"Giggle": "laughter", "Snicker": "laughter", "Belly laugh": "laughter", "Chuckle, chortle": "laughter",
                 "Clapping": "applause", "Ringtone": "phone_ringing", "Telephone": "phone_ringing"},
    },
}


def mapping(engine: str, width: str) -> dict[str, str]:
    m = MAPS[engine]
    return m["exact"] if width == "exact" else {**m["exact"], **m["wide"]}
