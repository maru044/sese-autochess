# 检查点 23：四叶岛游戏助手（流式工具调用、军师与导演特权）及自由对话环境注入升级

> **状态**：✅ 已完成并独立验收通过（7 套测试 869/869 PASS, orphans=0）
> **前置基线**：`de1a3c3`（Checkpoint 21–22 碧蓝海玻璃主菜单、局内全套海玻璃 HUD/对话框、14:00 自动战斗流、F/H/弹匣交互收尾）
> **参考调研**：[四叶岛_流式对话与工具调用合并调研_20261214.md](../../docs/四叶岛_流式对话与工具调用合并调研_20261214.md)

---

## 一、 核心设计原则（已与 Master 敲定）

1. **双轨协议隔离，界面体验统一**
   - **角色自由对话（`DIALOGUE` · F 键呼出）**：**零改动保留**现有 `_squash_dialogue_messages()` 破限折叠、世界书深度注入、`<game>` 标签流式解析与对话模型配置，绝不往该通道塞原生 `tools` 字段，防止破坏破限结构。
   - **游戏助手（`ASSISTANT` · 局内按钮呼出）**：独立走标准 OpenAI Chat Completions 协议，升级为 **SSE 流式正文 + 流式 `delta.tool_calls` 聚合**，并直接复用现有碧蓝海玻璃对话面板 [llm_panel.gd](../../scripts/ai/llm_panel.gd) 与标题页独立的助手模型配置。
2. **定位清晰：普通「游戏助手」（不套 Miku 人设）**
   - 助手定位为四叶岛《色色自走棋》专业游戏助手，语气简洁、客观、准确，不硬装 Miku 口癖（Miku 继续保留在 `DIALOGUE` 世界书中）。
3. **只做有乐趣的能力，砍掉无意义的便捷遥控**
   - 不做远程买卡、传送、跳时段等破坏海岛漫游仪式感的遥控操作；礼物系统留待后续玩法设计。
   - 助手聚焦两大核心能力：**自走棋军师（只读查询与阵容建议）** + **别墅导演特权（安排/停止 H 演出、设置母狗当番）**。

---

## 二、 实施模块拆解

### 模块 A：SSE 流式工具调用底座（仅作用于 `ASSISTANT`）
1. **传输层升级**（[scripts/ai/chat_transport.gd](../../scripts/ai/chat_transport.gd)）
   - 为流式请求增加开关参数 `allow_tools: bool = false`（`DIALOGUE` 保持 `false`，沿用原有严格拒绝 `tool_calls` 的护栏；`ASSISTANT` 传 `true`）。
   - 在 `_read_stream()` 中新增按 `index` 聚合的流式工具调用累积器：
     - 跨包拼接 `id`、`type`、`function.name`、`function.arguments`（缺省字段不覆盖已有值）。
     - 同步捕获 `delta.reasoning_content`（兼容 DeepSeek 思考模式在工具续轮回传，不向 UI 展示、不入存档）。
     - 保留总响应上限，并为单条工具参数设长度上限；缺失合法结束帧、截断、拒答、重复/冲突 ID 或非法 JSON 时拒绝执行工具。
   - 流式结束时返回完整的 `message`（含 `content`、`tool_calls`、可选 `reasoning_content`）与 `finish_reason`，供客户端进入下一工具轮。
2. **客户端流式助手循环**（[scripts/ai/game_llm_client.gd](../../scripts/ai/game_llm_client.gd)）
   - `ASSISTANT` 请求改发 `stream: true`，有正文增量时通过现有 `partial` + `changed` 信号实时流式输出。
   - 收到合法 `finish_reason == "tool_calls"` 时：
     - 状态栏显示简短进度（如「正在查询局势」/「正在核对演出条件」），不把原始工具 JSON 或思考内容混进回复正文。
     - 经 `AssistantToolRegistry.execute()` 校验 schema 并执行后，按标准 `assistant(tool_calls) -> tool(tool_call_id)` 顺序回传续轮（保持最多 `MAX_TOOL_ROUNDS = 3` 轮上限）。
   - 绑定请求 generation ID：用户按 `Esc` 停止、切换对话对象或关闭面板时，丢弃迟到回调并作废未确认的写操作提议。

