# 16 阶段三 · 检查点 08 实施计划：战后物理布娃娃拖尸与 B1 复活 SPA 入池复苏（敌我全员协同）

> **目标**：把 `D:/Prism Route/prism-route/` 中与本工程 `humanoid_rig.gd` 100% 同源的物理布娃娃系统（`CorpseRagdollController` + `CorpseInteractionHandler`）移植并改造至四叶草海岛别墅，实现「`14:00` 战斗结束后，敌我双方的阵亡躯壳均留在 `10×10` 棋盘上 -> 存活的我方干员、敌方存活俘虏与空闲备战席 NPC 主动协作拖运至 **B1 复活 SPA 池** -> Master 随时可按 `E` 亲手拖拽或从 NPC 手中接管 -> 入池泛起海蓝恢复波纹并苏醒坐上 B1 水下石阶泡池休整」的完整 3D 实景闭环。  
> **安全与基调声明**：沿用本世界观无血无伤的仿生素体 + 意识重启设定，零血腥猎奇，保持轻松色气的战后收拾氛围。

---

## 一、 复用移植与核心架构改造

### 1. 移植并适配物理布娃娃控制器：`res://scripts/characters/corpse_ragdoll_controller.gd`
- 基于 `D:/Prism Route/prism-route/scripts/characters/corpse_ragdoll_controller.gd` 移植至本工程，直接复用本工程已有的 `res://scripts/characters/humanoid_rig.gd` 与 `res://scripts/characters/mtoon_materials.gd`；
- 保留其经过验证的 16 根解剖限位 `PhysicalBone3D`（膝/肘 `0° ~ 135°` 铰链防反折、相邻质量比 ≤ 1:1.5、低地面摩擦 `0.15`、弹簧拖拽 `drag_spring_strength = 26.0`、`max_drag_velocity = 8.5`、`RAGDOLL / DRAGGING / POSED / POSED_DRAGGING` 四态与 `get_closest_bone_to_ray`）；
- **多具布娃娃防炸物理与性能改造**：
  - 碰撞层固定为 `collision_layer = 4`、`collision_mask = 1`（只与地形/楼板/家具静态层碰撞，**布娃娃之间互不碰撞**，彻底杜绝多具躯壳叠在一起互相弹飞）；
  - 支持在 `headless_logic_only` 模式下纯逻辑运行，便于无头单测全覆盖；
  - 增加 `get_hips_world_position() -> Vector3`、`teleport_to_ground(pos: Vector3)` 与干净的 `dispose()` 释放方法（停止模拟并释放全部物理骨节点，确保 0 孤儿节点）。

### 2. 战后躯壳数据透传（`autochess_battle_engine.gd` & `autochess_battle_3d_director.gd`）
- 在 `14:00` 战斗结算时，由 `AutochessBattle3DDirector` 输出一份结构化战后名册 `post_battle_roster`（供 `15:00+` 战后拖尸管理器消费，不改变现有金币/连胜结算）：
  - `fallen_allies`：本局阵亡的我方干员数组（含 `instance_id`、`char_id`、`vrm_path`、阵亡时的棋盘世界坐标与朝向）；
  - `fallen_enemies`：本局阵亡的敌方干员数组（含 `enemy_id`、`char_id`、`vrm_path`、阵亡时的棋盘世界坐标与朝向）；
  - `surviving_allies`：本局存活的我方干员 `instance_id` 列表；
  - `surviving_enemies`：本局存活的敌方干员（战后俘虏）数组（含 `enemy_id`、`char_id`、`vrm_path`、结束时的棋盘世界坐标）。

---

## 二、 战后拖尸与 B1 SPA 复苏总控：`res://scripts/island/island_postbattle_spa_recovery.gd`

在 `15:00+`（`POST_BATTLE_REST`）启动，全权统筹「棋盘布娃娃躯壳 + 敌我存活拖运员 + Master 亲手拖拽 + B1 SPA 入池复苏」：

### 1. 棋盘躯壳生成与居民防分身
- 进入 `15:00+` 时，在 `10×10` 棋盘各自阵亡位置生成全部 `fallen_allies` 与 `fallen_enemies` 的 `CorpseRagdollController` 软绵绵布娃娃；
- 对 `fallen_allies`，调用 `autochess_home_residents.gd` 的借调隐藏接口（复用或扩展类似 `set_spa_recovery_borrowed(id, true)`），在躯壳尚未入池复苏前隐藏其常规居民实体，避免出现分身。

### 2. Master 亲手拖拽与随时接管（升级自 `CorpseInteractionHandler`）
- 支持同时追踪场上**全部**未入池躯壳，自动锁定 `3.2 m` 内准星最近的一具躯壳与具体肢体（`左脚踝 (倒提)`、`右脚踝 (倒提)`、`小腿`、`手腕`、`腰臀 (提拉)`、`头部`）；
- **按键防冲突**：在棋盘/走廊/楼梯等非商店区域，靠近躯壳按 **`E`** 即可抓起拖行（若该躯壳正被 NPC 拖着，NPC 立即礼让松手并转去帮拖下一具！）；
- 拖行时主角移速平滑降至带阻力感的 `2.6 m/s`，提示栏清晰显示当前抓取的干员名与肢体部位（`[按 E] 放下肢体 | 拖入 B1 复活 SPA 池即可复苏`），再按 `E` 或 `Esc` 可随时放下；
- 拖拽期间若玩家进入 H 互动指派模式或 `Tab` 终端，自动安全松手，绝不卡死输入。

### 3. NPC 协同拖尸（存活我方 + 存活敌方俘虏 + 空闲备战席）
- **拖运队伍构成**：
  - 优先指派本局**存活的我方干员**与**存活的敌方俘虏**（生成临时俘虏 VRM 演员参与打扫战场，直到次日 `10:00` 退场）；
  - 若存活人数少于阵亡躯壳数，再从**未在 H 演出中的空闲备战席干员**补充协力拖运；
