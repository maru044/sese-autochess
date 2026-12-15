"""
Batch-generate OGG Vorbis bubble voice lines for all 48 Clover Island characters
using local GPT-SoVITS weights in E:\\GPT-SoVITS\\权重 and refined lines in
data/autochess/villa_bubble_tts.json.

Outputs go to E:\\GPT-SoVITS\\输出\\clover_island_tts_48\\ogg\\<char_id>\\<line_id>.ogg
with automatic resume (skips already-generated .ogg files).
"""

from __future__ import annotations

import argparse
import gc
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

PROJECT_ROOT = Path(r"D:\角色卡\自走棋\色色自走棋")
GSV_ROOT = Path(r"E:\GPT-SoVITS\GPT-SoVITS-v2pro-20250604-nvidia50\GPT-SoVITS-v2pro-20250604-nvidia50")
WEIGHT_ROOT = Path(r"E:\GPT-SoVITS\权重")
MD_ROOT = WEIGHT_ROOT / "魔搭_中文"
OUT_ROOT = Path(r"E:\GPT-SoVITS\输出\clover_island_tts_48")
OGG_ROOT = OUT_ROOT / "ogg"

TTS_JSON = PROJECT_ROOT / "data" / "autochess" / "villa_bubble_tts.json"
LINES_JSON = PROJECT_ROOT / "data" / "autochess" / "villa_bubble_lines.json"
UNITS_JSON = PROJECT_ROOT / "data" / "autochess" / "units_48.json"


def match_weight_dir(display_name: str, dirs: list[Path]) -> Path | None:
    aliases = [display_name]
    if display_name == "神里绫华":
        aliases.append("绫华")
    if display_name == "雷电将军":
        aliases.append("雷电")
    for a in aliases:
        for d in dirs:
            if d.name == a or d.name.startswith(a + "_"):
                return d
    for a in aliases:
        for d in dirs:
            if a in d.name:
                return d
    return None


def detect_version(dir_name: str) -> str:
    low = dir_name.lower()
    if "v4" in low:
        return "v4"
    if "v2proplus" in low:
        return "v2ProPlus"
    if "v2pro" in low:
        return "v2Pro"
    if "v3" in low:
        return "v3"
    return "v2"


def find_ref_audio(weight_dir: Path) -> tuple[str, str] | None:
    ref_dir = weight_dir / "参考音频"
    wavs = sorted(ref_dir.glob("*.wav")) if ref_dir.exists() else sorted(weight_dir.rglob("*.wav"))
    if not wavs:
        return None
    chosen = wavs[0]
    for w in wavs:
        if "中立" in w.name or "默认" in w.name:
            chosen = w
            break
    prompt_text = re.sub(r"^【[^】]+】", "", chosen.stem).strip()
    return str(chosen), prompt_text


def collect_char_entries(char_id: str, class_id: str, personality: str, tts_doc: dict) -> list[dict]:
    secs = tts_doc["sections"]
    entries = []

    # 1. Character overrides (own only)
    prefix = char_id + "."
    for item in secs["character_overrides"]:
        if item["key"].startswith(prefix):
            entries.append(item)

    # 2. Personality pool (own personality only)
    p_prefix = personality + "."
    for item in secs["personalities"]:
        if item["key"].startswith(p_prefix):
            entries.append(item)

    # 3. Battle prep (own class ally/enemy + general ally/enemy/meta/banter)
    own_classes = {f"classes.ally_{class_id}", f"classes.enemy_{class_id}"}
    for item in secs["battle_prep"]:
        k = item["key"]
        if k.startswith("classes."):
            if k in own_classes:
                entries.append(item)
        else:
            entries.append(item)

    # 4. Shared pools
    for sec_name in ("paired_single", "paired_dialogues", "paired_cross_faction", "corpse_carry"):
        entries.extend(secs[sec_name])

    # 5. Bug reactions (general + own override if any)
    bug_ov_prefix = f"overrides.{char_id}."
    for item in secs["bug_reactions"]:
        k = item["key"]
        if k.startswith("overrides."):
            if k.startswith(bug_ov_prefix):
                entries.append(item)
        else:
            entries.append(item)

    return entries


def encode_ogg(wav_path: Path, ogg_path: Path) -> None:
    ogg_path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav_path), "-c:a", "libvorbis", "-q:a", "3", str(ogg_path)],
        check=True,
    )


