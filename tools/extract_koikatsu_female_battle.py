"""Bake the local CharaStudio battle catalog into one shared Godot clip per motion."""

import argparse
import csv
import hashlib
import json
import math
import re
import shutil
import struct
import sys
import tempfile
from pathlib import Path

import numpy as np


PROJECT = Path(__file__).resolve().parents[1]
ASSET_FOLDER = "assets/animations/koikatsu_battle"
LIBRARY = Path("D:/重要资产/02 动作/03 恋活 RX22")
FPS = 30
ROTATION_ERROR = math.radians(0.18)
POSITION_ERROR = 0.0008
GROUPS = {
    "女 カットイン": ("cutin", "必杀技"),
    "女 格闘A": ("martial_a", "格斗 A"), "女 格闘B": ("martial_b", "格斗 B"),
    "女 気弾": ("aura", "气弹"), "女 片手剣": ("sword", "单手剑"),
    "女 両手剣": ("greatsword", "双手剑"), "女 盾と剣": ("sword_shield", "剑盾"),
    "女 小太刀1": ("dual_blades_1", "小太刀 1"), "女 小太刀2": ("dual_blades_2", "小太刀 2"),
    "女 棒・槍": ("polearm", "棍枪"), "女 槌・鎌": ("hammer_scythe", "锤镰"),
    "女 拳銃1": ("pistol_1", "手枪 1"), "女 拳銃2": ("pistol_2", "手枪 2"),
    "女 ライフル": ("rifle", "步枪"), "女 弓矢": ("bow", "弓箭"),
    "女 魔法杖": ("staff", "魔法杖"), "女 魔法本": ("spellbook", "魔法书"),
    "女 投擲": ("throwing", "投掷"),
}


def arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", type=Path, default=PROJECT / "plans/koikatsu_female_battle_139.csv")
    parser.add_argument("--abdata", type=Path, default=Path("D:/参考资料/KK/[ScrewThisNoise] Koikatsu BetterRepack RX22/abdata"))
    parser.add_argument("--out", type=Path, help="Output directory; a limited run defaults to a temporary directory")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--helpers", type=Path, default=LIBRARY / "指南与脚本/tools")
    parser.add_argument("--unitypy-path", type=Path)
    parser.add_argument("--locomotion-source", type=Path, default=LIBRARY / "Godot 动作/CharaStudio 待机步行跑步")
    args = parser.parse_args()
    if args.limit is not None and args.limit < 1:
        parser.error("--limit must be positive")
    if args.out is None:
        args.out = Path(tempfile.mkdtemp(prefix="kk-battle-")) if args.limit else PROJECT / ASSET_FOLDER
    return args


def resource_prefix(out):
    try:
        return "res://" + out.resolve().relative_to(PROJECT).as_posix()
    except ValueError:
        return "res://" + ASSET_FOLDER


