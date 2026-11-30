# 预览转场约定（Shared-element preview）

> 适用范围：`GalleryPreviewOverlay` / `MediaPreviewView` / `PreviewPagerView` /
> `ThumbnailRailView` / `PreviewScrollCoordinator` 以及网格回落相关的任何改动。
> 本文件随代码入库，改这些文件前先读一遍。

## 1. 状态只有一个来源

- **当前页 = `PreviewSession.currentItemID`**，由 pager 写入；
  网格 `previewFocusItemID`、hero、回落 frame 全部读它。
- 不要再引入第二份「当前页」副本（`selectedItemID` 只是 pager 的本地镜像）。

## 2. 页码必须读实时滚动位置，不能依赖 `settle`

`scrollViewDidEndDecelerating` / `scrollViewDidEndDragging` 在「快速连滑后立刻
下滑」时可能一次都不触发（下拉手势会打断减速）。**任何要用页码的时刻**
（尤其是开始回落）都必须走 `PreviewPagerController.liveIndex`
（由 `contentOffset / pageStride` 实时算出）。

历史事故：`ddd1198` 之前，真机上下滑返回会先回到第 1 张。

## 3. 回落坐标用真实偏移

- `scrollToPreviewItem` 发布的 `GalleryLayoutSnapshot` 里的 `contentOffsetY`
  必须是**真实** `scrollGeometry.contentOffset.y`；用请求的 `targetY` 会在
  内容不足、滚动被钳制时偏一整个视口（`4667c5b`）。
- `GalleryTileFrameStore.frame(for:)` 是 `globalFrames` 优先、快照兜底，别反过来。

## 4. 同一张图在同一帧只能出现一次

- 转场期间（`previewProgress < 0.999`）当前张的网格格位必须 `opacity 0`
  （`previewHiddenTileID`），否则背景一透出来就能看到飞行图正下方的同款小图，
  观感是「图片突然往下跳」。
- `pagerReveal` 是阶跃的（`>= 0.999` 才显示 pager），pager 与 hero 不能同时在场。
- hero 必须用 `PreviewImageProvider` 已解码的全尺寸图，并按该图真实比例算落点；
  用缩略图会出现画质突变和尺寸跳变。
- 打开时 chrome（返回键 / 标题胶囊 / 底部缩略图条）跟 hero 用同一个
  `openingProgress`：`chromeRevealProgress` 点击时 0，落位时 1。
  `chromeReveal` 只负责下拉时的淡出/回弹。
- `pagerReveal` 是 0/1 阶跃，**不能**直接挂在动画中的数值上：SwiftUI 只取
  终值，pager 会在飞行途中就按 1 画出来（加 `.animation(nil)` 只是把淡入变成
  第一帧瞬现）。飞行期间的显隐必须用离散状态 `showsCanvas`
  （`GalleryPreviewOverlay.isOpening` 取反），交接时在 `disablesAnimations`
  事务里翻 true；`pagerReveal` 只负责下拉开始时把 pager 立刻收起。

## 5. 背景网格的节奏

`PreviewHeroGeometry.backdropCover(progress:)`：覆盖度 = 1 − 已拉距离 / 140pt。
下拉第一像素开始露网格，到关闭阈值（140pt）时 100%，之后保持。

## 6. 交互锁：不存在

pager 与缩略图条**都不许**用 `isUserInteractionEnabled` 互相锁。
新触摸永远优先：controller 在 `scrollViewWillBeginDragging` 里
`stopProgrammaticAnimation`（用 `layer.presentation()` 取可见位置、清动画、
钉住 offset），从当前画面继续。

历史事故：`bf1c198` 只在「真的启动动画」时解锁，`started=false` 是常态，
导致 pager 永久禁用、拖条带后下滑失效（`bcefe0a` 修复），
`7062622` 彻底移除锁。

## 7. 验证要求

- 单元测试：`QingpianTests`（含 `PreviewHeroGeometryTests` 的曲线断言）。
- UI：`testPreviewRailDragThenPullDownDismisses`（冒烟，拖条带后仍可下滑）。
- 大图库探针用 **14 张**：9 张滚不动，24/60 张会让 XCUITest 无障碍快照超时。
- **交互锁 / 手势 / 转场这类问题模拟器经常复现不了**（SwiftUI 手势会绕过内层
  collection view 的交互开关），必须真机验证。