def run_single_worker(char_id: str, overwrite: bool) -> int:
    with open(TTS_JSON, "r", encoding="utf-8") as f:
        tts_doc = json.load(f)
    with open(LINES_JSON, "r", encoding="utf-8") as f:
        lines_doc = json.load(f)
    with open(UNITS_JSON, "r", encoding="utf-8") as f:
        units = json.load(f)["units"]

    unit = next(u for u in units if u["char_id"] == char_id)
    name = unit["display_name"]
    class_id = unit["class_id"]
    pers_map = lines_doc["personality_map"]
    md_dirs = [p for p in MD_ROOT.iterdir() if p.is_dir() and not p.name.startswith("_")]
    top_dirs = [p for p in WEIGHT_ROOT.iterdir() if p.is_dir() and p.name != "魔搭_中文"]
    wdir = match_weight_dir(name, md_dirs) or match_weight_dir(name, top_dirs)
    if not wdir:
        return 2
    ckpts = sorted(wdir.rglob("*.ckpt"))
    pths = sorted(wdir.rglob("*.pth"))
    ref_info = find_ref_audio(wdir)
    if not ckpts or not pths or ref_info is None:
        return 2

    entries = collect_char_entries(char_id, class_id, pers_map[char_id], tts_doc)
    char_ogg_dir = OGG_ROOT / char_id
    char_ogg_dir.mkdir(parents=True, exist_ok=True)
    todo = []
    for item in entries:
        out_ogg = char_ogg_dir / f"{item['id']}.ogg"
        if overwrite or not out_ogg.exists() or out_ogg.stat().st_size < 500:
            todo.append((item, out_ogg))
    if not todo:
        return 0

    ver = detect_version(wdir.name)
    ref_wav, ref_text = ref_info

    os.chdir(str(GSV_ROOT))
    sys.path.insert(0, str(GSV_ROOT))
    sys.path.insert(0, str(GSV_ROOT / "GPT_SoVITS"))

    import soundfile as sf
    from GPT_SoVITS.TTS_infer_pack.TTS import TTS, TTS_Config

    cfg = TTS_Config("GPT_SoVITS/configs/tts_infer.yaml")
    cfg.device = "cuda"
    cfg.is_half = True
    cfg.version = ver
    cfg.t2s_weights_path = str(ckpts[0])
    cfg.vits_weights_path = str(pths[0])
    tts = TTS(cfg)

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp_wav = Path(tmpdir) / "tmp.wav"
        for idx_i, (item, out_ogg) in enumerate(todo):
            req = {
                "text": item["tts"],
                "text_lang": "zh",
                "ref_audio_path": ref_wav,
                "prompt_text": ref_text,
                "prompt_lang": "zh",
                "text_split_method": "cut0",
                "batch_size": 1,
                "parallel_infer": True,
                "speed_factor": 1.0,
                "seed": 100 + idx_i,
            }
            if ver in ("v3", "v4"):
                req["sample_steps"] = 8
            sr = 32000
            audio = None
            for sr_out, audio_out in tts.run(req):
                sr, audio = sr_out, audio_out
            if audio is not None and len(audio) > 0:
                sf.write(str(tmp_wav), audio, sr)
                encode_ogg(tmp_wav, out_ogg)
    return 0