def bake_worlds(nodes, path_to_bone, tree, times, decode_streams):
    """Evaluate the Unity transform channels against the common female rest rig."""
    data = tree["m_MuscleClip"]["m_Clip"]["data"]
    streamed, dense, constant = (data[k] for k in ("m_StreamedClip", "m_DenseClip", "m_ConstantClip"))
    streamed_count, dense_count = streamed["curveCount"], dense["m_CurveCount"]
    streams = decode_streams(streamed, streamed_count)
    dense_raw = np.asarray(dense["m_SampleArray"], dtype=float).reshape(dense["m_FrameCount"], dense_count)
    columns = np.empty((len(times), streamed_count + dense_count + len(constant["data"])))
    for i, keys in enumerate(streams):
        if not keys:
            raise ValueError(f"empty streamed curve {i}")
        start = np.asarray([key[0] for key in keys])
        coeffs = np.asarray([key[1] for key in keys])
        segment = np.clip(np.searchsorted(start, times + 1e-7, side="right") - 1, 0, len(start) - 1)
        elapsed = np.where(np.isfinite(start[segment]), np.maximum(0, times - start[segment]), 0)
        a, b, c, d = coeffs[segment].T
        columns[:, i] = ((a * elapsed + b) * elapsed + c) * elapsed + d
    if dense_count:
        frame = np.clip((times - dense["m_BeginTime"]) * dense["m_SampleRate"], 0, len(dense_raw) - 1)
        left = frame.astype(int)
        fraction = (frame - left)[:, None]
        right = np.minimum(left + 1, len(dense_raw) - 1)
        columns[:, streamed_count:streamed_count + dense_count] = dense_raw[left] * (1 - fraction) + dense_raw[right] * fraction
    columns[:, streamed_count + dense_count:] = constant["data"]

    positions, rotations, scales = [
        np.broadcast_to([node[key] for node in nodes], (len(times), len(nodes), width)).copy().astype(float)
        for key, width in (("pos", 3), ("rot", 4), ("scl", 3))
    ]
    channel = 0
    for binding in tree["m_ClipBindingConstant"]["genericBindings"]:
        attribute = binding["attribute"]
        is_transform = binding.get("typeID", 4) == 4
        width = {1: 3, 2: 4, 3: 3, 4: 3}.get(attribute, 1) if is_transform else 1
        index = path_to_bone.get(binding["path"])
        if is_transform and index is not None:
            values = columns[:, channel:channel + width]
            if attribute == 1:
                positions[:, index] = values
            elif attribute == 2:
                rotations[:, index] = values
            elif attribute == 3:
                scales[:, index] = values
            elif attribute == 4:
                rotations[:, index] = euler_zxy(values)
        channel += width
    if channel != columns.shape[1]:
        raise ValueError(f"binding count {channel} differs from curve count {columns.shape[1]}")
    positions[:, :, 0] *= -1
    rotations[:, :, 1:3] *= -1
    rotations /= np.maximum(np.linalg.norm(rotations, axis=-1, keepdims=True), 1e-12)
    x, y, z, w = rotations.transpose(2, 0, 1)
    local = np.empty((len(times), len(nodes), 4, 4))
    local[:, :, :3, :3] = np.stack((1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w),
                                   2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w),
                                   2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)), axis=-1).reshape(len(times), len(nodes), 3, 3)
    local[:, :, :3, :3] *= scales[:, :, None, :]
    local[:, :, :3, 3] = positions
    local[:, :, 3, :] = (0, 0, 0, 1)
    for index, node in enumerate(nodes):
        parent = node["parent"]
        if parent >= 0:
            local[:, index] = local[:, parent] @ local[:, index]
    if not np.isfinite(local).all():
        raise ValueError("non-finite evaluated transform")
    return local


def euler_zxy(values):
    x, y, z = np.radians(values * 0.5).T
    sx, sy, sz, cx, cy, cz = np.sin(x), np.sin(y), np.sin(z), np.cos(x), np.cos(y), np.cos(z)
    return np.column_stack((cy*sx*cz + sy*cx*sz, sy*cx*cz - cy*sx*sz,
                            cy*cx*sz - sy*sx*cz, cy*cx*cz + sy*sx*sz))


def key_indices(times, values, rotation):
    """Drop interpolable keys while bounding reconstructed angular or position error."""
    final = len(times) - 1
    if rotation:
        static = np.min(np.abs(values @ values[0])) > math.cos(ROTATION_ERROR / 2)
    else:
        static = np.max(np.linalg.norm(values - values[0], axis=1)) < POSITION_ERROR
    if static:
        return [0]

    keep = {0, final}
    pending = [(0, final)]
    while pending:
        left, right = pending.pop()
        if right - left < 2:
            continue
        weight = (times[left + 1:right] - times[left]) / (times[right] - times[left])
        a, b = values[left], values[right]
        actual = values[left + 1:right]
        if rotation:
            dot = float(a @ b)
            if dot < 0:
                dot, b = -dot, -b
            angle = math.acos(min(1, dot))
            if angle > 1e-4:
                expected = (np.sin((1 - weight) * angle)[:, None] * a + np.sin(weight * angle)[:, None] * b) / math.sin(angle)
            else:
                expected = a + weight[:, None] * (b - a)
                expected /= np.linalg.norm(expected, axis=1, keepdims=True)
            error = 1 - np.abs(np.sum(actual * expected, axis=1))
            threshold = 1 - math.cos(ROTATION_ERROR / 2)
        else:
            expected = a + weight[:, None] * (b - a)
            error = np.linalg.norm(actual - expected, axis=1)
            threshold = POSITION_ERROR
        worst = int(np.argmax(error))
        if error[worst] > threshold:
            middle = left + 1 + worst
            keep.add(middle)
            pending.extend(((left, middle), (middle, right)))
    return sorted(keep)


