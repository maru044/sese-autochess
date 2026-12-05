# 02 Codex 任务书：恋活 139 条女性战斗动作批量提取 + VRM 动作测试场景

> **执行对象**：Codex  
> **目标工程**：`D:\角色卡\自走棋\色色自走棋`（Godot 4.7.2）  
> **配套精确清单**：[koikatsu_female_battle_139.csv](koikatsu_female_battle_139.csv)（共 139 条已核对女性战斗动画，含完整 `abdata` 包路径、控制器、状态、Clip 名与 `Unity PathID`）

---

## 一、 任务目标

1. **批量提取全部 139 条恋活女性战斗动作**：
   - 读取 [koikatsu_female_battle_139.csv](koikatsu_female_battle_139.csv)，从本机恋活资源目录提取全部 **17 套女性武器/战斗流派（88 条）+ `女 カットイン` 必杀技（51 条）= 共 139 条动画**，转换为 Godot 4.7.2 通用人形骨骼（VRM Humanoid）可直接播放的 `.tres` `Animation` 资源，并生成结构化索引 `manifest.json`。
2. **搭建独立可运行的 3D VRM 角色 & 战斗动作测试场景**：
   - 新建独立测试场景 `res://scenes/tools/battle_motion_sandbox.tscn`（及配套脚本 `res://scripts/tools/battle_motion_sandbox.gd`），**不改动主岛屿场景 `clover_island.tscn`**。
   - 在该测试场景中，支持自由切换 **`D:\重要资产\01 角色\VRM` 全部 49 位 VRM 角色**，并可自由切换、预览、循环和调速播放全部 **139 条战斗动作 + 3 条基础待机/走跑动作**。

---

## 二、 输入路径与既有管线参考

