"""Extract 23 curated Koikatsu BetterRepack RX22 H animations into
res://assets/animations/paired_motion_review/motions/ and append them
to res://assets/animations/paired_motion_review/catalog.json.
"""
import csv
import hashlib
import json
import pathlib
import sys
import types

import numpy as np

PROJECT = pathlib.Path(__file__).resolve().parents[1]
HELPERS = pathlib.Path(r"D:\重要资产\02 动作\03 恋活 RX22\指南与脚本\tools")
sys.path.insert(0, str(HELPERS))
sys.path.insert(0, r"C:\Users\PC\AppData\Local\Temp\prism-unitypy")
sys.modules.setdefault("etcpak", types.ModuleType("etcpak"))

from import_koikatsu_selected_20 import (  # noqa: E402
    FPS,
    FRAME_COUNT,
    KK_ABDATA,
    UnityPy,
    eval_clip_worlds,
    load_prefab,
    write_kk_clip,
)

KK_CSV = pathlib.Path(r"D:\重要资产\02 动作\03 恋活 RX22\完整索引与提取示例\游戏内动作索引.csv")
REVIEW_DIR = PROJECT / "assets/animations/paired_motion_review"
MOTIONS_DIR = REVIEW_DIR / "motions"
CATALOG_PATH = REVIEW_DIR / "catalog.json"

PROFILES = {
    "keqing": ("角色 A · 刻晴", "res://assets/characters/vrm_roster/keqing/keqing.vrm"),
    "ganyu": ("角色 B · 甘雨", "res://assets/characters/vrm_roster/ganyu/ganyu.vrm"),
    "huahuo": ("角色 C · 花火", "res://assets/characters/vrm_roster/huahuo/huahuo.vrm"),
}

