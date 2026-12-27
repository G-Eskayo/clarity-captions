#!/usr/bin/env python3
"""Ultra ONNX int8 export for Android (#330): load ultra.nemo, quantize encoder to 6-bit with data-free k-means,
export encoder/decoder/joiner to ONNX, and quantize encoder/joiner to int8.

Runs in the mobius v3 env (torch 2.7, NeMo 2.3, sherpa-onnx 1.13.8+, onnxruntime 1.17+).

    prep            fetch Ultra ONNX exporter from sherpa-onnx (pinned commit, Apache-2.0)
    export          load ultra.nemo, quantize encoder, export all three components to ONNX fp32
    quantize        quantize encoder and joiner to int8 with onnxruntime dynamic quantization
    tokens          build/verify tokens.txt against parakeet_vocab.json
"""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from calibrated_ultra import kmeans_sklearn, load_ultra, palettizable


# ---------------------------------------------------------------------------------------------------------------
# ONNX export
# ---------------------------------------------------------------------------------------------------------------

def cmd_prep(a) -> None:
    """Fetch the NeMo transducer exporter from sherpa-onnx (pinned commit, Apache-2.0 licence)."""
    out = a.out
    if (out / "export_nemo_transducer.py").exists():
        print(f"{out}: export script already present")
        return

    commit = "c82c3fa1b1c8c6a42d5fc30ab866a66b4f6c2d1c"  # 2024-10, stable
    url = f"https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/{commit}/scripts/nemo/export_onnx.py"
    out.mkdir(parents=True, exist_ok=True)
    script = out / "export_nemo_transducer.py"
    result = subprocess.run(["curl", "-fsSL", url, "-o", str(script)], check=True, capture_output=True)
    print(f"fetched {script} from sherpa-onnx {commit[:8]}")


def cmd_export(a) -> None:
    """Load ultra.nemo, quantize the encoder to 6-bit with data-free k-means, export all components to ONNX fp32."""
    out = a.out
    # Check all three components, not just encoder
    if (out / "encoder.onnx").exists() and (out / "decoder.onnx").exists() and (out / "joiner.onnx").exists():
        print(f"{out}: export already complete")
        return

    import torch

    torch.set_num_threads(a.threads)
    model = load_ultra(a.nemo)

    # Quantize encoder weights to 6-bit data-free k-means (shipped build recipe)
    mods = palettizable(model)
    print(f"quantizing {len(mods)} encoder weights to 6-bit with k-means", flush=True)
    for name, mod in mods.items():
        q = kmeans_sklearn(mod.weight.data, nbits=6, importance=None, workers=a.workers)
        mod.weight.data.copy_(q)

    out.mkdir(parents=True, exist_ok=True)

    # Save the quantized model to a temporary .nemo file for export
    import tempfile
    with tempfile.NamedTemporaryFile(suffix=".nemo", delete=False) as tmp:
        tmp_nemo = Path(tmp.name)

    try:
        model.save_to(str(tmp_nemo))
        print(f"saved quantized model to {tmp_nemo} for export", flush=True)

        # Export using sherpa-onnx's export script (via subprocess)
        _export_via_sherpa_onnx(tmp_nemo, out, a.exporter_dir)
        print(f"exported to {out}", flush=True)
    finally:
        if tmp_nemo.exists():
            tmp_nemo.unlink()


def _export_via_sherpa_onnx(nemo_path: Path, out: Path, exporter_dir: Path) -> None:
    """Export NeMo model to ONNX using sherpa-onnx's export script.

    The sherpa-onnx export script produces three separate files (encoder, decoder, joiner)
    with correct I/O contracts for a NeMo transducer model.
    """
    exporter_script = exporter_dir / "export_nemo_transducer.py"

    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)

    if not exporter_script.exists():
        raise FileNotFoundError(f"{exporter_script}: run 'prep' first to fetch the exporter")

    # Call the sherpa-onnx export script via Python
    # The script expects: python export_nemo_transducer.py <nemo-model> --output-dir <output>
    result = subprocess.run(
        [sys.executable, str(exporter_script), str(nemo_path), "--output-dir", str(out)],
        capture_output=True,
        text=True,
        check=True,
        timeout=600,
    )
    print(f"sherpa-onnx export stdout: {result.stdout[:500]}", flush=True)


# ---------------------------------------------------------------------------------------------------------------
# ONNX quantization (int8)
# ---------------------------------------------------------------------------------------------------------------

def cmd_quantize(a) -> None:
    """Quantize encoder and joiner to int8 with onnxruntime dynamic quantization (MatMul weights)."""
    from onnxruntime.quantization import QuantType, quantize_dynamic

    onnx_dir = Path(a.onnx_dir)
    for part in ("encoder", "joiner"):
        src = onnx_dir / f"{part}.onnx"
        out = onnx_dir / f"{part}.int8.onnx"
        if out.exists():
            print(f"{out}: already quantized")
            continue
        if not src.exists():
            raise FileNotFoundError(f"{src}: run 'export' first")

        tmp = out.with_suffix(".tmp")
        quantize_dynamic(
            model_input=str(src.resolve()),
            model_output=str(tmp),
            op_types_to_quantize=["MatMul"],
            weight_type=QuantType.QInt8,
        )
        tmp.replace(out)
        print(f"quantized {out} ({out.stat().st_size / 1e6:.1f} MB)", flush=True)

    # Decoder stays fp32 (like the zipformer build in #319)
    dec_fp32 = onnx_dir / "decoder.onnx"
    dec_int8 = onnx_dir / "decoder.int8.onnx"
    if not dec_int8.exists() and dec_fp32.exists():
        import os
        os.symlink("decoder.onnx", dec_int8)
        print(f"linked {dec_int8} to {dec_fp32}", flush=True)


