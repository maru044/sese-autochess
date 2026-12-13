# 检查点 21：碧蓝海玻璃正式主菜单、多槽位存档、系统设置与 API 设置整合

> **状态**：待实施（美术效果图、3D 实景舞台、4 位角色循环动作与 3 张风景缩略图资产均已定稿验收）  
> **视觉定稿参考**：`docs/ui_mockups/mockup_a_v2_clean_title.png`、`mockup_a_v2_drawer_open.png`、`mockup_a_v2_load_drawer.png`、`mockup_a_v2_system_settings.png`、`mockup_a_v2_api_settings.png`  
> **风景缩略图资产**：`assets/ui/menu_thumbnails/thumb_villa_morning.png`、`thumb_villa_noon_terrace.png`、`thumb_villa_sunset_spa.png`

---

## 一、 核心目标

1. **正式启动入口**：启动游戏默认进入 **3D 实景碧蓝海玻璃标题界面**（`scenes/main_menu.tscn`），不再直接落入裸海岛场景；保留 `--skip-menu` 与全部现有无头测试直连 `clover_island.tscn` 的兼容路径。
2. **局内占位入口收拢**：将原先散落在局内 Esc 菜单等处的临时占位配置入口（如 `island_escape_menu.gd` 中的「API 配置」占位按钮）整合回标题界面左侧独立主按钮，局内 Esc 菜单专注于「继续游戏 / 手动保存存档 / 返回标题界面 / 退出游戏」。
3. **严格按 5 张定稿效果图落地碧蓝海玻璃 UI**：建立全游戏可复用的碧蓝海玻璃样式与磨砂着色器库（为后续局内 HUD 与 Tab 终端统一换肤打好底座）。
4. **完整功能闭环**：打通「继续游戏」「新开局（选 4 档纯策略难度）」「多槽位读档与删除」「系统设置持久化与即时应用」「API 设置海玻璃化与连通测试」五大功能，并保证主菜单与海岛往返切换 0 报错、0 孤儿节点。

---

## 二、 界面结构与视觉规范（严格对齐方向 A 定稿）

### 1. 3D 实景背景舞台
- 复用已验收的 [menu_lounge_preview.gd](../../scripts/tools/menu_lounge_preview.gd)、[menu_lounge_pose.gd](../../scripts/characters/menu_lounge_motions/menu_lounge_pose.gd)、[menu_lounge_props.gd](../../scripts/tools/menu_lounge_props.gd) 与 [l1_lounge_lighting.gd](../../scripts/island/l1_lounge_lighting.gd) 舞台方案，**保持现有相机构图与 4 位角色 12 秒无缝循环动作不变**（荧自然侧望大厅、莱依拉翻书与偶抬头、绮良良双尾摆动举杯、宵宫大眼抱膝）。
- 彻底移除预览壳中的 `menu_lounge_mask.gdshader` 静图贴纸，全部替换为真实可交互的 Godot `Control` 界面。

### 2. 统一碧蓝海玻璃样式库（`scripts/ui/sea_glass_theme.gd` + `shaders/ui/sea_glass_blur.gdshader`）
- **材质语言**：基于 `hint_screen_texture` 的轻度背景模糊磨砂玻璃面板 + 柔和透白/海天青渐变底色 + `1.5 ~ 2 px` 细白/冰青描边 + 斜切角几何轮廓。
- **色彩规范**：
  - 主 CTA 强调色：**樱粉磨砂**（`继续游戏`、`开始新旅程`、`读取存档`、`保存设置`、`保存配置`）
  - 悬停 / 激活态：**亮青发光描边 + 清透水蓝填充**
  - 难度星标与重点徽章：**暖金高光**
  - 文本主色：深海墨蓝 `#12304a`，次级说明 `#3b607d`，确保在明亮磨砂底上高可读性。
- **微动效规范**：主按钮悬停平滑右移 `6 px` 并点亮外发光；右侧抽屉开关使用 `0.22 s` `EASE_OUT` 水平滑入/淡出动画。

### 3. 左侧常驻导航（零局内 HUD）
- 左上角：四叶草徽记 + 《色色自走棋》标题（无右上角时段/金币栏，无左下角按键提示）。
- 左侧 6 枚斜切海玻璃主按钮（从上到下）：
  1. `继续游戏`（樱粉主 CTA；若无任何有效存档则置灰禁用并悬停提示「暂无可继续的存档」）
  2. `新开局`
  3. `读档`
  4. `系统设置`
  5. `API 设置`
  6. `退出`
