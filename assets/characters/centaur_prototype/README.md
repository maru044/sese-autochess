# 安柏半人马 · 试作模型资产

这三份资产只供独立实验场景使用，不替换正式角色、原马或原安柏。

- `centaur_horse_short.glb`：唯一使用的 55% 短身马体。静立前后蹄轴距从 61.1 cm 缩到 53.2 cm。前肢与肩背插槽保持原位，后腿和尾整体前移；同步修正中轴平移动画和逆绑定，保留四腿长度、56 骨和 `Take 001` 的旋转。栗色材质与尾部遮罩嵌在 GLB 中。按用户侧视红线塑造腰下至马前腹的曲线，保留高位封口与低胸；胸身下部和四腿不变。
- `centaur_amber_upper.vrm`：衣身和皮肤物理裁线是源模型 `Y = 0.812 m`，保留手部、服装主体、头发、兔耳、八份材质和 47 组表情形变。保持原 VRM 骨架、逆绑定、VRM 扩展和弹簧数据；不缩放安柏。
- `centaur_waist.glb`：只保留贴身暗红布边遮缝，无外挂托盘或侧片。单位为米，`+Z` 向前。与人物一起从原马绑定腰点沿局部 -Z 后移 0.1115 m（相对上一轮前移 0.0285 m）；马骨骼腰点本身不动，仍由 `Spine3_05` 驱动，骨骼局部点 `(0,22.8961,-7.3137)` cm。此版并非人马统一网格或统一骨架。

马身以二游角色的轮廓为准：抬高腹线、收窄中段、柔化胸腹的过渡、收圆臀部并保护尾根。造型只修改派生马体网格；接缝使用保持闭合的重塑，四腿长度和 55% 比例不变。

## 手工雕刻版

当前马体使用第二次手工雕刻，由 `Centaur-Amber-Hand-Sculpt.blend` 手工定型后直接移植。使用原 GLB 的逐面索引与 UV 对应，保留该快照手工变动的全部 198 个顶点坐标；另仅修两对同位 UV 顶点的接缝法线/切线。原件未覆盖，独立可编辑副本为 `Centaur-Amber-Polished-v2.blend`。马身比例、UV、着色、封口、骨架/动作及权重与手改前一致。

`centaur_manual_sculpt.json` 记录源文件哈希和精确作者网格；构建过程最后用当前完整的手工版替换第一版手工补丁，在拓扑不同或导出更改时停止，而不是静默覆盖。重做旧拟合不能取代手工源文件；改用新模型时需重新证明顶点对应。

站立参考 `Take 001` 的 14.533 秒；安静待机可取 29.2–31.2 秒；慢走为 3.100–4.467 秒，疾驰为 1.333–2.000 秒。静态和步态由实验场景播放，勿将整条拼接时间线当作循环。

用 Python 3、NumPy 与 Pillow 重建（路径相对项目根）：

```powershell
python assets/characters/centaur_prototype/build_centaur_prototype.py --horse "D:/重要资产/horse.glb" --amber assets/characters/vrm_roster/amber/amber.vrm --out assets/characters/centaur_prototype
```

马源：[Horse by MAXDESIGN-3D](https://sketchfab.com/3d-models/horse-6d0f9c1ce82f41048a282b6c47a50684)，[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。修改：裁去头颈与鬃毛主体、保留尾巴、修改接缝权重并封口、调整表面粗糙度，并重绘尾毛卡片的颜色和透明遮罩。安柏沿用项目自带捐赠模型，请按原素材授权范围使用。