### 模块 B：局内「助手」入口与海玻璃面板接入
1. **局内海玻璃按钮**（[scripts/island/l1_summoning_shop_controller.gd](../../scripts/island/l1_summoning_shop_controller.gd) + [scripts/clover_island.gd](../../scripts/clover_island.gd)）
   - 在右上角玩家 HUD 旁新增小巧的海玻璃 **「助手」** 按钮（沿用 `SeaGlassHud` / `SeaGlassTheme` 样式，无廉价高光），并支持快捷键 `M`（无输入框焦点且未打开其他模态 UI 时触发）及 `ESC` 暂停菜单入口。
   - 点击后直接调用同一个海玻璃 `llm_panel.open_panel(LLM_CLIENT.ASSISTANT, "island_assistant", {"npc_name": "游戏助手"})`，独立保存助手聊天线程，与各角色 `DIALOGUE` 线程互不干扰。
2. **确认按钮交互防误触**（[scripts/ai/llm_panel.gd](../../scripts/ai/llm_panel.gd) + [scripts/ai/game_llm_client.gd](../../scripts/ai/game_llm_client.gd)）
   - 复用 `llm_panel.gd` 已有的回复下方确认按钮（`_confirm` / `action_offer()`），用于写操作提议确认。
   - 提议对象绑定当前天数、时段、回复轮次与存档态；关闭面板、重新生成或状态变更时自动失效，确认执行前二次复验合法性，且同一提议不可重复执行。

### 模块 C：四叶岛游戏助手提示词与 5 个实机工具
1. **重写助手提示词**
   - [assets/ai/assistant/助手职责.md](../../assets/ai/assistant/助手职责.md)：彻底清除 Prism Route 房车/建造/传送文案，写入《色色自走棋》六时段节律（`商店 / 热身 / 午餐 / 备战 / 战斗 / 休息`）、海岛三层空间、棋盘与 H/当番基础规则，以及工具调用纪律。
   - [assets/ai/assistant/工具使用.md](../../assets/ai/assistant/工具使用.md)：精确定义以下 5 个工具的调用时机、参数来源与确认提示规范。
2. **新增工具注册与实机桥接模块**：`scripts/ai/island_assistant_tools.gd`（挂载于 `clover_island.gd`）

| 工具名 | 类型 | 执行方式 | 功能与对接模块 |
| :--- | :--- | :--- | :--- |
| `get_island_status` | 军师只读 | 自动执行 | 读取当前天数与时段、Master 所在区域、金币/等级/经验/已激活羁绊、己方场上与备战席、11:00 后公开的敌方阵容、以及在场干员状态（位置、星级、性欲、是否在 H、是否当番、是否跟随） |
| `get_tactical_advice` | 军师只读 | 自动执行 | 调用 [autochess_lineup_advisor.gd](../../scripts/autochess/autochess_lineup_advisor.gd) `recommend()`，结合当前商店 5 格候选卡与今日公开敌方羁绊，返回结构化阵容优化、升星机会与对位建议 |
| `arrange_h_performance` | 导演特权 | 提议 -> 点击「确认安排」 | 按角色名/ID、目标区域或家具锚点、动作类型（或动作名）从 `AutochessHAnchorCatalog` 匹配合法组合（返回可用家具与纯中文动作名白名单）；确认后调用 `IslandHInteractionController.start_performance()` 开演 |
| `stop_h_performance` | 导演特权 | 提议 -> 点击「确认停止」 | 停止指定家具锚点或指定角色所在的当前 H 演出，调用 `IslandHInteractionController.stop_performance()` |
| `set_bitch_duty` | 导演特权 | 提议 -> 点击「确认设置」 | 为指定己方或客座角色开启或取消【母狗当番】项圈状态，对接 `IslandFInteractionController` / `AutochessFInteractionLogic` 当番接口 |