- 点击 `新开局 / 读档 / 系统设置 / API 设置` 时，右侧滑出对应抽屉；再次点击已激活按钮或按 `Esc` 即可收起抽屉、回到洁净首屏。

---

## 三、 四大右侧抽屉功能设计

### 1. 「新开局」抽屉
- 顶部展示圆角/斜切海玻璃边框的 `thumb_villa_morning.png` 风景横幅。
- 标题「选择难度」，2×2 排列四档纯策略按钮：`轻松`、`★ 标准`（默认选中）、`困难`、`噩梦`，动态从 `data/autochess/ai_opponent_presets.json` 读取名称与描述，下方附注「纯策略 · 零数值加成」及当前选中档位简介。
- 底部樱粉按钮「开始新旅程」：通过会话桥接写入新局参数（选定难度 + Fresh Run 标志），切换进入 `scenes/clover_island.tscn`。

### 2. 「读档」抽屉（扩展多槽位存档）
- 扩展 [autochess_run_checkpoint.gd](../../scripts/autochess/autochess_run_checkpoint.gd) 支持 **4 个独立槽位**：
  - `auto`（自动存档，局内阶段切换与关键交易自动覆盖写入）
  - `slot_1`、`slot_2`、`slot_3`（手动存档槽，局内 Esc 菜单可一键存入）
- 每个存档文件内新增轻量 `meta` 头：`slot_id`、`label`、`saved_at`（`YYYY-MM-DD HH:MM`）、`day`、`phase`、`clock_text`、`difficulty_id`、`difficulty_name`、`level`、`gold`。
- 抽屉列表展示 4 张海玻璃卡片：非空槽位按时段自动匹配 3 张风景小图（`10:00~11:00` 用 `thumb_villa_morning.png`，`12:00~14:00` 用 `thumb_villa_noon_terrace.png`，`15:00+` 用 `thumb_villa_sunset_spa.png`），空槽位显示简洁「空存档槽」；选中卡片高亮亮青描边与暖金星标。
- 底部「删除存档」（带轻量防误删确认）+ 樱粉「读取存档」。

### 3. 「系统设置」抽屉（`scripts/ui/game_settings_store.gd`）
- 持久化至 `user://game_settings.cfg`，启动时由 [display_startup.gd](../../scripts/display_startup.gd) 自动读取并应用。
- 顶部 3 枚分段标签：`画面显示` / `音频` / `操作视角`：
  - **画面显示**：显示模式（`窗口` / `无边框全屏` / `独占全屏`）、常用分辨率下拉（`1600×900` / `1920×1080` / `2560×1440`）、画质预设（`中` / `高` / `极致`，对应 MSAA/阴影/环境光效档位）、`垂直同步` 开关。
  - **音频**：`主音量`、`音乐音量`、`音效音量` 三条青白海玻璃滑动条（`0% ~ 100%`），同步映射 `AudioServer` 总线并安全兼容尚未创建的子总线。
  - **操作视角**：`鼠标灵敏度` 滑动条（`0.2 ~ 2.0`）、`反转 Y 轴` 开关、`镜头平滑` 开关，接入 `world_character_controller.gd`。
- 底部「恢复默认」+ 樱粉「保存设置」（保存并立即应用）。

### 4. 「API 设置」抽屉（重构 `scripts/ui/title_api_settings.gd`）
- 彻底替换旧项目移植的 `temple_paper_palette.tres` 纸纹底板，全面换装碧蓝海玻璃控件，支持以嵌入式抽屉模式直接挂在主菜单右侧（同时保持独立弹出兼容，不破坏已有 `test_llm_port.gd`）。
- 完整保留并美化现有全部真实功能：
  - 顶部双通道切换：`自由对话` / `游戏助手`
  - `API 基础地址` 输入框
  - `模型 ID` 输入框 + 右侧紧凑按钮 `拉取模型`（弹出海玻璃模型列表菜单）
  - `API 密钥` 密文输入框
  - `请求流式用量统计` 复选框
  - 实时状态指示胶囊（带薄荷绿/琥珀/绯红小指示灯，显示测试延迟或保存结果）
  - 底部 `测试连接` + 樱粉 `保存配置`

---

## 四、 局内衔接与占位入口整合

