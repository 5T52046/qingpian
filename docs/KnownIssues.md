# 待修问题

记录已确认、尚未修复的问题。修完一条就从本文件删除，并在 `Docs/FeatureLedger.md` 登记验证证据。

---

## 1. 关闭预览时回到最初点击的缩略图，而不是当前这张

**现象**：网格点第 3 张打开预览 → 左右滑到第 7 张 → 下拉关闭或点左上角返回，图片缩回**第 3 张**的位置。

**期望**：缩回**第 7 张**（当前显示的那张）的位置；背景网格的缩放锚点也应跟着当前这张。

**根因**：`GalleryPreviewPresentation.sourceFrame` 在打开瞬间计算一次，之后不再更新。

- `Qingpian/Views/GalleryView.swift:670` 构造 presentation 时写入 `sourceFrame`
- `Qingpian/Views/GalleryPreviewTransition.swift:165` 关闭时直接复用该值
- 网格锚点 `gridAnchor` 同源，因此网格也收到错误位置

**修复方案**（不动转场数学）：

1. `GalleryTileFrameStore` 增加 `globalFrames: [MediaItem.ID: CGRect]`，在已有 `.global` 几何回调里写入（现在只写 `tapFrame`）。
2. `MediaPreviewView` 增加 `onCurrentItemIDChanged` 回调（其 `currentIndex` 已存在，标题/页码在用）。
3. `LibraryView` 记录 `previewCurrentItemID`；关闭时用它在 `globalFrames` 取 frame 并重算 `gridAnchor`。
4. `HeroLayer` 打开用原 `sourceFrame`，关闭用新取到的 frame；`reduceMotion` 分支同步修改。

---

## 2. 打开预览时"闪一下"才到全屏，看不到从原位放大

**现象**：点击缩略图后没有连续的放大过程，而是短暂闪一下，随后直接是全屏预览。

**期望**：从被点缩略图的原位置、原大小连续放大到预览页的图片位置（与关闭时缩回原位对称）。

**候选原因**（尚未逐一排除）：

| # | 假设 | 如何验证 |
| --- | --- | --- |
| A | hero 取不到缩略图（`cachedImage` 返回 nil），显示纯色占位后突然换成真图 | 打开瞬间截帧，看飞行途中是否为纯灰/纯白 |
| B | 插入 overlay 与启动动画在同一事务里，首帧已按终值渲染 | 打开时加一帧延迟再启动动画，对比录屏 |
| C | 预览页 `opacity = presentationProgress` 的淡入过早盖住 hero | 检查 `MediaPreviewView.swift:100` 的曲线，逐帧看叠加关系 |
| D | 真机照片库的缓存键与网格 tile 使用的不同，导致 hero 缺图 | 真机复现 + 打印 cache 命中情况（临时探针，验完删除） |

**已排除**：模拟器 + demo 文件夹下，慢放 3.0s 录屏可见连续放大（19.0s 出现在被点位置 → 21.4s 铺满），实速 0.34s 内 20 帧无掉帧。说明**主路径在模拟器环境是通的**，真机复现差异需要单独查。

**参考素材**：用户提到"参考我发你的图片"，但该图片未随消息送达，需重新提供。