# ---------------------------------------------------------------------------------------------------------------
# Tokens
# ---------------------------------------------------------------------------------------------------------------

def cmd_tokens(a) -> None:
    """Build/verify tokens.txt: load from parakeet_vocab.json with <token> <id> format.

    Format: each line is "<token> <id>", with <blk> as the final entry (required by NeMo transducers).
    """
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    tokens_file = out / "tokens.txt"

    # Load the Ultra vocabulary
    if not a.vocab.exists():
        raise FileNotFoundError(f"{a.vocab}: parakeet_vocab.json not found")

    with open(a.vocab) as f:
        vocab = json.load(f)

    if not isinstance(vocab, list):
        raise ValueError(f"{a.vocab}: expected a list of tokens, got {type(vocab)}")

    # Build the expected tokens.txt format: "<token> <id>" on each line, then "<blk> <vocab_size>"
    expected_lines = [f"{tok} {i}" for i, tok in enumerate(vocab)]
    expected_lines.append(f"<blk> {len(vocab)}")  # Final entry required by NeMo transducers
    expected_bytes = "\n".join(expected_lines).encode("utf-8") + b"\n"

    # Verify against existing tokens.txt if present
    if tokens_file.exists():
        if tokens_file.read_bytes() == expected_bytes:
            print(f"{tokens_file}: matches parakeet_vocab.json (reusing)", flush=True)
            return
        else:
            raise ValueError(
                f"{tokens_file}: byte mismatch with parakeet_vocab.json; "
                "verify that the vocab hasn't changed or that this is the correct model"
            )

    # Write to a temp file in the output directory (not system temp, to avoid EXDEV cross-volume errors)
    tmp_path = tokens_file.with_suffix(".tmp")
    try:
        tmp_path.write_bytes(expected_bytes)
        # Atomic rename to avoid partial writes if interrupted
        tmp_path.replace(tokens_file)
    except Exception:
        # Clean up temp file on any error
        if tmp_path.exists():
            tmp_path.unlink()
        raise

    print(f"built {tokens_file} ({len(vocab)} tokens) from {a.vocab}", flush=True)


# ---------------------------------------------------------------------------------------------------------------
# Sizes
# ---------------------------------------------------------------------------------------------------------------

def cmd_sizes(a) -> None:
    """Record model sizes (disk and zipped) for the size-options table."""
    from edacc_eval.sizes import record

    out = Path(a.out)
    model_dir = Path(a.model_dir)
    if not model_dir.exists():
        raise FileNotFoundError(f"{model_dir}: export models first")

    sizes_file = out / "sizes.json"
    sizes_file.parent.mkdir(parents=True, exist_ok=True)

    info = record(
        out=sizes_file,
        model="ultra-int8",
        folder=model_dir,
        method="6-bit encoder (data-free k-means), int8 quantization (encoder/joiner), "
        "exported to ONNX via sherpa-onnx (Apache-2.0)",
        license_note="Parakeet Ultra weights (moondream/parakeet-ultra, CC BY 4.0); "
        "ONNX export Apache-2.0 (sherpa-onnx)",
        include=["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"],
    )
    print(f"recorded sizes: disk {info['disk_bytes'] / 1e6:.1f} MB, zipped {info['zipped_bytes'] / 1e6:.1f} MB", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    home = Path.home() / "edacc-eval"

    # prep: fetch the exporter
    prep = sub.add_parser("prep", help="fetch the NeMo-transducer exporter from sherpa-onnx")
    prep.add_argument("--out", type=Path, default=home / "exporters" / "sherpa-onnx-nemo")

    # export: convert ultra.nemo to ONNX fp32
    export = sub.add_parser("export", help="export ultra.nemo to ONNX fp32")
    export.add_argument("--nemo", type=Path, default=home / "convert" / "ultra.nemo")
    export.add_argument("--threads", type=int, default=8)
    export.add_argument("--workers", type=int, default=8)
    export.add_argument("--exporter-dir", type=Path, default=home / "exporters" / "sherpa-onnx-nemo")
    export.add_argument("--out", type=Path, default=home / "models" / "ultra-onnx")

    # quantize: convert fp32 to int8
    quantize = sub.add_parser("quantize", help="quantize ONNX files to int8")
    quantize.add_argument("--onnx-dir", type=Path, default=home / "models" / "ultra-onnx")

    # tokens: build tokens.txt
    tokens = sub.add_parser("tokens", help="build/verify tokens.txt from parakeet_vocab.json")
    tokens.add_argument("--vocab", type=Path, default=home / "models" / "parakeet_vocab.json")
    tokens.add_argument("--out", type=Path, default=home / "models" / "ultra-onnx")

    # sizes: record model sizes
    sizes = sub.add_parser("sizes", help="record model sizes for the size-options table")
    sizes.add_argument("--model-dir", type=Path, default=home / "models" / "ultra-onnx")
    sizes.add_argument("--out", type=Path, default=home / "models" / "sizes")

    a = ap.parse_args()
    {"prep": cmd_prep, "export": cmd_export, "quantize": cmd_quantize, "tokens": cmd_tokens, "sizes": cmd_sizes}[a.cmd](a)


if __name__ == "__main__":
    main()
