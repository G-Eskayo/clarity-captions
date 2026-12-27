"""Command line for the engine accuracy test (#145), the language test (#158) and the Hebrew test (#201). Run as `python -m edacc_eval.cli <command>`."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="edacc_eval")
    sub = p.add_subparsers(dest="cmd", required=True)

    b = sub.add_parser("build-shards", help="cut the corpus into accent-stratified shards")
    b.add_argument("--corpus", type=Path, required=True, help="directory with the EdAcc *.parquet files")
    b.add_argument("--out", type=Path, required=True)
    b.add_argument("--target-hours", type=float, default=1.0)

    bs = sub.add_parser("build-shards-staged", help="the same shards, downloading one parquet at a time (#203)")
    bs.add_argument("--urls", type=Path, required=True, help="file with one parquet URL per line")
    bs.add_argument("--download-dir", type=Path, required=True)
    bs.add_argument("--out", type=Path, required=True)
    bs.add_argument("--target-hours", type=float, default=1.0)

    mc = sub.add_parser("match-shards", help="check rebuilt shards hold the clips an earlier run scored, shard for shard")
    mc.add_argument("--shards", type=Path, required=True)
    mc.add_argument("--results", type=Path, required=True)

    fl = sub.add_parser("fleurs-shards", help="cut FLEURS test splits into per-language shards (#158)")
    fl.add_argument("--corpus", type=Path, required=True, help="directory with <config>/test.tsv and test.tar.gz")
    fl.add_argument("--out", type=Path, required=True)
    fl.add_argument("--languages", default="es,fr,de")
    fl.add_argument("--max-clips", type=int, default=None,
                    help="#318: one shard of this many digit-free clips per language (europe.select_clips)")
    fl.add_argument("--target-hours", type=float, default=1.0)

    srs = sub.add_parser("sr-shards", help="#204: one shard of digit-free FLEURS sr_rs clips")
    srs.add_argument("--corpus", type=Path, required=True, help="directory with sr_rs/test.tsv and test.tar.gz")
    srs.add_argument("--out", type=Path, required=True)
    srs.add_argument("--max-clips", type=int, default=300)

    srn = sub.add_parser("serbian-run", help="#204: one Serbian ONNX candidate over one shard")
    srn.add_argument("--engine", required=True, help="fastconformer-hr, nemotron-hr, whisper-turbo-sr or juznevesti-sr")
    srn.add_argument("--shard-dir", type=Path, required=True)
    srn.add_argument("--results", type=Path, required=True)
    srn.add_argument("--models-dir", type=Path, required=True)
    srn.add_argument("--threads", type=int, default=8)
    srn.add_argument("--status", type=Path)

    srr = sub.add_parser("report-serbian", help="#204: score Serbian results script-independently")
    srr.add_argument("--shard-dir", type=Path, required=True)
    srr.add_argument("--results", type=Path, required=True, help="directory of sr-*.jsonl result files")
    srr.add_argument("--out", type=Path, required=True)
    srr.add_argument("--json-out", type=Path)

    iv = sub.add_parser("ivrit-shards", help="cut one ivrit.ai eval set (eval-d1, eval-whatsapp) into a shard (#201)")
    iv.add_argument("--parquet", type=Path, required=True)
    iv.add_argument("--out", type=Path, required=True)
    iv.add_argument("--set", required=True, dest="set_name")

    s = sub.add_parser("sherpa", help="run sherpa-onnx over one shard, appending result lines")
    s.add_argument("--shard-dir", type=Path, required=True)
    s.add_argument("--results", type=Path, required=True)
    s.add_argument("--model-dir", type=Path, required=True)
    s.add_argument("--repeats", type=int, default=1)
    s.add_argument("--threads", type=int, default=4)
    s.add_argument("--status", type=Path)
    s.add_argument("--model-type", default="nemo_transducer", help='"" reads it from the export (zipformers, #319)')
    s.add_argument("--precision", choices=["int8", "fp32"], default="int8")
    s.add_argument("--streaming", action="store_true", help="a streaming export, through OnlineRecognizer (#342)")
    s.add_argument("--model-name", help="the result lines' model field (default: the model folder's name)")

    r = sub.add_parser("report", help="score every result so far and write the markdown report")
    r.add_argument("--shards", type=Path, required=True, help="directory with index.json and shard-NNN/")
    r.add_argument("--results", type=Path, required=True, help="directory of *.jsonl result files")
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--json-out", type=Path)

    rl = sub.add_parser("report-languages", help="score FLEURS results per language and write the #158 report")
    rl.add_argument("--shards", type=Path, required=True, help="directory with <lang>/index.json and shards")
    rl.add_argument("--results", type=Path, required=True)
    rl.add_argument("--out", type=Path, required=True)
    rl.add_argument("--json-out", type=Path)

    eu = sub.add_parser("report-europe", help="score the #318 European gap languages and write the report")
    eu.add_argument("--shards", type=Path, required=True)
    eu.add_argument("--results", type=Path, required=True)
    eu.add_argument("--out", type=Path, required=True)
    eu.add_argument("--json-out", type=Path)

    gr = sub.add_parser("report-greek", help="every Greek build against Apple on #318's 300 FLEURS clips (#331)")
    gr.add_argument("--shard-dir", type=Path, required=True)
    gr.add_argument("--results", type=Path, nargs="+", required=True)
    gr.add_argument("--out", type=Path, required=True)
    gr.add_argument("--json-out", type=Path)

    w4 = sub.add_parser("wave4-run", help="#323: one open ONNX model (sherpa-onnx / onnx-asr) over one shard")
    w4.add_argument("--shard-dir", type=Path, required=True)
    w4.add_argument("--results", type=Path, required=True)
    w4.add_argument("--model-dir", type=Path, required=True)
    w4.add_argument("--kind", required=True, choices=["omnilingual", "dolphin", "onnx-asr", "nemotron",
                                                      "zipformer-ctc", "zipformer2-ctc-streaming"])
    w4.add_argument("--threads", type=int, default=4)
    w4.add_argument("--quantization", default="int8", help="onnx-asr export variant; 'fp32' for the plain files (#427)")
    w4.add_argument("--model-type", default=None, help="onnx-asr model type, overriding config.json (#427)")
    w4.add_argument("--model-name", default=None, help="label for the results (default: model folder name)")
    w4r = sub.add_parser("report-wave4", help="#323: score the wave 4 screen and write the report")
    w4r.add_argument("--shards", type=Path, required=True)
    w4r.add_argument("--results", type=Path, required=True)
    w4r.add_argument("--out", type=Path, required=True)
    w4r.add_argument("--json-out", type=Path)
    si = sub.add_parser("silencio-shards", help="#427: held-out Tagalog (Silencio sample) cut at pauses, one shard")
    si.add_argument("--parquet", type=Path, required=True, help="folder with the dataset's test-*.parquet files")
    si.add_argument("--out", type=Path, required=True)
    si.add_argument("--revision", required=True, help="the dataset commit the files came from")
    si.add_argument("--max-seconds", type=float, default=20.0)
    r427 = sub.add_parser("report-427", help="#427: score the Malay + Tagalog screen and write the report")
    r427.add_argument("--shards", type=Path, required=True)
    r427.add_argument("--results", type=Path, required=True)
    r427.add_argument("--out", type=Path, required=True)
    r427.add_argument("--json-out", type=Path)
    hr = sub.add_parser("hebrew-run", help="one open Hebrew engine over one shard (#201)")
    hr.add_argument("--engine", required=True, help="zipformer, nemotron, parakeet-he or whisper-ivrit")
    hr.add_argument("--shard-dir", type=Path, required=True)
    hr.add_argument("--results", type=Path, required=True)
    hr.add_argument("--models-dir", type=Path, required=True)
    hr.add_argument("--threads", type=int, default=8)
    hr.add_argument("--status", type=Path)

    rh = sub.add_parser("report-hebrew", help="score every Hebrew result and write the #201 report")
    rh.add_argument("--shards", type=Path, required=True, help="directory of shard sets (<name>/index.json)")
    rh.add_argument("--results", type=Path, required=True)
    rh.add_argument("--out", type=Path, required=True)
    rh.add_argument("--json-out", type=Path)

    c = sub.add_parser("claim", help="atomically claim the next sherpa-onnx shard; prints its number or nothing")
    c.add_argument("--root", type=Path, required=True)
    c.add_argument("--total", type=int, required=True)
    c.add_argument("--host", required=True)
    c.add_argument("--first", type=int, default=1)
    d = sub.add_parser("claim-done", help="mark a claimed shard finished")
    d.add_argument("--root", type=Path, required=True)
    d.add_argument("--shard", type=int, required=True)

    m = sub.add_parser("compare", help="identical-text check for one engine across two result files")
    m.add_argument("a", type=Path)
    m.add_argument("b", type=Path)
    m.add_argument("--engine", default="sherpa-onnx")

    sl = sub.add_parser("sherpa-latency", help="growing-window live-latency lines for sherpa-onnx on one shard")
    sl.add_argument("--shard-dir", type=Path, required=True)
    sl.add_argument("--out", type=Path, required=True)
    sl.add_argument("--model-dir", type=Path, required=True)
    sl.add_argument("--threads", type=int, default=8)
    sl.add_argument("--hop", type=float, default=0.5)
    sl.add_argument("--max-clip-seconds", type=float, default=30.0)

    z = sub.add_parser("sizes", help="record a model folder's on-disk and zipped size into sizes.json")
    z.add_argument("--out", type=Path, required=True)
    z.add_argument("--model", required=True)
    z.add_argument("--folder", type=Path, required=True)
    z.add_argument("--include", default="", help="comma list of components inside the folder (default: all)")
    z.add_argument("--method", default="as published")
    z.add_argument("--license", default="CC BY 4.0")

    hs = sub.add_parser("make-split", help="pick the held-out calibration speakers and write the split record (#272)")
    hs.add_argument("--shards", type=Path, required=True, help="directory with index.json and shard-NNN/manifest.jsonl")
    hs.add_argument("--out", type=Path, required=True)
    hs.add_argument("--speakers", type=int, default=12)

    hr2 = sub.add_parser("heldout-report", help="score builds on the held-out test split, paired against a reference")
    hr2.add_argument("--shards", type=Path, required=True)
    hr2.add_argument("--split", type=Path, required=True)
    hr2.add_argument("--results", type=Path, nargs="+", required=True, help="directories of *.jsonl (top level only)")
    hr2.add_argument("--ref", default="ultra-pal6")
    hr2.add_argument("--models", default="", help="comma list (default: every model found)")
    hr2.add_argument("--json-out", type=Path, required=True)

    a = p.parse_args(argv)
    if a.cmd == "build-shards":
        from .shards import build_shards
        print(json.dumps(build_shards(a.corpus, a.out, a.target_hours), indent=2))
    elif a.cmd == "build-shards-staged":
        from .shards import build_shards_staged, fetch_each
        urls = [u.strip() for u in a.urls.read_text().splitlines() if u.strip()]
        print(json.dumps(build_shards_staged(fetch_each(urls, a.download_dir), a.out, a.target_hours), indent=2))
    elif a.cmd == "match-shards":
        from .shards import match_earlier_results
        got = match_earlier_results(a.shards, a.results)
        print(json.dumps({k: (v if not isinstance(v, list) else {"count": len(v), "first": v[:5]})
                          for k, v in got.items()}, indent=2))
        return 0 if not (got["moved"] or got["missing"] or got["extra"]) else 1
    elif a.cmd == "fleurs-shards":
        from .fleurs import build_fleurs_shards
        print(json.dumps(build_fleurs_shards(a.corpus, a.out, a.languages.split(","), a.target_hours, a.max_clips),
                         indent=2, ensure_ascii=False))
    elif a.cmd == "sr-shards":
        from .serbian import build_shard
        print(json.dumps(build_shard(a.corpus, a.out, a.max_clips), indent=2, ensure_ascii=False))
    elif a.cmd == "serbian-run":
        from .serbian_run import run_engine as run_serbian
        r = run_serbian(a.engine, a.shard_dir, a.results, a.models_dir, a.threads, a.status)
        print(f"SERBIAN-RUN {a.engine} done {r['done']}/{r['total']} errors {r['errors']}")
        return 1 if r["errors"] else 0
    elif a.cmd == "report-serbian":
        from .serbian import write_report as write_serbian
        for s in write_serbian(a.shard_dir, a.results, a.out, a.json_out):
            print(f"{s.label}: WER {100 * s.wer_latin.rate:.1f}% CER {100 * s.cer_latin.rate:.1f}% ({s.clips} clips)")
    elif a.cmd == "ivrit-shards":
        from .ivrit import build_ivrit_shards
        print(json.dumps(build_ivrit_shards(a.parquet, a.out, a.set_name), indent=2))
    elif a.cmd == "report-languages":
        from .report import write_language_report
        for lang, res in write_language_report(a.shards, a.results, a.out, a.json_out).items():
            print(f"{lang}: {res.verdict.verdict} ({res.score.clips_compared} clips compared)")
    elif a.cmd == "wave4-run":
        from .wave4 import run_shard as run_w4
        print(run_w4(a.shard_dir, a.results, a.model_dir, a.kind, a.threads,
                     None if a.quantization == "fp32" else a.quantization, a.model_type, a.model_name))
    elif a.cmd == "report-wave4":
        from .wave4 import write_report as write_w4
        for lang, r in write_w4(a.shards, a.results, a.out, a.json_out).items():
            print(lang, {m: round(s[r["headline"]], 4) for m, s in r["models"].items()},
                  "apple", None if not r["apple"] else round(r["apple"][r["headline"]], 4))
    elif a.cmd == "silencio-shards":
        from .silencio import build_shard as build_silencio
        print(json.dumps(build_silencio(a.parquet, a.out, a.revision, a.max_seconds), indent=2))
    elif a.cmd == "report-427":
        from .sea427 import write_report as write_427
        for r in write_427(a.shards, a.results, a.out, a.json_out):
            s = r["score"]
            print(r["language"], r["set"], {m: round(v["wer"], 4) for m, v in s["models"].items()},
                  "apple", None if not s["apple"] else round(s["apple"]["wer"], 4))
    elif a.cmd == "report-europe":
        from .europe import write_report as write_europe
        for lang, res in write_europe(a.shards, a.results, a.out, a.json_out).items():
            print(f"{lang}: {res.verdict.winner} ({res.clips_compared} clips compared)")
    elif a.cmd == "report-greek":
        from .greek import write as write_greek
        for r in write_greek(a.shard_dir, a.results, a.out, a.json_out):
            print(f"{r.key}: WER {100 * r.wer:.1f}% ({r.winner})")
    elif a.cmd == "hebrew-run":
        from .hebrew_run import run_engine
        r = run_engine(a.engine, a.shard_dir, a.results, a.models_dir, a.threads, a.status)
        print(f"HEBREW-RUN {a.engine} {a.shard_dir.name} done {r['done']}/{r['total']} errors {r['errors']}")
        return 1 if r["errors"] else 0
    elif a.cmd == "report-hebrew":
        from .report_hebrew import write_hebrew_report
        for name, s in write_hebrew_report(a.shards, a.results, a.out, a.json_out).items():
            print(f"{name}: {s.clips_compared}/{s.clips_total} clips compared, {len(s.cells)} engines")
    elif a.cmd in ("make-split", "heldout-report"):
        from . import heldout
        from .shards import read_manifest
        index = json.loads((a.shards / "index.json").read_text())
        rows = [r for name in index["shards"] for r in read_manifest(a.shards / name)]
        if a.cmd == "make-split":
            rec = heldout.split_record(rows, heldout.choose_calibration_speakers(rows, n=a.speakers))
            a.out.write_text(json.dumps(rec, indent=1) + "\n")
            print(json.dumps({k: {x: v for x, v in rec[k].items() if x != "speakers"} for k in heldout.PARTS}, indent=1))
        else:
            from .results import load_results
            rec = heldout.load_split(a.split, rows)
            files = [f for d in a.results for f in sorted(d.glob("*.jsonl"))]
            res, _ = load_results(files)
            models = [m for m in a.models.split(",") if m] or None
            got = heldout.heldout_scores(rows, res, rec, a.ref, models)
            a.json_out.write_text(json.dumps(got, indent=1) + "\n")
            for part in ("test", "edacc-test"):
                for m, c in got[part].items():
                    d = c["vs_ref"]
                    print(f"{part:10s} {m:28s} {c['wer']*100:5.2f}% ({c['ci'][0]*100:.2f}-{c['ci'][1]*100:.2f})  "
                          f"vs {a.ref}: {d[0]*100:+.2f} ({d[1]*100:+.2f} to {d[2]*100:+.2f})  {c['clips']} clips")
    elif a.cmd == "sherpa":
        from .sherpa_run import run_shard
        run_shard(a.shard_dir, a.results, a.model_dir, a.repeats, a.threads, a.status, a.model_type, a.precision,
                  a.model_name, a.streaming)
    elif a.cmd == "report":
        from .report import write_report
        write_report(a.shards, a.results, a.out, a.json_out)
    elif a.cmd == "claim":
        from .claims import claim_next
        k = claim_next(a.root, a.total, a.host, a.first)
        if k is not None:
            print(k)
    elif a.cmd == "claim-done":
        from .claims import mark_done
        mark_done(a.root, a.shard)
    elif a.cmd == "sherpa-latency":
        from .sherpa_run import run_latency
        print(f"sherpa latency clips run: {run_latency(a.shard_dir, a.out, a.model_dir, a.threads, a.hop, a.max_clip_seconds)}")
    elif a.cmd == "sizes":
        from .sizes import record
        inc = [x for x in a.include.split(",") if x] or None
        print(json.dumps(record(a.out, a.model, a.folder, a.method, a.license, include=inc)))
    elif a.cmd == "compare":
        from .results import compare_hypotheses
        print(json.dumps(compare_hypotheses([a.a], [a.b], a.engine), indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
