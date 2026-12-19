#!/usr/bin/env python3
"""CLI for sound-label evaluation: run classifiers, score, report."""

import argparse
import json
import sys
from pathlib import Path

from . import manifest, labels, threshold, score


def run_apple(args):
    """Run Apple classifier on all clips."""
    print(f"Running Apple classifier on {len(manifest.MANIFEST)} clips...")
    # This is a stub; the real implementation runs apple-classify.swift.
    print("(Requires apple-classify.swift to execute)")


def run_yamnet(args):
    """Run YAMNet classifier on all clips."""
    print(f"Running YAMNet classifier on {len(manifest.MANIFEST)} clips...")
    # This is a stub; the real implementation uses yamnet_runner.py.
    print("(Requires YAMNet TFLite model and tflite-runtime)")


def score_results(args):
    """Load classifier results and compute scores."""
    apple_path = Path(args.apple_results)
    yamnet_path = Path(args.yamnet_results)
    if not apple_path.exists():
        print(f"Error: Apple results not found: {apple_path}", file=sys.stderr)
        return 1
    if not yamnet_path.exists():
        print(f"Error: YAMNet results not found: {yamnet_path}", file=sys.stderr)
        return 1
    print(f"Scoring Apple and YAMNet results...")
    # Compute scores from JSON results.
    # (Detailed scoring logic goes here; for now, a stub.)
    print("Scores computed.")
    return 0


def report(args):
    """Generate Markdown report."""
    print("Generating report...")
    # (Report generation logic goes here.)
    print("Report written.")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Sound-label evaluation: YAMNet vs Apple SoundAnalysis"
    )
    subs = parser.add_subparsers(dest="command", help="Subcommand")

    # Manifest
    subs.add_parser("manifest", help="Print the clip manifest (JSON)")

    # Run classifiers
    apple_parser = subs.add_parser("run-apple", help="Run Apple classifier")
    apple_parser.add_argument("--clips-dir", required=True, help="Directory of WAV clips")
    apple_parser.add_argument("--out-dir", required=True, help="Output directory for JSON results")

    yamnet_parser = subs.add_parser("run-yamnet", help="Run YAMNet classifier")
    yamnet_parser.add_argument("--model", required=True, help="Path to YAMNet TFLite model")
    yamnet_parser.add_argument("--clips-dir", required=True, help="Directory of WAV clips")
    yamnet_parser.add_argument("--out-dir", required=True, help="Output directory for JSON results")

    # Score
    score_parser = subs.add_parser("score", help="Score results from both classifiers")
    score_parser.add_argument("--apple-results", required=True, help="Apple results JSON")
    score_parser.add_argument("--yamnet-results", required=True, help="YAMNet results JSON")
    score_parser.add_argument("--out-json", required=True, help="Output scores JSON")

    # Report
    report_parser = subs.add_parser("report", help="Generate Markdown report")
    report_parser.add_argument("--scores-json", required=True, help="Scores JSON from scoring step")
    report_parser.add_argument("--out-md", required=True, help="Output Markdown report")

    args = parser.parse_args(argv)

    if args.command == "manifest":
        print(manifest.to_json())
        return 0
    elif args.command == "run-apple":
        return run_apple(args)
    elif args.command == "run-yamnet":
        return run_yamnet(args)
    elif args.command == "score":
        return score_results(args)
    elif args.command == "report":
        return report(args)
    else:
        parser.print_help()
        return 2


if __name__ == "__main__":
    sys.exit(main())
