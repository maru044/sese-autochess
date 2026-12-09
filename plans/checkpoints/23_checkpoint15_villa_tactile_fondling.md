# 检查点 15：四叶草别墅全员随时揉胸 / 揉胯下把玩交互（含原地配合与粘滞时间）

> **前置基础**：独立测试场景 [vrm_tactile_interaction_test.tscn](file:///d:/角色卡/自走棋/色色自走棋/scenes/tools/vrm_tactile_interaction_test.tscn) 已验收通过，包含：
> - [tactile_interaction_component.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/characters/tactile_interaction_component.gd)（全 59 位 VRM 胸骨识别、贫乳无独立胸骨防拖拽上半身、正面胯下 `A_` 反应、两段式恋活高潮 `M_Orgasm_Start -> M_Orgasm_A`、`>_<` 眼形与 MMD 原片表情）；
> - [lumine_tactile_poser.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/characters/lumine_tactile_poser.gd)（荧零穿模自然揉胸与微倾 10° 垂臂手面朝前揉胯下姿态）。

---

## 一、 正式场景接入范围与交互规则

1. **全员随时通用（直接鼠标按住即可互动）**：
   - 新建全局协调器 `scripts/island/island_tactile_interaction_controller.gd`，接入 [clover_island.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/clover_island.gd)。
   - 在无阻塞性 2D UI 打开时（非 Tab 终端、非 H 指派选单、非 Esc 菜单），鼠标悬停在附近任意女角色胸部或胯下即变为小手光标，左键按住拖动直接把玩。
   - **覆盖范围**：
     - 家园常驻干员与 `11:00` 敌方客座（[autochess_home_residents.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/autochess/autochess_home_residents.gd)）；
     - `10:00` 商店站台展示角色（[l1_summoning_shop_controller.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/island/l1_summoning_shop_controller.gd)）；
     - `14:00` 战斗 Tick 停顿间隙的存活棋子（[autochess_battle_3d_director.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/autochess/autochess_battle_3d_director.gd)，战斗播放与处决演出中自动暂停把玩，绝不干扰战斗）；
     - 别墅实景 H 演播中的角色（仅叠加胸骨物理拉拽与微反应，不覆盖正在播放的 H 主动作）。

2. **被把玩时原地停步配合 + 粘滞时间（Sticky Grace Period = `4.0 s`）**：
   - **站立 / 行走中的 NPC**：
     - 一旦开始把玩，NPC 立即暂停移动并平滑转向面对荧，在原地配合播放恋活 `kk_aibu_*` 躲闪 -> 顺从 -> 两段式高潮动作与表情，同时荧面向该 NPC 播放 [lumine_tactile_poser.gd](file:///d:/角色卡/自走棋/色色自走棋/scripts/characters/lumine_tactile_poser.gd) 的揉胸 / 揉胯下姿态。
     - **粘滞保持（`4.0 s`）**：Master 松开左键停止把玩后，NPC **不会立刻转身走开**，而是原地保持面向 Master 的配合待机（`kk_aibu_idle` 或高潮余韵）持续 **`4.0 秒`**！
     - 粘滞期间 Master 可以从容移动鼠标改揉另一侧胸部或切换揉胯下，重新按住立即无缝续接并刷新粘滞计时；
     - 仅当粘滞 `4.0 秒` 倒计时归零、Master 主动走远（距离 `> 2.6 m`）或切换每日阶段（`12:00` / `13:00` / `14:00`）时，NPC 才平滑混帧恢复原本的别墅巡游/日常安排。
   - **坐姿家具 / 商店站台 / H 演播中的角色**：
     - 不强行破坏原有落座或站台位置，在原位触发胸骨物理拉拽、微表情与 `>_<` 反应，同样在松手后保留短时注视粘滞。

3. **自动化验收标准**：
   - 新建 `scripts/tools/test_autochess_checkpoint15.gd` 验证：
     - 射线命中胸/胯下触发把玩、NPC 立即原地停步面向荧、贫乳角色绝不拉动 `UpperChest / Chest`；
     - 松手后进入 `4.0 s` 粘滞状态期间 NPC 保持原地不移动，换揉另一部位无缝刷新计时不中断；
     - 粘滞超时或 Master 走远后 NPC 顺利恢复日常巡游；
     - 阶段切换与演员回收 0 孤儿节点。
   - 回归验证 `test_autochess_checkpoint7a.gd`、`test_autochess_checkpoint14.gd`、`test_autochess_multiday_leak.gd`（8 天 0 孤儿）。
