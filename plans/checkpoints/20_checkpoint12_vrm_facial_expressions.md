# 检查点 12：全员 VRM 1.0 表情系统与 MMD 原片 Morph 导出

> **目标**：从 `D:\重要资产\02 动作\02 公开 MMD\原始动作` 完整导出全部精选 MMD H 动作的真实面部 Morph 关键帧，并构建统一的 VRM 1.0 表情驱动器 `VrmExpressionDriver`，同步覆盖 **MMD H 动作、恋活 H 动作、14:00 战斗（攻击/技能/倒地）、日常起居（眨眼/坐谈/用餐/睡眠闭眼）以及 15:00+ 战后布娃娃闭目**，适配全部 59 位 VRM 角色。
> **前置依赖**：检查点 06B / 07A / 07B / 08 / 11 全部通过。

---

## 一、底层技术方案

1. **VRM 1.0 统一通道解析器（`scripts/characters/vrm_expression_driver.gd`）**：
   - 在角色加载完成时，读取 VRM 导入生成的 `AnimationPlayer` 中的标准预设动画（`blink / blinkLeft / blinkRight / aa / ih / ou / ee / oh / happy / relaxed / angry / sad / surprised / lookUp / lookDown / lookLeft / lookRight`），一次性缓存每个语义通道对应的 `(MeshInstance3D, blend_shape_index, target_weight)` 绑定表。
   - 同时扫描角色网格的原生形变名，自动绑定可选扩展通道：`blush`（`照れ / 頬染め / 赤面 / blush`）、`smirk`（`にやり`）、`troubled`（`困る`）、`pupil_small`（`瞳小`）。
   - 运行时直接调用 `MeshInstance3D.set_blend_shape_value()`，支持**多表情通道自由叠加混合**（例如半眯眼 + 微张口 + 脸红同时生效），零 `AnimationPlayer` 播放开销，且在 `preview_pose_only = true` 禁用节点更新时依然立即生效。

2. **MMD 真实 VMD 表情提取管线（`data/autochess/mmd_vmd_expressions.json`）**：
   - 使用 Python 脚本解析 `D:\重要资产\02 动作\02 公开 MMD\Godot 已选库\mmd_selected\manifest.json` 指向的全部 20 套精选 MMD H 动作（40 条 `.vmd` 源轨道，其中 **33 条**包含真实面部 Morph 关键帧）。
   - 严格按 `frame_start ~ frame_end` 裁剪并换算为秒（30 fps），将日文 / 英文 MMD Morph 名映射到 VRM 1.0 统一语义通道，并剔除衣物/非面部形变（如 `Top Off / Shoes Off / Open pussy`）。
   - 遵循设定集「外冷内淫 / 扑克脸克制感」：对过激口型与夸张惊恐做温和峰值柔化上限（`aa/oh <= 0.65`，`surprised <= 0.45`，`sad <= 0.35`），保证画面精致自然不崩脸。
   - 对关键帧做冗余压缩（容差 `0.02` 线性抽稀），单文件体积小巧，加载零卡顿。

3. **全场景语义表情覆盖（自动识别 `motion_resource` 路径）**：
   - **MMD H 动作（33 条有原片 Morph）**：直接按当前 `time` 线性插值采样 `mmd_vmd_expressions.json` 的真实关键帧；其余 7 条无原片 Morph 的 MMD 轨道回落至克制的 H 呼吸表情曲线。
   - **恋活 40 套 H 动作（`kk_*`）**：根据动作名自动区分口交（`fera / blowjob / paizuri`）、前戏爱抚（`aibu / tekoki / self`）与本番体位，输出柔和的半眯放松眼（`relaxed`）+ 自然眨眼 + 呼吸节律微张口（`aa / oh`）+ 脸红（`blush`）。
   - **日常起居（`daily_life` & `locomotion`）**：
     - `daily_lie_sleep`：全程轻闭双目（`blink = 1.0`）+ 柔和放松（`relaxed = 0.25`）。
     - `daily_sit_dine`：自然眨眼 + 轻柔咀嚼小口型（`aa / ou` 小幅起伏）+ 浅笑。
     - `daily_sit_talk`：自然眨眼 + 柔和浅笑（`happy = 0.22`）+ 轻柔交谈口型。
     - 待机 / 行走 / 静坐：自然周期眨眼（带角色相位错峰，避免全员同步眨眼像机器人）。
   - **14:00 战斗（`koikatsu_battle`）**：
     - `attack` / 技能动作：轻微凝神压眉（`angry = 0.28`）+ 挥击瞬间微呼气口型（`aa = 0.22`）。
     - `down` 战败倒地：双目轻闭（`blink = 1.0`）+ 轻微忍耐表情。
   - **15:00+ 战后布娃娃（`CorpseRagdollController`）**：
     - 布娃娃生成时自动绑定 `VrmExpressionDriver` 并设置轻闭双目（`blink = 1.0`, `relaxed = 0.25`），彻底消除睁眼躺尸违和感。

---

## 二、验收标准（`scripts/tools/test_autochess_checkpoint12.gd`）

1. **全员 59 位 VRM 兼容性**：遍历全部 59 位 VRM（或核心代表样本 + 清单全检），确认核心通道（`blink / aa / oh / happy / relaxed / angry`）绑定完整且 `apply_weights` 实际改变对应网格 BlendShape 权重。
2. **MMD VMD 表情数据完整性**：确认 `data/autochess/mmd_vmd_expressions.json` 成功加载全部 33 条有 Morph 轨道，关键帧时间有序且权重在克制安全区间内，采样 `SharedHumanoidMotion` 播放 MMD H 动作时面部 BlendShape 随时间真实变化。
3. **恋活 H / 睡眠 / 战斗倒地 / 布娃娃验证**：
   - `daily_lie_sleep`、`kk_battle_*_down_*` 与 `CorpseRagdollController` 均输出 `blink >= 0.95`（可靠闭眼）。
   - 恋活 H 动作（如 `kk_fera` / `kk_normal`）输出柔和放松眼与微张口，不出现极端崩坏权重。
   - 日常待机眨眼周期自然生效，零孤儿节点，且不破坏既有测试（`checkpoint6a / 6b / 7b / 8 / 11`）。