| 资源项 | 本机绝对路径 | 说明 |
| :--- | :--- | :--- |
| **恋活 `abdata` 源目录** | `D:\参考资料\KK\[ScrewThisNoise] Koikatsu BetterRepack RX22\abdata` | UnityPy 读取源 |
| **139 条女性战斗清单** | `D:\角色卡\自走棋\色色自走棋\plans\koikatsu_female_battle_139.csv` | 已从 `CharaStudio 动作索引.csv` 过滤出全部 `分组=バトル` 且 `分类` 以 `女` 开头条目 |
| **既有提取参考脚本** | `D:\重要资产\02 动作\03 恋活 RX22\指南与脚本\tools\import_koikatsu_locomotion.py` | 含 Studio 片段按名称与 `PathID` 提取并重定向到 Godot `.tres` 的现成实现 |
| **既有批量提取参考** | `D:\重要资产\02 动作\03 恋活 RX22\指南与脚本\tools\import_koikatsu_selected_20.py` 与 `build_motion_review.py` | 含批量导出、骨骼映射与审查表逻辑 |
| **基础待机/走跑参考** | `D:\重要资产\02 动作\03 恋活 RX22\Godot 动作\CharaStudio 待机步行跑步\` | `koikatsu_idle.tres` / `koikatsu_walk.tres` / `koikatsu_run.tres` |
| **49 位 VRM 角色库** | `D:\重要资产\01 角色\VRM\名册\*\*.vrm`（45 位）与 `D:\重要资产\01 角色\VRM\甘雨刻晴胡桃花火\*\*.vrm`（4 位） | 甘雨与刻晴各含普通版与 `_physics` 版，清单中可去重优先取修正/物理版或标注区分 |

---

## 三、 139 条战斗动作分类总览（明细见 CSV）

| 分类 | 条目数 | 包含内容 |
| :--- | :---: | :--- |
| `女 カットイン` | 51 | 全 17 种流派各 3 套必杀技 / 大招演出动画 |
| `女 格闘A` / `女 格闘B` / `女 気弾` | 18（各 6） | `攻撃1~4`、`防御`、`倒れる` |
| `女 片手剣` / `女 両手剣` / `女 盾と剣` | 15（各 5） | `攻撃1~3`、`防御`、`倒れる` |
| `女 小太刀1` / `女 小太刀2` / `女 棒・槍` / `女 槌・鎌` | 20（各 5） | `攻撃1~3`、`防御`、`倒れる` |
| `女 拳銃1` / `女 拳銃2` / `女 ライフル` / `女 弓矢` | 20（各 5） | `攻撃1~3`、`防御`、`倒れる` |
| `女 魔法杖` / `女 魔法本` / `女 投擲` | 15（各 5） | `攻撃1~3`、`防御`、`倒れる` |
| **合计** | **139** | **全部已核对 `Unity PathID`** |

---

## 四、 输出目录与工程规范

1. **战斗动作输出目录**：
   - `D:\角色卡\自走棋\色色自走棋\assets\animations\koikatsu_battle\`
   - 命名规范建议：`kk_battle_<分类英文slug>_<条目ID>_<clip_slug>.tres`（纯 ASCII 文件名，避免中文路径导入隐患）。
   - 生成索引：`assets/animations/koikatsu_battle/manifest.json`，每条记录包含：`id`、`category`（日文原分类）、`category_cn`（中文分类名）、`display_name`（原始显示名）、`clip_name`、`path_id`、`duration`、`fps`、`tres_path`、`loop_recommended`（攻击/倒地/Cut-in 默认 `false`，防御/待机可 `true`）。
   - 同时将 `koikatsu_idle.tres` / `koikatsu_walk.tres` / `koikatsu_run.tres` 复制一份到 `assets/animations/koikatsu_battle/locomotion/` 供测试场景快速切换对比。
2. **49 位 VRM 角色接入方式**：
   - 将 `D:\重要资产\01 角色\VRM` 下的 49 位 `.vrm` 整理复制到 `D:\角色卡\自走棋\色色自走棋\assets\characters\vrm_roster\<char_id>\<char_id>.vrm`（并在同目录生成 `roster_manifest.json`，记录 `char_id`、`display_name`、`vrm_path`）。
   - **Git 体积保护**：确认 `.gitignore` 已排除 `assets/characters/vrm_roster/` 与 `assets/animations/koikatsu_battle/*.tres`（或 `*.vrm`），避免二进制大模型污染 GitHub 轻量化代码仓库！
3. **提取脚本归档**：
   - 新编写的批量提取脚本请保存在 `D:\角色卡\自走棋\色色自走棋\tools\extract_koikatsu_female_battle.py`，支持命令行指定 `--csv`、`--abdata`、`--out` 与 `--limit`（方便先小批量试跑再全量跑）。
4. **Godot 4.7.2 `.tscn` 规范**：
   - 手写或生成的 `.tscn` / `.tres` 严禁凭空编造 `uid="uid://..."` 字段，统一依赖 `path="res://..."` 解析。

---

## 五、 独立测试场景功能要求（`res://scenes/tools/battle_motion_sandbox.tscn`）

1. **基础舞台**：
   - 明亮干净的展台地面（带 `1m` 网格标尺，方便观察角色脚底是否贴地、位移距离是否符合 `10×10` 棋盘单格 `1m` 尺度）+ 柔和三点光/太阳光 + 简单天空环境。
2. **角色切换与 MToon 渲染**：
   - 左侧/顶部 UI 提供全部 **49 位 VRM 角色**的搜索与下拉/列表切换。
   - 加载 VRM 后复用项目现有的 MToon/材质修复逻辑（参考工程内 `lumine` 的加载脚本，确保脸部、头发、衣裙正常渲染且无黑脸/透明异常），切换角色时自动释放旧实例避免显存泄漏。
3. **动作分类浏览与播放控制**：
   - 左侧/右侧面板按分类（`基础走跑`、`女 片手剣` ~ `女 弓矢`、`女 カットイン`）列出全部 139+3 条动作，支持关键词筛选、上一个/下一个快捷键（如 `Q/E` 或方向键）。
   - 播放控制条：**播放/暂停（空格）**、**重播（R）**、**循环开关**、**进度条拖动**、**倍速调节（`0.25x / 0.5x / 1.0x / 1.5x / 2.0x`）**、**根位移归零开关（原地预览 vs 真实位移）**。
   - 信息栏实时显示：当前角色名、当前动作分类与原始显示名、时长（秒）、当前帧/时间。
4. **自由观察镜头**：
   - 鼠标右键拖拽环绕角色、滚轮缩放、中键平移、`F` 键重置视角。

---

## 六、 验收标准

1. **提取完整性**：运行 `tools/extract_koikatsu_female_battle.py` 输出汇总报告，目标 **139/139** 条动作全部导出成功（若有极个别源包损坏或特殊状态需在报告中明确列出原因）。
2. **Godot 无报错导入**：执行 Godot 4.7.2 `--headless --import --quit` 全量导入新 `.tres` 与 VRM 无致命错误。
3. **实机抽测验证**：启动 `res://scenes/tools/battle_motion_sandbox.tscn`，至少实测切换 3 位不同体型 VRM 角色（例如 `lumine`、`raiden_shogun`、`huohuo`）播放 `女 片手剣`、`女 弓矢`、`女 魔法杖`、`女 カットイン` 动作，确认骨骼重定向正确、无手臂扭曲或角色飞天/穿地，并保留 2~3 张验证截图。
