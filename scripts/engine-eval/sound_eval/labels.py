#!/usr/bin/env python3
"""Maps between classifier identifiers and Seal sound labels.

Apple's SNClassifySoundRequest.version1 uses string identifiers (from SoundLabel.swift).
YAMNet (via TFLite) uses AudioSet class indices and names.
Both map to the five Seal labels: laughter, applause, doorbell, phone_ringing, knock.
"""

# Apple's SNClassifySoundRequest.version1 classifier identifiers → Seal label
# (from Packages/CaptionCore/Sources/CaptionCore/SoundLabel.swift)
APPLE_TO_SEAL = {
    "laughter": "laughter",
    "applause": "applause",
    "doorbell": "doorbell",
    "telephone_bell_ringing": "phone_ringing",
    "knock": "knock",
}

# AudioSet identifiers (MIDs) that map to Seal labels.
# YAMNet was trained on AudioSet; this maps its output classes to Seal labels.
# Partial list (YAMNet has 521 classes total); only the ones matching Seal labels.
# NOTE: MID values must be verified against the official AudioSet ontology.
# Previous: /m/09g6w, /m/02rtxlg, /m/02qldy, /m/0l14j4, /m/0ytgt were incorrect.
# Correct values (to be verified):
# - Laughter: /m/01j3sz
# - Applause: /m/028ght
# - Doorbell: /m/03wwcy
# - Telephone bell ringing: /m/07pp8cl
# - Knock: /m/07r4wb8
AUDIOSET_TO_SEAL = {
    "/m/01j3sz": "laughter",  # laughter
    "/m/028ght": "applause",  # applause, clapping
    "/m/03wwcy": "doorbell",  # doorbell
    "/m/07pp8cl": "phone_ringing",  # telephone bell ringing
    "/m/07r4wb8": "knock",  # knock
}

# YAMNet class names (from the official model output labels).
# These are used when YAMNet returns class names instead of indices.
# Partial mapping to Seal labels (YAMNet recognizes many more sounds).
YAMNET_CLASS_NAMES_TO_SEAL = {
    "Laughter": "laughter",
    "Applause": "applause",
    "Clapping": "applause",
    "Doorbell": "doorbell",
    "Telephone": "phone_ringing",
    "Phone": "phone_ringing",
    "Telephone bell ringing": "phone_ringing",
    "Knock": "knock",
    "Bang": "knock",
    "Rapping": "knock",
}

# Reverse mappings for reporting.
SEAL_TO_APPLE = {v: k for k, v in APPLE_TO_SEAL.items()}
SEAL_TO_AUDIOSET = {v: k for k, v in AUDIOSET_TO_SEAL.items()}
SEAL_TO_YAMNET = {v: k for k, v in YAMNET_CLASS_NAMES_TO_SEAL.items()}

# All five Seal labels (the domain vocabulary).
SEAL_LABELS = ["laughter", "applause", "doorbell", "phone_ringing", "knock"]


def apple_to_seal(apple_id: str) -> str:
    """Map Apple's classifier ID to Seal label, or None if not recognized."""
    return APPLE_TO_SEAL.get(apple_id)


def audioset_mid_to_seal(mid: str) -> str:
    """Map AudioSet MID (e.g. /m/09g6w) to Seal label, or None if not recognized."""
    return AUDIOSET_TO_SEAL.get(mid)


def yamnet_class_to_seal(class_name: str) -> str:
    """Map YAMNet class name (e.g. 'Laughter') to Seal label, or None if not recognized."""
    return YAMNET_CLASS_NAMES_TO_SEAL.get(class_name)
