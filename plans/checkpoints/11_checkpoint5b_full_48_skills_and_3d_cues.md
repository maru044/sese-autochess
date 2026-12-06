# 11 阶段二 · 检查点 05B 实施计划：全 48 位干员差异化技能补齐与极简 3D 技能视觉提示

> **目标**：在检查点 05A 已完成的 8 大阵营羁绊、8 大技能积木与首批 20 位核心干员基础上，把剩余 **28 位干员** 全部填入 [data/autochess/skills_48.json](file:///D:/角色卡/自走棋/色色自走棋/data/autochess/skills_48.json)，实现 **48/48 全池零回退差异化技能覆盖**，并为 8 大技能积木补齐轻量直观的 3D 棋盘战斗视觉提示。

---

## 一、 交付清单与精确文件路径

### 1. 全 48 位干员技能参数表补全：`data/autochess/skills_48.json`
- 严格对照 [plans/05_autochess_gameplay_and_balance_design.md](file:///D:/角色卡/自走棋/色色自走棋/plans/05_autochess_gameplay_and_balance_design.md) 第五章总表，将尚未写入的剩余 **28 位干员**（全部 2 费、3 费及剩余 4 费干员）全部补齐至 `skills_48.json`，使 `skills_48.json` 精确覆盖全部 **48 位首发干员（48/48）**；
- 统一严格遵守总设计边界：
  - 单单位护盾封顶 `35% 最大HP`；
  - 每单位每 Tick 最多执行 `1` 次主动施法，所有减 CD / 清零 CD / 击杀刷新一律顺延至下一 Tick 生效；
  - 召唤物不占人口、遵守棋盘空格占位约束；
  - 全部技能必中（仅普攻吃闪避）。

### 2. 技能运行时小幅补齐：`scripts/autochess/autochess_skill_runtime.gd`（按需扩展）
- 若剩余 28 位干员中包含检查点 05A 尚未覆盖的通用子参数（如：瞬移切后/位移落点校验、击退 1 格防越界防重叠、群体暴击/易伤/减防 Buff、生命置换/低血增伤等），全部以**数据驱动参数字段**方式干净扩充进 `autochess_skill_runtime.gd`，不写 48 个散装硬编码分支；
- 确保 `AutochessCatalog` 校验 `skills_48.json` 精确覆盖全部 48 位干员且字段完整。

### 3. 3D 战斗极简技能视觉提示：`scripts/autochess/autochess_battle_3d_director.gd`
在保持 `2560×1440` 高帧率（GPU `< 10 ms`）的前提下，为 8 大技能积木增加一眼能看懂的轻量化几何/光效反馈（零重粒子开销）：
- **AOE 轰炸与延时蓄力（`aoe_blast`）**：目标格地面出现柔和半透明范围光环脉冲；延时蓄力技能（如优菈光降之剑）在蓄力期间于目标/施法者上方悬浮一枚轻盈光棱标记，引爆时触发扩散光环；
- **直线/扇形横扫（`line_cleave`）**：朝向目标方向生成一道简短高亮斩击光带闪光；
- **群体治疗与缓回（`group_heal`）**：受治疗友军脚底泛起薄荷绿上升治愈光环 + 绿色 `+N` 飘字；
- **群体护盾与分摊（`team_shield`）**：受护盾友军周围闪现冰蓝护盾环 + 护盾飘字；
- **团队 Buff / 减 CD（`buff_tempo`）**：受增益友军脚底闪现金青加速环 + 简洁 Buff 飘字；
- **棋盘召唤图腾（`summon_turret`）**：在召唤物所占格位生成一座轻盈发光结晶光柱，每 Tick 协同发射小光球，到期或退场时干净销毁；
- **DOT 与引爆（`dot_debuff`）**：目标脚底闪现绯紫异常环 + DOT 掉血/引爆飘字。

### 4. 自动化无头单测：`scripts/tools/test_autochess_checkpoint5b.gd`
- **48/48 全池覆盖断言**：验证 `units_48.json` 中每一位干员在 `skills_48.json` 均有合法自定义条目（0 回退、0 缺项）；
- **48 人逐个施法冒烟测试**：逐一让全部 48 位干员在 `AutochessBattleEngine` 中触发自己的专属技能，断言无报错、伤害/护盾/治疗/Buff/召唤/DOT 事件符合规范、不超护盾上限、不触发同 Tick 无限连；
- **多随机阵容压测**：抽取多组涵盖 1~5 费与 8 大阵营的对局模拟，断言 100% 在 `15 Tick` 内正常收官且无格位重叠。

---

## 二、 验收标准（Antigravity 独立复核）
1. 全部 6 组无头单测（`checkpoint1`、`checkpoint2`、`checkpoint3`、`checkpoint4`、`checkpoint5a`、`checkpoint5b`）**100% PASS（exit code 0）**；
2. 全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`；
3. `--battle-preview` 实机 `2560×1440` 截图 0 报错，可见清晰的新增 3D 技能光环/光柱/飘字反馈，GPU 帧时保持流畅（`< 10 ms`）。