SPECS = [
    # 1. Solo Masturbation (4)
    {
        "slug": "isu_onani", "table": "animationinfo_03", "id": "1", "raw_name": "椅子オナニー",
        "title_zh": "椅子坐姿自慰展示", "category": "solo", "category_zh": "单人展示",
        "prop_needed": "椅子 / 沙发（座高 ~0.42m）",
        "desc": "端坐于椅子或沙发上大方进行的单人自慰展示循环，契合休息大厅与二层沙发观战台。",
        "roles_desc": {"A": "展示女方 - 坐姿自然展开双腿进行自慰展示"},
    },
    {
        "slug": "tachi_onani", "table": "animationinfo_03", "id": "2", "raw_name": "立ちオナニー",
        "title_zh": "站立自慰展示", "category": "solo", "category_zh": "单人展示",
        "prop_needed": "地面（站立展示）",
        "desc": "无需家具即可在商店站台或棋盘 Tick 间隙随时触发的站立自慰展示。",
        "roles_desc": {"A": "展示女方 - 站姿微屈膝进行自慰展示"},
    },
    {
        "slug": "shower_onani", "table": "animationinfo_03", "id": "4", "raw_name": "シャワーオナニー",
        "title_zh": "淋浴自慰展示", "category": "solo", "category_zh": "单人展示",
        "prop_needed": "B1 复活 SPA 淋浴区 / 墙面",
        "desc": "专为 B1 海面复活 SPA 淋浴区打造的单人扶墙淋浴自慰展示。",
        "roles_desc": {"A": "展示女方 - 倚墙接受水流冲刷并自慰"},
    },
    {
        "slug": "kado_onani", "table": "animationinfo_03", "id": "0", "raw_name": "角オナニー",
        "title_zh": "桌角摩擦自慰", "category": "solo", "category_zh": "单人展示",
        "prop_needed": "餐桌 / 书桌边缘",
        "desc": "倚靠餐桌或套房书桌边缘轻柔摩擦的单人展示动作。",
        "roles_desc": {"A": "展示女方 - 俯身倚靠桌角轻柔摆腰摩擦"},
    },
    # 2. Island Pool & Railing Specials (4)
    {
        "slug": "pool_paizuri", "table": "animationinfo_01", "id": "48", "raw_name": "プールパイズリ",
        "title_zh": "泳池水中乳交", "category": "foreplay", "category_zh": "前戏侍奉",
        "prop_needed": "B1 复活 SPA 池 / L2 露天圆池",
        "desc": "专为 B1 复活 SPA 池与 L2 露天圆池打造的浅水区贴身乳交侍奉。",
        "roles_desc": {"A": "侍奉女方 - 池水中紧贴对方身前夹胸侍奉", "B": "受役男方 (竿役) - 池边站立承接水中乳交"},
    },
    {
        "slug": "pool_back", "table": "animationinfo_02", "id": "20", "raw_name": "プールバック",
        "title_zh": "泳池扶边后背位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "B1 复活 SPA 池 / L2 露天圆池池沿",
        "desc": "双手扶着泳池边缘在水中进行的后背位体位，完美适配海岛圆池。",
        "roles_desc": {"A": "受役女方 - 双手扶池沿俯身翘臀承接", "B": "施力男方 (竿役) - 水中扶腰后入律动"},
    },
    {
        "slug": "fence_back", "table": "animationinfo_02", "id": "21", "raw_name": "フェンス後背位",
        "title_zh": "海景扶栏杆后背位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "L1/L2 海景玻璃护栏 / 棋盘护栏",
        "desc": "双手扶握玻璃护栏面向大海进行的站立后背位，适配整圈海景露台。",
        "roles_desc": {"A": "受役女方 - 双手抓紧玻璃护栏俯身承接", "B": "施力男方 (竿役) - 身后扶腰推入"},
    },
    {
        "slug": "fence_ekiben", "table": "animationinfo_02", "id": "22", "raw_name": "フェンス掴まり駅弁",
        "title_zh": "扶栏杆凌空抱起位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "L1/L2 海景玻璃护栏",
        "desc": "背靠海景玻璃护栏双手抓栏借力的凌空抱起体位，极具海岛露台视觉张力。",
        "roles_desc": {"A": "受役女方 - 背倚护栏双腿盘腰凌空承接", "B": "施力男方 (竿役) - 托臀借护栏支撑律动"},
    },
    # 3. Daily Groping / Caress (4)
    {
        "slug": "tachi_aibu", "table": "animationinfo_00", "id": "0", "raw_name": "立ち愛撫",
        "title_zh": "站姿日常把玩爱抚", "category": "intimate_daily", "category_zh": "日常贴贴",
        "prop_needed": "地面（站立任意区域）",
        "desc": "商店验货、走廊偶遇或棋盘 Tick 间隙随时进行的站立轻度把玩与爱抚。",
        "roles_desc": {"A": "受役女方 - 站立微颤配合把玩", "B": "主导方 - 站立正面轻柔把玩爱抚"},
    },
    {
        "slug": "aomuke_aibu", "table": "animationinfo_00", "id": "1", "raw_name": "仰向け愛撫",
        "title_zh": "仰卧把玩爱抚", "category": "intimate_daily", "category_zh": "日常贴贴",
        "prop_needed": "大床 / 棋盘地面",
        "desc": "适合 L2 共享套房大床或战败倒地棋子的仰卧全身把玩与前戏挑逗。",
        "roles_desc": {"A": "受役女方 - 仰卧自然舒展承受把玩", "B": "主导方 - 俯身在侧轻柔爱抚"},
    },
    {
        "slug": "isu_aibu", "table": "animationinfo_00", "id": "3", "raw_name": "椅子座り愛撫",
        "title_zh": "坐姿沙发把玩爱抚", "category": "intimate_daily", "category_zh": "日常贴贴",
        "prop_needed": "L1 休息沙发 / L2 观战沙发 / 椅子",
        "desc": "坐于休息大厅或二层观战沙发上的轻松日常把玩互动。",
        "roles_desc": {"A": "受役女方 - 端坐沙发微仰承接把玩", "B": "主导方 - 俯身在旁轻柔把玩"},
    },
    {
        "slug": "kabe_back_aibu", "table": "animationinfo_00", "id": "6", "raw_name": "壁バック愛撫",
        "title_zh": "靠墙背后把玩爱抚", "category": "intimate_daily", "category_zh": "日常贴贴",
        "prop_needed": "墙面 / 廊柱 / 落地窗边",
        "desc": "在走廊柱旁或落地窗边从背后环抱进行的轻度把玩与调情。",
        "roles_desc": {"A": "受役女方 - 扶墙站立承受背后把玩", "B": "主导方 - 从背后贴近环抱爱抚"},
    },
    # 4. 3P Harem & Pure Yuri (6)
    {
        "slug": "guawase", "table": "animationinfo_05", "id": "0", "raw_name": "具合わせ",
        "title_zh": "双人磨豆腐纯百合", "category": "yuri", "category_zh": "百合互动",
        "prop_needed": "大床 / 地面 / 软垫",
        "desc": "两位少女面对面交叠双腿贴合摩擦的经典纯百合互动循环。",
        "roles_desc": {"A": "百合女方 A - 坐卧张腿贴合律动", "B": "百合女方 B - 相对交叠双腿同步摩擦"},
    },
    {
        "slug": "w_fera", "table": "animationinfo_06", "id": "0", "raw_name": "Wフェラ",
        "title_zh": "3P 双人 W 口交", "category": "threesome", "category_zh": "多人协同",
        "prop_needed": "地面 / 大床 / 沙发前",
        "desc": "两位侍奉役左右协同进行 W 口交舔舐的经典后宫侍奉循环。",
        "roles_desc": {"A": "侍奉女方 A - 左侧俯身舔舐侍奉", "B": "受役男方 (竿役) - 居中坐姿享受双人侍奉", "C": "侍奉女方 B - 右侧协同含吮"},
    },
    {
        "slug": "munemomare_tekoki", "table": "animationinfo_08", "id": "0", "raw_name": "胸揉まれ手コキ",
        "title_zh": "3P 揉胸加手交日常侍奉", "category": "threesome", "category_zh": "多人协同",
        "prop_needed": "休息大厅 / 大床",
        "desc": "完美还原标准日常侍奉：一人揉胸辅助挑逗、一人同步手交侍奉。",
        "roles_desc": {"A": "侍奉女方 A - 专注手交同时承受揉胸", "B": "受役男方 (竿役) - 承接手交侍奉", "C": "辅助女方 B - 从侧后方揉捏把玩乳房"},
    },
    {
        "slug": "fera_and_tekoki", "table": "animationinfo_08", "id": "2", "raw_name": "フェラ＆手コキ",
        "title_zh": "3P 口交加手交协同侍奉", "category": "threesome", "category_zh": "多人协同",
        "prop_needed": "地面 / 沙发前",
        "desc": "两位侍奉役分工配合，一人专注口交、一人同步手交的高密度侍奉。",
        "roles_desc": {"A": "侍奉女方 A - 主力口交吞吐", "B": "受役男方 (竿役) - 居中享受双线侍奉", "C": "辅助女方 B - 在侧配合手交刺激"},
    },
    {
        "slug": "back_and_fera", "table": "animationinfo_09", "id": "2", "raw_name": "バック＆フェラ",
        "title_zh": "3P 后背位加口交串烧", "category": "threesome", "category_zh": "多人协同",
        "prop_needed": "大床 / 棋盘战后",
        "desc": "战后庆功与肉宴王牌 3P 体位：后背位本番的同时前方协同口交。",
        "roles_desc": {"A": "受役女方 A - 俯身承接后背位同时口交", "B": "施力男方 (竿役) - 身后扶腰后背位推进", "C": "协同角色 B - 前方配合口部互动"},
    },
    {
        "slug": "kouhai_teman", "table": "animationinfo_07", "id": "2", "raw_name": "後背位手マン",
        "title_zh": "3P 后背位加辅助挑逗", "category": "threesome", "category_zh": "多人协同",
        "prop_needed": "大床 / 地面",
        "desc": "后背位进行的同时由第三位姬友在旁手指挑逗辅助的 3P 协同动作。",
        "roles_desc": {"A": "受役女方 A - 跪趴承接双重刺激", "B": "施力男方 (竿役) - 后背位律动", "C": "辅助女方 B - 在侧伸手挑逗辅助"},
    },
    # 5. Bench/Chair Oral & Classic Intercourse Fill-ins (5)
    {
        "slug": "bench_fera", "table": "animationinfo_01", "id": "51", "raw_name": "ベンチフェラ",
        "title_zh": "长椅／沙发侧身口交", "category": "oral", "category_zh": "口交侍奉",
        "prop_needed": "L1 休息长沙发 / L2 观战沙发",
        "desc": "专为长沙发与观战长椅打造的侧身俯头口交侍奉循环。",
        "roles_desc": {"A": "侍奉女方 - 侧身俯卧长椅上专注口交", "B": "受役男方 (竿役) - 靠坐长椅放松享受"},
    },
    {
        "slug": "isu_nohand_sakiname", "table": "animationinfo_01", "id": "22", "raw_name": "椅子ノーハンド先舐め",
        "title_zh": "坐姿无手轻舔前端", "category": "oral", "category_zh": "口交侍奉",
        "prop_needed": "椅子 / 沙发",
        "desc": "双手背在身后仅用舌尖轻嘬挑逗的优雅慢玩口交前戏。",
        "roles_desc": {"A": "侍奉女方 - 跪于椅前双手不扶、舌尖轻舔", "B": "受役男方 (竿役) - 端坐椅上承受慢玩挑逗"},
    },
    {
        "slug": "kaikyaku_seijoui", "table": "animationinfo_02", "id": "1", "raw_name": "開脚正常位",
        "title_zh": "开脚正常位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "大床 / 棋盘地面",
        "desc": "双腿大幅敞开的经典正常位，适合棋盘战败结算与套房大床。",
        "roles_desc": {"A": "受役女方 - 仰卧大幅开脚承接", "B": "施力男方 (竿役) - 俯身正面律动"},
    },
    {
        "slug": "sokui", "table": "animationinfo_02", "id": "6", "raw_name": "側位",
        "title_zh": "慵懒侧卧位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "L2 共享套房大床",
        "desc": "轻松温柔的侧卧位循环，适合战后套房休息时段的温存氛围。",
        "roles_desc": {"A": "受役女方 - 侧卧微抬一腿承接", "B": "施力男方 (竿役) - 侧身贴合轻柔律动"},
    },
    {
        "slug": "tsukue_back", "table": "animationinfo_02", "id": "14", "raw_name": "机バック",
        "title_zh": "扶桌后背位", "category": "intercourse", "category_zh": "本番性爱",
        "prop_needed": "L1 全海景餐厅长桌 / 套房书桌",
        "desc": "上半身伏在餐桌或书桌边缘的后背位体位，契合海景餐厅与套房书桌。",
        "roles_desc": {"A": "受役女方 - 伏身桌沿翘臀承接", "B": "施力男方 (竿役) - 桌后扶腰律动"},
    },
]

