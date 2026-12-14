# 安柏半人马 × 荧：正式骑乘动作
`riding_actions.gd` 是角色动作入口；`seated_riding.gd` 是已验收的待机 / 走 / 跑 / 跳坐姿。它们都是 Godot 程序动作，不是单骨架可脱离双人锚点播放的 FBX。骑手仅写荧，不写安柏、马或原资产。预览路径仍为 `res://scenes/tools/centaur_rider_lab.tscn`。

**预览**：默认在马上，N 下马、M 上马。1/2/3/4 待机、走、跑、跳，R 显隐骑手，Space 暂停，V 换镜头。只从已站稳的马左侧上下；移动中 N 先停，腾空时拒绝。上马 1.84 秒；下马 1.54 秒；两者使用独立动作曲线。没有可供踩踏的马镫。

**复用**：实例化 `riding_actions.gd` 的节点并添加到树，调用 `configure(amber_skeleton, horse_skeleton)`。外部先更新安柏和马骨架，再每帧调用 `sample(gait, phase_seconds, dt)`，gait=0/1/2/3。上/下马前由外部控制器确认停稳和左侧地面净空，填写 `ground_height`（世界 Y），再调 `request_mount()` / `request_dismount()`。用 `boarding_changed` 切换输入；下马完毕的 `grounded_at(Transform3D)` 给出地面控制交接位置。默认配置起于骑乘，`configure_on_ground(..., floor_y)` 可从马旁地面待机初始化。预览保持地面待机并接受 M 再上马，不替代游戏正式行走控制器。尚未接入正式地图、战斗或存档；不含野外坡地、多匹坐骑以及左右任选的适配。