def main():
    parser = argparse.ArgumentParser(description="Batch generate Clover Island bubble TTS OGGs")
    parser.add_argument("--chars", type=str, default="", help="Comma-separated char_ids to process (empty = all)")
    parser.add_argument("--overwrite", action="store_true", help="Regenerate existing OGG files")
    parser.add_argument("--worker", type=str, default="", help="Internal single-character isolated subprocess mode")
    args = parser.parse_args()

    if args.worker:
        sys.exit(run_single_worker(args.worker, args.overwrite))

    filter_chars = {c.strip() for c in args.chars.split(",") if c.strip()} if args.chars else set()

    with open(TTS_JSON, "r", encoding="utf-8") as f:
        tts_doc = json.load(f)
    with open(LINES_JSON, "r", encoding="utf-8") as f:
        lines_doc = json.load(f)
    with open(UNITS_JSON, "r", encoding="utf-8") as f:
        units = json.load(f)["units"]

    pers_map = lines_doc["personality_map"]
    md_dirs = [p for p in MD_ROOT.iterdir() if p.is_dir() and not p.name.startswith("_")]
    top_dirs = [p for p in WEIGHT_ROOT.iterdir() if p.is_dir() and p.name != "魔搭_中文"]

    OUT_ROOT.mkdir(parents=True, exist_ok=True)
    OGG_ROOT.mkdir(parents=True, exist_ok=True)

    progress_path = OUT_ROOT / "progress.json"
    progress = {"completed": {}, "skipped_missing_ref": [], "errors": []}
    if progress_path.exists():
        try:
            with open(progress_path, "r", encoding="utf-8") as f:
                progress = json.load(f)
        except Exception:
            pass
    progress["skipped_missing_ref"] = []
    progress["errors"] = []

    t_global = time.perf_counter()
    total_generated = 0
    total_skipped_existing = 0

    for u_idx, u in enumerate(units, 1):
        char_id = u["char_id"]
        name = u["display_name"]
        class_id = u["class_id"]
        if filter_chars and char_id not in filter_chars:
            continue

        wdir = match_weight_dir(name, md_dirs) or match_weight_dir(name, top_dirs)
        if not wdir:
            progress["skipped_missing_ref"].append({"char_id": char_id, "name": name, "reason": "no_weight_dir"})
            print(f"[{u_idx:02d}/48] SKIP {char_id} ({name}): no weight dir", flush=True)
            continue

        ckpts = sorted(wdir.rglob("*.ckpt"))
        pths = sorted(wdir.rglob("*.pth"))
        ref_info = find_ref_audio(wdir)
        if not ckpts or not pths or ref_info is None:
            progress["skipped_missing_ref"].append({
                "char_id": char_id,
                "name": name,
                "dir": str(wdir),
                "reason": f"ckpt={len(ckpts)} pth={len(pths)} ref={ref_info is not None}",
            })
            print(f"[{u_idx:02d}/48] SKIP {char_id} ({name}): missing ref audio in {wdir.name}", flush=True)
            continue

        entries = collect_char_entries(char_id, class_id, pers_map[char_id], tts_doc)
        char_ogg_dir = OGG_ROOT / char_id
        char_ogg_dir.mkdir(parents=True, exist_ok=True)

        todo_count = 0
        for item in entries:
            out_ogg = char_ogg_dir / f"{item['id']}.ogg"
            if args.overwrite or not out_ogg.exists() or out_ogg.stat().st_size < 500:
                todo_count += 1
            else:
                total_skipped_existing += 1

        ver = detect_version(wdir.name)
        if todo_count == 0:
            char_bytes = sum(p.stat().st_size for p in char_ogg_dir.glob("*.ogg"))
            progress["completed"][char_id] = {
                "name": name,
                "version": ver,
                "lines": len(entries),
                "ogg_mb": round(char_bytes / (1024 * 1024), 2),
                "sec": progress.get("completed", {}).get(char_id, {}).get("sec", 0.0),
            }
            print(f"[{u_idx:02d}/48] DONE (cached) {char_id} ({name}): {len(entries)} lines", flush=True)
            continue

        t_char0 = time.perf_counter()
        print(f"[{u_idx:02d}/48] START {char_id} ({name}) [{ver}] todo={todo_count}/{len(entries)}", flush=True)
        cmd = [sys.executable, str(Path(__file__).resolve()), "--worker", char_id]
        if args.overwrite:
            cmd.append("--overwrite")
        proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
        dt_char = time.perf_counter() - t_char0
        if proc.returncode == 0:
            done_now = sum(1 for p in char_ogg_dir.glob("*.ogg") if p.stat().st_size >= 500)
            total_generated += todo_count
            char_bytes = sum(p.stat().st_size for p in char_ogg_dir.glob("*.ogg"))
            progress["completed"][char_id] = {
                "name": name,
                "version": ver,
                "lines": done_now,
                "ogg_mb": round(char_bytes / (1024 * 1024), 2),
                "sec": round(dt_char, 1),
            }
            print(
                f"[{u_idx:02d}/48] FINISH {char_id} ({name}): {done_now}/{len(entries)} in {dt_char:.1f}s | {char_bytes/(1024*1024):.2f} MB",
                flush=True,
            )
        else:
            tail = (proc.stdout or "").strip().splitlines()[-5:]
            err_msg = " | ".join(tail)
            progress["errors"].append({"char_id": char_id, "name": name, "error": err_msg})
            print(f"[{u_idx:02d}/48] ERROR {char_id} ({name}): {err_msg}", flush=True)

        with open(progress_path, "w", encoding="utf-8") as f:
            json.dump(progress, f, ensure_ascii=False, indent=2)

    elapsed = time.perf_counter() - t_global
    total_ogg_bytes = sum(p.stat().st_size for p in OGG_ROOT.rglob("*.ogg"))
    summary = {
        "completed_chars": len(progress["completed"]),
        "skipped_missing_ref": len(progress["skipped_missing_ref"]),
        "errors": len(progress["errors"]),
        "generated_now": total_generated,
        "cached_skipped": total_skipped_existing,
        "total_ogg_mb": round(total_ogg_bytes / (1024 * 1024), 2),
        "elapsed_min": round(elapsed / 60.0, 2),
    }
    with open(OUT_ROOT / "summary.json", "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)
    print("=== BATCH SUMMARY ===", flush=True)
    print(json.dumps(summary, ensure_ascii=False, indent=2), flush=True)


if __name__ == "__main__":
    main()