- **拖运状态机（每名拖运员）**：
  1. `SEEK_CORPSE`：认领一具未被占用（且未被 Master 拖拽）的躯壳，沿 `AStar3D` 走至躯壳脚踝侧；
  2. `DRAG_TO_SPA`：在自身视觉骨架前方挂载 `CorpseDragAnchor`（平地 `y = 0.65 m`，经过 B1 下行楼梯段平滑抬升至 `y = 0.80 m` 防台阶卡脚），以 `1.05 ~ 1.25 m/s` 稳定拖行，经验证过的「L1 棋盘出口 -> L1 西/南过道 -> B1 楼梯 -> B1 SPA 池边落水点」路径一路拖至池边；
  3. `DROP_IN_POOL`：抵达 B1 SPA 池沿落水点后松手，让躯壳滑入池水触发复苏，随后立即检查棋盘上是否还有剩余未认领躯壳，有则折返继续拖，全部清完后自己就近前往 B1 SPA 泡水或回归正常日常！
- **防出界与卡死托底保护**：
  - 实时监测全部活跃物理布娃娃的 `Hips` 世界坐标：若躯壳穿透楼板（`y < -1.2 m`）、翻出护栏/掉出别墅水平安全包络、或被卡在楼梯棱角超过超时阈值，立即平滑拉回至最近的安全走廊地面或直接平滑交接进 B1 SPA 池完成复苏，**绝不掉海、绝不丢尸、绝不炸物理**；
  - 若某次 NPC 拖行超时（如超过预计路程时长 + `10 s` 仍未推进），自动执行一次平滑入池交接，确保 100% 完成清场。
- **跨日彻底重置（次日 `10:00` / 新开局 / 退场）**：
  - 无论前一天 `15:00+` 是否还有尸体未处理完、或 Master / NPC 正处于拖拽途中，一旦推进到次日 `10:00`（`advance_to_next_day` / `MORNING_SHOP`）或 `start_new_run`，立即：
    1. 强制松开 Master 拖拽、恢复主角原始移速并隐藏拖拽提示；
    2. 停止模拟并销毁全部残留的敌我布娃娃物理体与临时敌方俘虏/苏醒演员；
    3. 解除全部我方阵亡干员的借调隐藏并归位正常居民、释放临时 B1 泡池槽锁，确保新一天 100% 干净起步且 0 孤儿节点！

### 4. B1 SPA 入池自动复苏与泡池休整
- **入池判定区**：以已实测的 B1 SPA 水池有效范围为准（水面 `Y = 0.012 m`、池底 `Y = -0.350 m`、XZ 覆盖水池主盆地）；
- **触发复苏效果**：任意躯壳 `Hips` 落入池水区持续 `0.6 s` 后：
  - 立即自动解除 Master/NPC 拖拽并释放该布娃娃物理体；
  - 在落水点播放一圈轻量的海蓝治愈扩散波纹（复用现有 `vfx_heal_wave.gdshader` / `vfx_impact_ring.gdshader`）；
  - **我方干员**：解除借调隐藏，直接无缝出现在 B1 SPA 池中并优先通过 `AutochessDailySlotCoordinator` 预约一个空闲的 **B1 水下石阶 / 池内泡水位**，乖乖坐下泡池休整！
  - **敌方阵亡干员**：同样在 B1 池水波纹中苏醒；若 B1 SPA 仍有空余泡水位且临时敌方演员未超上限（如上限 4 名），就一起坐在水下石阶陪大家泡池夜话直至次日 `10:00`；超出容量则伴随海玻璃微光回收退场。
- **跨日彻底清理**：推进到次日 `10:00`（或新开局 / 退场）时，自动强制回收任何残留布娃娃、临时敌方俘虏/苏醒演员与借调标记，保证 0 节点/物理体泄漏。

---

## 三、 自动化验证与实机截图验收

1. **无头单测：`res://scripts/tools/test_autochess_checkpoint8.gd`**
   - 验证 `14:00` 结算正确产出敌我阵亡与存活名册；
   - 验证 `15:00+` 正确为敌我阵亡角色生成布娃娃、隐藏我方阵亡者的日常本体；
   - 验证 NPC（含存活我方与存活敌方俘虏）自动认领躯壳并沿路径拖入 B1 SPA 触发复苏；
   - 验证 Master 按 `E` 接管 NPC 正在拖的躯壳（NPC 礼让释放）、拖入 B1 SPA 自动松手并让我方干员坐上 B1 水下石阶；
   - 验证切至次日 `10:00` 后残留布娃娃与敌方临时演员 100% 释放，0 孤儿节点，且回归 `test_autochess_multiday_leak.gd`、`7b`、`6b` 全部 PASS。
2. **实机视觉验收（`--spa-drag-preview`）**：
   - 在 `clover_island.gd` 新增 `--spa-drag-preview`，输出 3 张 `2560×1440` 高清图至 `D:\角色卡\自走棋\效果图\godot_preview\spa_drag\`：
     1. `01-postbattle-drag-corridor.png`（Master + 存活我方/敌方俘虏正在拖拽倒地少女脚踝走过走廊/下楼）
     2. `02-drop-into-b1-spa.png`（将躯壳拖入 B1 SPA 池水泛起海蓝恢复波纹）
     3. `03-b1-spa-aftercare.png`（苏醒后的敌我干员并排坐在 B1 SPA 水下石阶泡池休整）
3. **代码底线**：全部新增/修改文件 **0 处字面省略号**、不手写 `.tscn/.tres` 的 `uid`。