### 模块 D：角色自由对话环境注入升级（同步收尾）
1. **模板更新**（[assets/ai/worldbook/角色与场景.md](../../assets/ai/worldbook/角色与场景.md)）
   - 在现有 13 个字段基础上新增 4 个动态占位符（为空时自动省略整行，不污染提示词）：
     - `{{nearby_characters}}`：当前角色 6 米内其他在场干员及各自状态（方便自然聊起身边姬友或百合调情）。
     - `{{follower_state}}`：该角色是否正在跟随 Master，以及同行的另一位随行干员。
     - `{{run_and_battle_summary}}`：当前局势摘要（Master 等级/金币/主羁绊、上一场 14:00 胜负，以及该角色今日输出或击杀亮点）。
     - `{{context_role_note}}`：当前场景特殊身份（如 10:00 商店站台标注「当前为待售商品，售价 X G」；13:00/14:00 棋盘标注站位与对位）。
2. **上下文组装升级**（[scripts/island/island_f_interaction_controller.gd](../../scripts/island/island_f_interaction_controller.gd)）
   - 补齐上述 4 个字段的真实采集逻辑，并复用公共状态快照，避免与 `get_island_status` 重复拼装。
   - `h_partner_and_action` 中的动作名统一改用 `IslandHInteractionController.clean_action_name()`，消除对话上下文里的英文/作者/编号残渣。

---

## 三、 文件改动清单

- **新增**：
  - `scripts/ai/island_assistant_tools.gd`（四叶岛 5 个助手工具注册、状态快照与导演执行桥接）
  - `scripts/tools/test_autochess_checkpoint23.gd`（SSE 流式工具解析、助手工具闭环、确认防重入、环境注入与破限零退步全量测试）
- **修改**：
  - `scripts/ai/chat_transport.gd`（`allow_tools` 流式 `delta.tool_calls` 与 `reasoning_content` 聚合及结束校验）
  - `scripts/ai/game_llm_client.gd`（`ASSISTANT` 流式工具续轮、generation ID 取消保护、导演提议确认失效校验）
  - `scripts/ai/llm_panel.gd`（工具执行阶段简短状态显示、确认按钮状态同步）
  - `scripts/island/l1_summoning_shop_controller.gd` / `scripts/island/island_escape_menu.gd` / `scripts/clover_island.gd`（局内海玻璃「助手」按钮、`M` 快捷键、`ESC` 入口与工具绑定）
  - `scripts/island/island_f_interaction_controller.gd`（4 个新环境字段注入 + `clean_action_name` 接入）
  - `assets/ai/assistant/助手职责.md`、`assets/ai/assistant/工具使用.md`、`assets/ai/worldbook/角色与场景.md`

---

## 四、 验收标准（Headless 全量自动化 + 实机检查）

1. **SSE 流式工具解析单测**：覆盖 UTF-8 跨包、`tool_calls` 参数跨包拼接、交错多工具调用、缺失 `[DONE]` 或截断时工具执行次数为 `0`、`DIALOGUE` 通道仍严格拒绝 `tool_calls`。
2. **5 个实机工具验证**：
   - `get_island_status` 准确反映当前天数/时段、金币/羁绊、己方阵容及 11:00 前隐藏 / 11:00 后公开敌方阵容。
   - `get_tactical_advice` 返回真实的 `AutochessLineupAdvisor` 建议与商店候选信息。
   - `arrange_h_performance` / `stop_h_performance` / `set_bitch_duty` 均生成需确认提议；确认后真实触发 H 演出/停止/当番切换；重复点击、切阶段或关窗后旧提议正确失效。
3. **环境注入与零退步回归**：
   - 确认 `build_llm_context()` 正确注入 4 个新字段与清洗后纯中文 H 动作名。
   - 回归通过 `test_llm_port.gd`、`test_autochess_dialogue_glass.gd`、`test_autochess_checkpoint17b.gd`、`test_autochess_checkpoint22.gd` 与 `test_autochess_checkpoint23.gd`，全套 **0 失败、0 孤立节点**。
