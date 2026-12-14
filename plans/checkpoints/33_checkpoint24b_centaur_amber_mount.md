# 检查点 24B：半人马安柏正式接入令牌商店与海岛室外骑乘系统

> **状态**：✅ 已完成并独立验收通过（Checkpoint 24B 57/57 PASS + 24A 90/90 PASS + 原版上下马测试 PASS，0 孤立节点）
> **前置基线**：Checkpoint 24A（四叶草令牌系统、砂糖海玻璃 5 格商店与首批 4 项商品，已全部验收通过）
> **复用资产与动作**：[riding_actions.gd](../../scripts/characters/centaur_riding/riding_actions.gd)、[seated_riding.gd](../../scripts/characters/centaur_riding/seated_riding.gd)、[centaur_rider_jump.gd](../../scripts/tools/centaur_rider_jump.gd)、`assets/characters/centaur_prototype/`

---

## 一、 核心设计目标

1. **点亮砂糖令牌商店第 5 格（`centaur_amber`，4 枚四叶草令牌）**
   - 移除 24A 中的预留锁定，允许玩家花 4 枚令牌购买解锁「半人马安柏」（单存档独立保存，绝不影响局内自走棋战斗数值）。
   - 解锁后在出生点 / 砂糖令牌商店外的室外开阔平地上生成待机状态的半人马安柏；砂糖商店第 5 格按钮在已解锁后切换为 **「呼唤安柏」**，随时可将空闲状态的安柏召回商店外平地，防止找不到坐骑。
2. **海岛室外自由骑乘与无缝控制权交接**
   - 直接复用已验收的 `centaur_horse_short.glb` + `centaur_amber_upper.vrm` + `centaur_waist.glb` 拼装体与 `riding_actions.gd`（待机 / 慢步 / 疾驰 / 跳跃坐姿，1.84s 上马、1.54s 下马曲线），**绝不修改原实验场景或原 GLB/VRM 资产**。
   - **上马**：靠近待机中的安柏（室外非战斗、无模态 UI、非拖尸）显示底栏提示 `[E] 骑乘安柏`；按 `E` 后自动停稳主控荧并交接给 `riding_actions.gd` 播放 1.84s 上马动画，随后进入骑乘模式。
   - **骑乘操作**：`WASD` 慢步、`Shift + WASD` 疾驰、`Space` 跳跃（复用跳跃曲线），沿用主控第三人称跟随相机，底栏提示 `[E] 下马 · Shift 疾驰 · Space 跳跃`。
   - **下马**：按 `E` 下马（移动中先平稳停下，腾空时拒绝/待落地再下马），检测安柏左侧地面净空并设置 `ground_height` 后播放 1.54s 下马动画；`grounded_at` 完成后将主控荧平滑归位到地面交接点并恢复正常自由步行。
3. **室外安全边界与全系统互斥保护**
   - 使用 `CharacterBody3D` + 地面高度采样/碰撞体驱动室外移动，限制只在安全室外区域活动（防止卡进别墅门框、室内楼梯或掉入深海）。
   - 骑乘中禁用与坐骑冲突的交互（`F` 互动、`H` 指派、`Q` 搬运、拖尸、中键弹匣、砂糖商店），切入 `14:00` 战斗时自动平稳安全下马交还控制权；打开 `Tab` / `ESC` / `LLM` 助手时暂停骑乘输入，关闭后平滑恢复。
   - 读档若已解锁 `centaur_amber` 自动在室外默认泊位生成待机安柏；开新档自动清空不生成。

---

## 二、 文件改动清单

- **新增**：
  - `scripts/island/island_centaur_mount_controller.gd`（半人马安柏正式装配、室外移动、地形贴合、跳跃、上下马动画状态机与输入交接控制器）
  - `scripts/tools/test_autochess_checkpoint24b.gd`（解锁购买、存档还原、上马/骑行/跳跃/下马全流程、边界条件与跨系统互斥自动化测试）
- **修改**：
  - `scripts/autochess/autochess_token_store.gd`（开放 `centaur_amber` 4 令牌购买）
  - `scripts/island/token_shop_keeper.gd`（第 5 格从「敬请期待」开放为「购买」与解锁后的「呼唤安柏」）
  - `scripts/clover_island.gd`（挂载 `IslandCentaurMountController`，绑定玩家、相机、地形高度、时段与所有 UI 互斥锁）
  - `scripts/island/island_escape_menu.gd`（快捷键帮助补充骑乘提示，并处理骑乘态下 ESC 交互）
  - `scripts/tools/test_autochess_checkpoint24a.gd`（将原 24A 中「`centaur_amber` 暂不可购买」断言更新为正式可购买校验）

---

## 三、 验收标准（Headless 全量自动化）

1. **商店与存档**：4 令牌可正常购买 `centaur_amber`，余额不足与重复购买正确拦截；存档读档正确保留已解锁态与召唤能力，新开局归零。
2. **骑乘与上下马边界**：
   - 未解锁时不生成安柏；解锁后在室外平地生成；
   - 正常上马 -> 慢步 -> 疾驰 -> 跳跃 -> 平稳停步 -> 下马后主控荧回到安全地面位置且 `tactical_input_locked` 恢复正确；
   - 跳跃腾空中按 `E` 下马不瞬移、不卡死；
   - 14:00 切入战斗强制安全退出骑乘并交还控制权；
   - 骑乘态与 `Tab`、`F`、`H`、`Q`、弹匣、砂糖商店、助手、ESC 互斥无冲突。
3. **全套回归**：通过 `test_autochess_checkpoint24b.gd`、`test_autochess_checkpoint24a.gd`、`test_autochess_checkpoint23.gd`、`test_autochess_checkpoint17b.gd`、`test_autochess_escape_menu.gd`、`test_centaur_boarding.gd`（若存在且未破坏），全部 **0 失败、0 孤立节点**。
