#!/usr/bin/env python3
"""Extract real VMD facial morph tracks from selected Public MMD motions into VRM 1.0 JSON."""
import json
import os
import struct
import sys

MANIFEST_PATH = r"D:\重要资产\02 动作\02 公开 MMD\Godot 已选库\mmd_selected\manifest.json"
VMD_ROOT = r"D:\重要资产\02 动作\02 公开 MMD\原始动作\Public R-18 Motions"
OUTPUT_PATH = r"D:\角色卡\自走棋\色色自走棋\data\autochess\mmd_vmd_expressions.json"

# Map Japanese / English MMD morph names -> (vrm_channel, scale_factor)
MORPH_MAP = {
    # Blink / Eyes
    "まばたき": ("blink", 1.0),
    "まばたき２": ("blink", 0.9),
    "まばたき2": ("blink", 0.9),
    "Blink": ("blink", 1.0),
    "Close": ("blink", 1.0),
    "ウィンク": ("blinkLeft", 1.0),
    "ウィンク２": ("blinkLeft", 1.0),
    "Wink": ("blinkLeft", 1.0),
    "ウィンク右": ("blinkRight", 1.0),
    "ｳｨﾝｸ２右": ("blinkRight", 1.0),
    "Wink R": ("blinkRight", 1.0),
    # Mouth Vowels (gentle restrained scaling)
    "あ": ("aa", 0.72),
    "あ２": ("aa", 0.72),
    "Ah": ("aa", 0.72),
    "Aha": ("aa", 0.72),
    "Hah": ("aa", 0.68),
    "ワ": ("aa", 0.65),
    "い": ("ih", 0.65),
    "い１": ("ih", 0.65),
    "い２": ("ih", 0.65),
    "Clench teeth": ("ih", 0.55),
    "う": ("ou", 0.72),
    "Narrow mouth": ("ou", 0.65),
    "え": ("ee", 0.65),
    "えー": ("ee", 0.65),
    "お": ("oh", 0.75),
    "Oh": ("oh", 0.75),
    # Emotions (outer-cool / restrained aesthetic caps applied afterward)
    "にやり": ("happy", 0.65),
    "にやり２": ("happy", 0.65),
    "笑い": ("happy", 0.75),
    "喜び": ("happy", 0.70),
    "Tender Look": ("relaxed", 0.75),
    "なごみ": ("relaxed", 0.75),
    "じと目": ("relaxed", 0.65),
    "困る": ("sad", 0.45),
    "Nervous": ("sad", 0.42),
    "への字": ("sad", 0.40),
    "悲しい": ("sad", 0.40),
    "怒り": ("angry", 0.50),
    "怒り眉": ("angry", 0.50),
    "Angry mouth": ("angry", 0.45),
    "びっくり": ("surprised", 0.50),
    "驚かす": ("surprised", 0.48),
    # Gaze
    "下": ("lookDown", 0.65),
    "下左": ("lookDown", 0.55),
    "下右": ("lookDown", 0.55),
    "上": ("lookUp", 0.65),
    # Optional Blush
    "頬染め": ("blush", 0.85),
    "照れ": ("blush", 0.85),
    "照れ2": ("blush", 0.85),
    "赤面": ("blush", 0.85),
    "Blush": ("blush", 0.85),
}

CHANNEL_CAPS = {
    "blink": 1.0,
    "blinkLeft": 1.0,
    "blinkRight": 1.0,
    "aa": 0.62,
    "ih": 0.52,
    "ou": 0.62,
    "ee": 0.52,
    "oh": 0.65,
    "happy": 0.58,
    "relaxed": 0.70,
    "sad": 0.36,
    "angry": 0.42,
    "surprised": 0.40,
    "lookDown": 0.65,
    "lookUp": 0.65,
    "blush": 0.85,
}


def read_vmd_morphs(path, f0, f1):
    with open(path, "rb") as f:
        header = f.read(30)
        if not header.startswith(b"Vocaloid Motion Data"):
            return {}
        f.read(20)
        bone_count = struct.unpack("<I", f.read(4))[0]
        f.seek(bone_count * 111, 1)
        morph_count = struct.unpack("<I", f.read(4))[0]
        # channel -> {frame: max_weight}
        channels = {}
        for _ in range(morph_count):
            name_raw = f.read(15)
            frame, weight = struct.unpack("<If", f.read(8))
            if frame < f0 or frame > f1:
                continue
            name = name_raw.split(b"\x00", 1)[0].decode("shift_jis", errors="replace")
            mapped = MORPH_MAP.get(name)
            if not mapped:
                continue
            ch, scale = mapped
            cap = CHANNEL_CAPS[ch]
            val = max(0.0, min(cap, float(weight) * scale))
            rel_frame = frame - f0
            bucket = channels.setdefault(ch, {})
            if rel_frame not in bucket or val > bucket[rel_frame]:
                bucket[rel_frame] = val
    return channels


def simplify_track(points, eps=0.025):
    """Douglas-Peucker simplification on time and weight pairs to keep JSON compact and smooth."""
    if len(points) <= 2:
        return points
    t0, v0 = points[0]
    t1, v1 = points[-1]
    dt = max(1e-6, t1 - t0)
    max_err = -1.0
    max_idx = -1
    for i in range(1, len(points) - 1):
        ti, vi = points[i]
        interp = v0 + (v1 - v0) * ((ti - t0) / dt)
        err = abs(vi - interp)
        if err > max_err:
            max_err = err
            max_idx = i
    if max_err > eps:
        left = simplify_track(points[: max_idx + 1], eps)
        right = simplify_track(points[max_idx:], eps)
        return left[:-1] + right
    return [points[0], points[-1]]


def main():
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)

    tracks_out = {}
    extracted_count = 0
    total_keys = 0

    for pack in manifest.get("packs", []):
        f0 = int(pack.get("frame_start", 0))
        f1 = int(pack.get("frame_end", 999999))
        duration = round(float(pack.get("duration", (f1 - f0) / 30.0)), 4)
        source_tracks = pack.get("source_tracks", [])
        roles = pack.get("roles", [])
        for idx, role in enumerate(roles):
            if idx >= len(source_tracks):
                continue
            motion_path = str(role.get("motion", ""))
            basename = os.path.splitext(os.path.basename(motion_path))[0]
            vmd_rel = source_tracks[idx].get("file", "")
            vmd_path = os.path.join(VMD_ROOT, vmd_rel)
            if not basename or not os.path.exists(vmd_path):
                continue
            raw_channels = read_vmd_morphs(vmd_path, f0, f1)
            compact_channels = {}
            for ch, frame_map in sorted(raw_channels.items()):
                pts = [(round(fr / 30.0, 3), round(val, 3)) for fr, val in sorted(frame_map.items())]
                if not any(v > 0.015 for _, v in pts):
                    continue
                simplified = simplify_track(pts, eps=0.025)
                compact_channels[ch] = [[t, v] for t, v in simplified]
                total_keys += len(simplified)
            if compact_channels:
                tracks_out[basename] = {
                    "duration": duration,
                    "source_vmd": vmd_rel,
                    "channels": compact_channels,
                }
                extracted_count += 1

    payload = {
        "schema": 1,
        "fps": 30,
        "track_count": extracted_count,
        "tracks": tracks_out,
    }
    os.makedirs(os.path.dirname(OUTPUT_PATH), exist_ok=True)
    with open(OUTPUT_PATH, "w", encoding="utf-8") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))

    size_kb = os.path.getsize(OUTPUT_PATH) / 1024.0
    print(f"Extracted {extracted_count} MMD VMD expression tracks ({total_keys} keyframes, {size_kb:.1f} KB) -> {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
