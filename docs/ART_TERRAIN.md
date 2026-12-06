# 手绘分层地形素材

2026-12-03，用户认可连续草地底图，否决此前道路、农田、盐田和桥，并要求按参考重做、统一透视，允许作物梢部越过田界。本轮保留 `base_landscape.png` 原像素，四类替换素材分别生成并独立摆放。草地 SHA-256 仍为 `FAA6EB77BA3CFFABB23382A441EC23227C79A1E6CD20F50DD436B87F971C3C5A`。

风格依据为[用户确认地图](media/art_direction_20261203/yongchang_wartime_map_preview.png)，裁出桥、田、盐池和道路的局部作为形状与投影参考。图像通过 OpenAI 内置 image_gen 生成，具体模型未返回；四张成品 PNG 原样保存，没有改色、裁掉作物或非等比拉伸。完整提示词、尺寸、参考裁剪及生成过程见[本轮记录](media/terrain_revision_20261203/generation.json)。

## 四层结构

| 层 | 内容与当前状态 |
|---|---|
| BaseLayer | 完整草地、水面和河岸，沿用用户认可底图 |
| SurfaceLayer | WestRoad、EastRoad、RiceField、SaltPan1–4 均为独立 Sprite2D，可分别移动和隐藏 |
| BuildingLayer | 新的小石桥；城墙、城门、民居等仍待后续制作 |
| DecorationLayer | 留给独立树木、石头和船，目前为空 |

这些是编辑分类。后续加入角色时，城门上层、树冠等仍需按前后关系设置遮挡，不能只靠固定类别层号处理全部遮挡。

## 当前资源

资源均在 `assets/art/terrain/terrain_starter_01/`：

| 文件 | 原始像素尺寸 | 使用方式 |
|---|---|---|
| base_landscape.png | 1536×1024 | 按0.5显示768×512，完全保留 |
| road_horizontal.png | 2172×724，透明 | 清淡浅米色路面；等比按64世界单位路高缩放，再以region裁取两段长度 |
| rice_field.png | 1536×1024，透明 | 薄田界、稻行和自然越界叶穗；完整原图按内容宽176等比显示 |
| salt_pan.png | 1619×971，透明 | 单个薄埂蓝灰盐池与小盐堆；四个独立实例，每个内容宽88 |
| stone_bridge_horizontal.png | 1402×1122，透明 | 依参考局部重新绘制的紧凑桥型；按内容宽180等比显示 |

田、盐池、桥保留整幅透明画布。制作时以 alpha≥128 的明确内容范围决定锚点和缩放，避免模型的极淡雾边或零星低透明像素影响摆放；此阈值只用于定位，不修改图片的 alpha，也不裁掉叶梢。全部实例 X/Y 缩放相同。桥面中心对齐(384,256)，道路与桥两端各重叠10世界单位以避免接缝。

## 查看和复用

在 Godot 打开 `scenes/levels/art/terrain_starter_sample.tscn`，按 **F6** 查看。四层可分别开关，第二层每个对象可独立选中、移动与替换。此样板不含 TileMapLayer、TileSet、程序描边或运行脚本依赖。

样板大小768×512。SampleCamera只供独立预览，将视觉层复制到其他场景时禁用样板相机。F5、主地图、既有碰撞/通行/建造/战斗规则不因本样板改变；正式接入需用实际地图几何校准水岸、道路和桥面。

`tools/art/build_terrain_starter_sample.gd` 是离线制作工具，只输出这个独立样板。再次运行会覆盖样板手工摆放，需要先将要保留的改动写回工具。更新本美术不要使用 `-RebuildMap`。

## 弃用版本

原 `roads_fields_overlay.png`、`bridge.png` 及更早的 `grass.png`、`dirt_road.png`、`water.png`、`riverbank.png` 和对应导入描述已从现用素材目录撤下，当前场景与工具不再引用。此前源图及生成/声明记录仅保留用于追溯，不代表采用；旧 TileSet 已撤销。

## 本轮验证

Godot 4.7.2实际运行 tools/check.ps1：**41组、2080项全部通过，0失败，各组stderr为空**。本轮没有运行-RebuildMap；装配工具退出0，stderr为空。新素材均有真实alpha并开启多级贴图。

原生Godot movie-writer渲染6帧，1280×720、likelyBlank=false。[本轮实机预览](media/terrain_revision_20261203/sample_overview.png)为最后一帧原样保存。两位Codex协作者目视检查：道路、田和盐池无明显白边或底色残留；稻穗叶尖未被矩形裁齐；桥接路无明显露水或断口，原先田外柔雾在草地上未形成明显光圈。认可底图的文件哈希保持不变，旧素材在代码/场景中无残留引用。

桥的前侧拱洞和深色轮廓仍比参考更醒目，体积感强于平面道路和盐田；当前为可供用户判断的重做版，不宣称所有透视与风格已通过用户最终验收。这里只覆盖独立地形样板，不代表完整地图、城墙城门或装饰已完成。全部本次测试进程已退出。