1. **会话启动桥接**：在 [display_startup.gd](../../scripts/display_startup.gd)（现有 Autoload，避免无谓新增全局单例）中增加轻量运行请求字段：`pending_launch_mode`（`new_game` / `load_slot`）、`pending_difficulty`、`pending_slot_id`，并持有当前已加载的 `GameSettingsStore`。
2. **`clover_island.gd` 接入**：
   - 启动时读取 `DisplayStartup` 的待启动模式：若是 `load_slot` 则从对应槽位恢复 `shop / day_phase / opponent`；若是 `new_game` 则以选定难度启动全新对局；若是直接跑开发场景/命令行预览则保持原有默认行为不变。
   - 正常游玩模式下自动开启 `auto` 槽位保存（阶段切换与交易完成时异步队列落盘），无需再依赖 `--autochess-save` 命令行参数。
3. **`island_escape_menu.gd` 整合**：
   - **移除局内占位的「API 配置」按钮**（API 配置统一归口至标题界面，避免局内暂停菜单杂乱）；
   - 提供干净的局内暂停操作：`继续游戏`、`手动保存（槽位 1~3 快速覆盖/新建）`、`返回标题界面`、`退出游戏`。
   - 返回标题界面前先恢复 `get_tree().paused = false`、触发自动存档、释放光标，再 `change_scene_to_file("res://scenes/main_menu.tscn")`。

---

## 五、 文件规划

- **新增**：
  - `scenes/main_menu.tscn`（正式标题场景，设为 `project.godot` 主入口）
  - `scripts/ui/main_menu_controller.gd`（主菜单总控、3D 舞台挂载、左侧导航与右侧抽屉切换）
  - `scripts/ui/sea_glass_theme.gd`（碧蓝海玻璃统一样式工厂、斜切按钮/滑条/开关/输入框 StyleBox 生成）
  - `shaders/ui/sea_glass_blur.gdshader`（轻度屏幕背景模糊 + 海玻璃高光边着色器）
  - `scripts/ui/game_settings_store.gd`（系统设置数据模型、持久化与引擎应用）
  - `scripts/tools/test_autochess_checkpoint21.gd`（无头/实机综合回归测试）
- **修改**：
  - `project.godot`（`run/main_scene` 指向 `res://scenes/main_menu.tscn`）
  - `scripts/display_startup.gd`（开机加载系统设置 + 主菜单与海岛会话桥接）
  - `scripts/autochess/autochess_run_checkpoint.gd`（扩展 `auto + slot_1..3` 多槽位读写、元数据头、删除与最近存档查询）
  - `scripts/ui/title_api_settings.gd`（换装碧蓝海玻璃风格并支持右侧抽屉嵌入式挂载）
  - `scripts/island/island_escape_menu.gd`（移除占位 API 按钮，新增手动保存与返回标题界面）
  - `scripts/clover_island.gd`（消费主菜单启动参数、默认启用自动存档、接入返回标题信号）
  - `scripts/world_character_controller.gd`（读取系统设置中的鼠标灵敏度与反转 Y 轴参数）

---

## 六、 验收标准

1. **视觉与交互验收**：
   - 实机运行 `scenes/main_menu.tscn`，截取 5 态画面（洁净首屏、新开局、读档、系统设置、API 设置）与 5 张定稿效果图逐一对比：零局内 HUD、左侧 6 按钮齐全且无错字重叠、右侧抽屉流畅滑入滑出、3 张真实别墅风景小图正确显示。
2. **自动化测试（`test_autochess_checkpoint21.gd`）**：
   - 多槽位存档（`auto` + `slot_1..3`）写入、元数据校验、读取还原（天数/难度/流派/金币/棋盘一致）、删除与损坏文件容错全部通过；
   - 系统设置（显示/音频/操作）保存、重读、恢复默认全部通过；
   - 主菜单 5 态切换、无存档禁用「继续游戏」、有存档直读进入海岛、API 设置嵌入模式正常读写通过；
   - 主菜单 -> 海岛 -> 返回主菜单往返 0 报错、0 孤儿节点。
3. **既有回归零破坏**：
   - `test_llm_port.gd`、`test_autochess_checkpoint17b.gd`、`test_autochess_checkpoint18.gd`、`test_autochess_checkpoint19.gd`、`test_autochess_checkpoint20.gd`、`test_autochess_multiday_leak.gd` 全部保持 PASS。