def write_resource(path, times, poses, rest_world, name_map, bone_map, provenance, loop, quaternion):
    pelvis = name_map["cf_j_waist02"]
    height = float(rest_world[pelvis][1, 3])
    if height <= 0.1:
        raise ValueError("invalid reference pelvis height")
    lines = [
        '[gd_resource type="Animation" format=3]', '', '[resource]',
        f'resource_name = "{path.stem}"', f"length = {times[-1]:.9g}", f"step = {1 / FPS:.9g}",
        f"loop_mode = {int(loop)}", "metadata/shared_humanoid_schema = 1", f"metadata/reference_height = {height:.9g}",
        f"metadata/source = {json.dumps(provenance, ensure_ascii=False)}",
        'metadata/rotation_space = "skeleton_world_rest_delta"',
        'metadata/translation_space = "physical_pelvis_rest_delta_metres"',
    ]

    def write_track(track, semantic, values, rotation):
        kept = key_indices(times, values, rotation)
        data = np.column_stack((times[kept], np.ones(len(kept)), values[kept])).ravel()
        text = ", ".join(f"{v:.8g}" for v in data)
        kind = "rotation_3d" if rotation else "position_3d"
        lines.extend((f'tracks/{track}/type = "{kind}"', f'tracks/{track}/path = NodePath("GeneralSkeleton:{semantic}")',
                      f"tracks/{track}/interp = 1", f"tracks/{track}/loop_wrap = false",
                      f"tracks/{track}/keys = PackedFloat32Array({text})"))
        return len(kept)

    keys = 0
    for track, (semantic, bone) in enumerate(bone_map.items()):
        index = name_map[bone]
        deltas = poses[:, index, :3, :3] @ np.linalg.inv(rest_world[index][:3, :3])
        values = np.asarray([quaternion(delta) for delta in deltas])
        values /= np.linalg.norm(values, axis=1, keepdims=True)
        for index in range(1, len(values)):
            if values[index - 1] @ values[index] < 0:
                values[index] *= -1
        keys += write_track(track, semantic, values, True)
    keys += write_track(len(bone_map), "Hips", poses[:, pelvis, :3, 3] - rest_world[pelvis][:3, 3], False)
    atomic_text(path, "\n".join(lines) + "\n")
    return keys


def atomic_text(path, text):
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(text, encoding="utf-8")
    temporary.replace(path)


