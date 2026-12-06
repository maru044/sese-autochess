# 12 阶段二 · 检查点 06A 实施计划：48 人全武器流派动作映射与第一梯队 6 类核心 Shader 特效

> **目标**：把工程内已清洗的 **88 条恋活多帧战斗动作（17 种武器流派）** 通过数据表全量映射至 **48 位首发干员**，让普攻、技能、防御与倒地全部差异化呈现；同时在 `shaders/vfx/` 下制作 **6 类高复用轻量 Shader 特效**，全面取代此前的素色圆球与简陋占位圆环，在保持 `2560×1440` 高帧率（GPU `< 8 ms`）的同时大幅拉升战斗观赏性。

---

## 一、 交付清单与精确文件路径

### 1. 全 48 人武器动作与弹道/配色映射表：`data/autochess/unit_motions_48.json`
严格校验每一条路径均对应 `assets/animations/koikatsu_battle/` 下真实存在的 `.tres` 文件，为 48 位干员配置：
- `weapon_group`（12 组现成流派精准对应）：
  - `greatsword`：诺艾尔、优菈、娜维娅、姬子、星
  - `sword`：雷电将军、镜流、黄泉、星见雅、神里绫华、刻晴、妮露、莱依拉、琳妮特、月城柳
  - `sword_shield`：凯撒、符玄
  - `polearm`：胡桃、申鹤、罗莎莉亚、飞霄、艾莲
  - `hammer_scythe`：希儿、黑塔
  - `dual_blades_1` / `dual_blades_2`：银狼、流萤
  - `bow`：菲谢尔、甘雨、宵宫、驭空、珐露珊
  - `rifle`：布洛妮娅、朱鸢
  - `pistol_1` / `pistol_2`：卡芙卡、妮可
  - `spellbook`：芭芭拉、莫娜、凝光、八重神子、珊瑚宫心海、黑天鹅、闲云
  - `staff`：芙宁娜、阮·梅、停云、花火
  - `throwing`：青雀、绮良良
- 动作分轨：
  - `basic_clips`：`[attack_00, attack_01]`（同角色每次普攻交替播放，不呆板）；
  - `skill_clip`：`attack_02`（或 `attack_03`，大招动作更有张力）；
  - `guard_clip`：`defense_00`（纯护盾/自我防御类技能或格挡使用）；
  - `down_clip`：`down_00`（各武器流派专属倒地姿态）；
- 视觉标识：`projectile_style`（`none` / `arrow` / `tracer` / `orb`）与 `vfx_tint`（贴合角色/阵营的高辨识度海岛发光色）。

### 2. 第一梯队 6 类轻量核心 Shader 特效：`shaders/vfx/`
全部采用单面片或极简低面数几何 + 专属 `gdshader`（无重型粒子、零深度冲突）：
1. **`shaders/vfx/vfx_slash_arc.gdshader`**：近战月牙刀光弧（带方向扫掠、高光刃边与速度感消散，取代近战黄球）；
2. **`shaders/vfx/vfx_impact_ring.gdshader`**：命中扩散冲击环（干净的发光圆环外扩消散）；
3. **`shaders/vfx/vfx_aoe_ring.gdshader`**：范围技能地面法阵脉冲 & 直线贯穿光带（带柔和旋转纹路与边界亮环，清晰标示覆盖范围）；
4. **`shaders/vfx/vfx_shield_dome.gdshader`**：海玻璃菲涅尔护盾罩（半透明六边/清透泡膜，开盾与分摊瞬间闪现）；
5. **`shaders/vfx/vfx_heal_wave.gdshader`**：薄荷绿上升治愈光幕（柔和竖向流光，清晰标识群奶与 HOT）；
6. **`shaders/vfx/vfx_status_ring.gdshader`**：旋转脚底增益/异常光纹环（金青 Buff / 紫红 DOT）+ 召唤图腾升级为旋转发光海玻璃棱晶 + 突击相位影步流光残影带。

### 3. 3D 战斗特效模块与演出器联调
- **`scripts/autochess/autochess_battle_vfx.gd`**（新建）：集中封装上述 6 类 Shader 特效、3 种差异化远程弹道（光箭 / 曳光束 / 能量核）、相位影步残影带与旋转棱晶图腾的创建与 Tween 回收，保持 `autochess_battle_3d_director.gd` 结构整洁；
- **`scripts/autochess/autochess_battle_3d_director.gd`**（升级）：
  - 通过 `AutochessCatalog` 读取 `unit_motions_48.json`，按干员动态加载并缓存其 `basic_clips` / `skill_clip` / `guard_clip` / `down_clip`；
  - 突击手相位影步移动自动切用 `shared_world_A06.tres` 疾跑动作并拖出流光残影带；常规移动保持原速 `shared_world_A05.tres`（保持现有检查点 04 走位测试 100% 兼容）；
  - 按 `projectile_style` 与 `archetype` 调用 `AutochessBattleVFX` 渲染刀光、3 种弹道、AOE 法阵、护盾罩、治愈光幕、状态环与棱晶图腾。

### 4. 自动化无头单测：`scripts/tools/test_autochess_checkpoint6a.gd`
- 验证 `unit_motions_48.json` 精确覆盖全部 **48/48** 位首发干员；
- 验证所有引用的 `.tres` 动作文件均真实存在且为合法 `shared_humanoid_schema = 1` 动画；
- 验证 6 份 `shaders/vfx/*.gdshader` 均可正常加载无语法错误；
- 验证 `AutochessBattle3DDirector` 与 `AutochessBattleVFX` 在普攻交替、技能施放、突击相位影步与阵亡倒地时正确选用对应动作与特效类型。

---

## 二、 验收标准（Antigravity 独立复核）
1. 全部 7 组无头单测（`checkpoint1` ~ `checkpoint6a`）**100% PASS（exit code 0）**；
2. 全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`；
3. `--battle-preview` 实机 `2560×1440` 截图 0 报错：清晰可见近战月牙刀光、差异化弹道、地面法阵、护盾/治愈光效与棱晶图腾，GPU 帧时保持流畅（`< 8 ms`）。