PREFERRED_STATES = [
    "M_WLoop1", "WLoop", "WLoop1", "M_SLoop1", "SLoop",
    "A_WLoop", "K_Touch", "M_Touch", "MLoop", "Idle",
]


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    MOTIONS_DIR.mkdir(parents=True, exist_ok=True)

    env_base = UnityPy.load(str(KK_ABDATA / "chara/oo_base.unity3d"))
    objs_base = {o.path_id: o for o in env_base.objects}
    prefabs = {
        "male": load_prefab(env_base, objs_base, "p_cm_body_00"),
        "female": load_prefab(env_base, objs_base, "p_cf_body_bone"),
    }

    rows_by_key = {}
    with KK_CSV.open("r", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            rows_by_key[(r["分类表"], r["条目ID"], r["原始显示名"])] = r

    bundle_cache = {}

    def get_bundle(rel):
        if rel not in bundle_cache:
            bundle_cache[rel] = UnityPy.load(str(KK_ABDATA / rel))
        return bundle_cache[rel]

    def list_controller_clips(act_bundle, act_ctrl):
        env_b = get_bundle(act_bundle)
        objs_b = {o.path_id: o for o in env_b.objects}
        found = {}
        for o in env_b.objects:
            if o.type.name == "AnimatorOverrideController":
                d = o.read()
                if d.m_Name == act_ctrl:
                    for ov in d.m_Clips:
                        orig = ov.m_OriginalClip.read().m_Name
                        wc = ov.m_OverrideClip.read()
                        found[orig] = (objs_b[wc.path_id].read_typetree(), wc.path_id)
            elif o.type.name == "AnimatorController":
                d = o.read()
                if d.m_Name == act_ctrl:
                    for cp in d.m_AnimationClips:
                        c = cp.read()
                        found[c.m_Name] = (objs_b[c.path_id].read_typetree(), c.path_id)
        return found

    def pick_common_state(role_clips_list):
        common = set(role_clips_list[0].keys())
        for rc in role_clips_list[1:]:
            common &= set(rc.keys())
        for st in PREFERRED_STATES:
            if st in common:
                return st
        for st in sorted(common):
            if "loop" in st.lower() or "touch" in st.lower():
                return st
        if common:
            return sorted(common)[0]
        # Fallback: pick independently per role if state names differ
        return None

    times = np.linspace(0.0, (FRAME_COUNT - 1) / FPS, FRAME_COUNT)
    new_packs = []
    new_entries = []
    total_bytes = 0
    failed = []

    for spec in SPECS:
        key = (spec["table"], spec["id"], spec["raw_name"])
        if key not in rows_by_key:
            failed.append((spec["slug"], f"CSV key not found: {key}"))
            print("FAILED CSV:", spec["slug"], key)
            continue
        row = rows_by_key[key]
        raw_roles = []
        for col in ("角色A（包 / 控制器）", "角色B（包 / 控制器）", "角色C（包 / 控制器）"):
            s = row[col].strip()
            if not s:
                continue
            parts = [p.strip() for p in s.split("|") if p.strip().startswith("动作")]
            if not parts:
                continue
            act_bundle, act_ctrl = [x.strip() for x in parts[0].split(" ", 1)[1].split(" / ")]
            raw_roles.append((act_bundle, act_ctrl))

        if len(raw_roles) == 2:
            raw_roles = [raw_roles[1], raw_roles[0]]
        elif len(raw_roles) == 3:
            raw_roles = [raw_roles[1], raw_roles[0], raw_roles[2]]

        try:
            role_clips_list = [list_controller_clips(b, c) for b, c in raw_roles]
            chosen_state = pick_common_state(role_clips_list)

            pack_id = f"kk_{spec['slug']}"
            roles_json = []
            source_tracks = []
            profile_order = ["keqing", "ganyu", "huahuo"]

            for i, (act_bundle, act_ctrl) in enumerate(raw_roles):
                rid = chr(65 + i)
                rsfx = rid.lower()
                tres_name = f"{pack_id}_{rsfx}"
                out_path = MOTIONS_DIR / f"{tres_name}.tres"
                gender = "male" if "/male/" in act_bundle else "female"
                prefab_name = "p_cm_body_00" if gender == "male" else "p_cf_body_bone"
                nodes, h2i, n2i, rest_w = prefabs[gender]

                rc = role_clips_list[i]
                st = chosen_state
                if st is None or st not in rc:
                    for cand in PREFERRED_STATES:
                        if cand in rc:
                            st = cand
                            break
                if st is None or st not in rc:
                    for cand in sorted(rc.keys()):
                        if "loop" in cand.lower() or "touch" in cand.lower():
                            st = cand
                            break
                if st is None or st not in rc:
                    st = sorted(rc.keys())[0]

                tree, pid = rc[st]
                pose_w = eval_clip_worlds(nodes, h2i, tree, times)
                source_meta = f"Koikatsu RX22/abdata/{act_bundle}#{act_ctrl}/{st}"
                bsize, _ = write_kk_clip(tres_name, times, rest_w, pose_w, n2i, source_meta, out_path)
                total_bytes += bsize

                bundle_sha = hashlib.sha256((KK_ABDATA / act_bundle).read_bytes()).hexdigest()
                source_tracks.append({
                    "file": f"{act_bundle}/{act_ctrl} · {st}",
                    "bundle": act_bundle,
                    "controller": act_ctrl,
                    "state": st,
                    "path_id": str(pid),
                    "prefab": prefab_name,
                    "sha256": bundle_sha,
                })
                prof_id = profile_order[i]
                prof_label, prof_model = PROFILES[prof_id]
                roles_json.append({
                    "id": rid,
                    "label": prof_label,
                    "profile": prof_id,
                    "model": prof_model,
                    "motion": f"res://assets/animations/paired_motion_review/motions/{tres_name}.tres",
                    "report": "res://assets/animations/paired_motion_review/reports/paired__catalog.json",
                    "shared": True,
                    "translation_policy": "shared_world",
                    "presentation_offset": [0, 0, 0],
                    "label_zh": spec["roles_desc"].get(rid, prof_label),
                })

            people_prefix = "单人" if len(roles_json) == 1 else ("三人" if len(roles_json) == 3 else "双人")
            display_label = f"【{spec['category_zh']}】{spec['title_zh']} ({spec['raw_name']} · KK)"
            pack_obj = {
                "id": pack_id,
                "source_library": "koikatsu",
                "label": f"{spec['raw_name']} · Koikatsu",
                "title_zh": spec["title_zh"],
                "category": spec["category"],
                "category_zh": spec["category_zh"],
                "display_label": display_label,
                "description_zh": spec["desc"],
                "placement": {
                    "type": "ground",
                    "type_zh": "共享世界原点",
                    "base_height": 0.0,
                    "ground_offset": 0.0,
                    "prop_needed": spec["prop_needed"],
                },
                "roles_desc": spec["roles_desc"],
                "duration": 40.0 / 30.0,
                "frame_start": 0,
                "frame_end": 40,
                "source_tracks": source_tracks,
                "roles": roles_json,
                "selected": True,
                "shared": True,
                "loop_preview": True,
                "seamless_loop": True,
            }
            entry_obj = {
                "id": f"{pack_id}_all",
                "pack": pack_id,
                "label": f"{people_prefix} · {spec['raw_name']} · Koikatsu",
                "roles": [r["id"] for r in roles_json],
                "kind": "入选动作",
                "title_zh": spec["title_zh"],
                "category": spec["category"],
                "category_zh": spec["category_zh"],
                "display_label": display_label,
            }
            new_packs.append(pack_obj)
            new_entries.append(entry_obj)
            print(f"OK {pack_id} ({len(roles_json)} roles, state={source_tracks[0]['state']})", flush=True)
        except Exception as exc:
            failed.append((spec["slug"], str(exc)))
            print(f"FAILED {spec['slug']}: {exc}", flush=True)

    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    new_pack_ids = {p["id"] for p in new_packs}
    new_entry_ids = {e["id"] for e in new_entries}
    catalog["packs"] = [p for p in catalog["packs"] if p["id"] not in new_pack_ids] + new_packs
    catalog["entries"] = [e for e in catalog["entries"] if e["id"] not in new_entry_ids] + new_entries
    CATALOG_PATH.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"DONE: {len(new_packs)}/{len(SPECS)} packs extracted ({sum(len(p['roles']) for p in new_packs)} clips, {total_bytes:,} bytes). Total catalog entries: {len(catalog['entries'])}. Failed: {failed}")


if __name__ == "__main__":
    main()