def locomotion_entries(args, prefix):
    path = args.out / "locomotion"
    path.mkdir(parents=True, exist_ok=True)
    for name, title in (("idle", "待机"), ("walk", "步行"), ("run", "跑步")):
        file_name = f"koikatsu_{name}.tres"
        source = args.locomotion_source / file_name
        original = source.read_text(encoding="utf-8-sig")
        length = float(re.search(r"^length = ([\d.eE+-]+)$", original, re.M)[1])
        shutil.copyfile(source, path / file_name)
        clip = re.search(r" ([\w]+) PathID (-?\d+)", original)
        yield {"id": name, "category": "locomotion", "category_cn": "基础走跑", "display_name": title,
               "clip_name": clip[1], "path_id": clip[2], "duration": length, "fps": FPS,
               "tres_path": f"{prefix}/locomotion/{file_name}", "loop_recommended": True}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    sys.dont_write_bytecode = True
    args = arguments()
    sys.path.insert(0, str(args.helpers))
    if args.unitypy_path:
        sys.path.insert(0, str(args.unitypy_path))
    from import_koikatsu_selected_20 import BONE_MAP, UnityPy, decode_streamed_clip, load_prefab
    from build_motion_review import quaternion

    with args.csv.open(encoding="utf-8-sig", newline="") as file:
        rows = list(csv.DictReader(file))[:args.limit]
    args.out.mkdir(parents=True, exist_ok=True)
    prefix = resource_prefix(args.out)
    base = UnityPy.load(str(args.abdata / "chara/oo_base.unity3d"))
    nodes, hashes, names, rest = load_prefab(base, {obj.path_id: obj for obj in base.objects}, "p_cf_body_bone")
    entries = list(locomotion_entries(args, prefix))
    bundles = {}
    errors = []
    total_bytes = total_keys = dense_keys = 0
    for row in rows:
        try:
            category = row["分类"]
            slug, title = GROUPS[category]
            path_id = int(row["Unity PathID（文本）"].removeprefix("ID "))
            bundle_name = row["动画包（相对 abdata）"]
            if bundle_name not in bundles:
                file = args.abdata / bundle_name
                env = UnityPy.load(str(file))
                index = {obj.path_id: obj for obj in env.objects if obj.type.name == "AnimationClip"}
                bundles[bundle_name] = (env, index, hashlib.sha256(file.read_bytes()).hexdigest())
            _, index, checksum = bundles[bundle_name]
            tree = index[path_id].read_typetree()
            clip = row["AnimationClip"]
            if tree["m_Name"] != clip:
                raise ValueError(f"PathID identifies {tree['m_Name']}, expected {clip}")
            settings = tree["m_MuscleClip"]
            start = settings["m_StartTime"]
            length = settings["m_StopTime"] - start
            if not math.isfinite(length) or length <= 0:
                raise ValueError(f"invalid duration {length}")
            times = np.linspace(0, length, max(2, round(length * FPS) + 1))
            poses = bake_worlds(nodes, hashes, tree, times + start, decode_streamed_clip)
            identifier = f"{slug}_{int(row['条目ID']):02d}"
            path = args.out / f"kk_battle_{identifier}_{re.sub(r'[^a-z0-9]+', '_', clip.lower()).strip('_')}.tres"
            loop = row["原始显示名"] == "防御" and bool(settings["m_LoopTime"])
            provenance = f"Koikatsu RX22 {bundle_name} {clip} PathID {path_id} SHA256 {checksum}"
            keys = write_resource(path, times, poses, rest, names, BONE_MAP, provenance, loop, quaternion)
            total_keys += keys
            dense_keys += len(times) * (len(BONE_MAP) + 1)
            total_bytes += path.stat().st_size
            entries.append({"id": identifier, "category": category, "category_cn": title,
                            "display_name": row["原始显示名"], "clip_name": clip, "path_id": str(path_id),
                            "duration": length, "fps": FPS, "tres_path": f"{prefix}/{path.name}",
                            "loop_recommended": loop, "source_bundle": bundle_name, "controller": row["控制器"],
                            "state": row["状态"], "prop": row["附加道具资源"]})
            print(f"OK {identifier} {clip} {length:.3f}s {keys} keys", flush=True)
        except (KeyError, ValueError, OSError, IndexError, struct.error) as exc:
            errors.append({"category": row["分类"], "clip_name": row["AnimationClip"], "error": str(exc)})
            print(f"FAILED {row['AnimationClip']} {exc}", flush=True)

    report = {"schema": 1, "battle_expected": len(rows), "battle_exported": len(entries) - 3,
              "locomotion_count": 3, "battle_bytes": total_bytes, "keys_retained": total_keys,
              "keys_before_reduction": dense_keys, "errors": errors, "clips": entries}
    manifest_name = "manifest.preview.json" if args.limit and (args.out / "manifest.json").exists() else "manifest.json"
    atomic_text(args.out / manifest_name, json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(f"Exported {report['battle_exported']}/{len(rows)} clips; {total_bytes:,} bytes, {total_keys:,}/{dense_keys:,} keys.")
    print(f"Manifest: {args.out / manifest_name}")
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
