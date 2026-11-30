# 预览页双向滚动同步技术方案

## 1. 背景

预览页当前使用 `TabView(.page)` 承载大图，底部使用 SwiftUI `ScrollView` + `ScrollViewReader.scrollTo(anchor: .center)` 承载缩略图栏。

这套实现能满足：

- 底部常驻缩略图栏；
- 当前缩略图边框高亮；
- 主图整页滑动、松手吸附；
- 点击缩略图跳转。

但不能满足：

- 主图翻页过程中，缩略图栏跟随手指连续滚动；
- 主图与缩略图栏的滚动进度严格同步；
- 拖动缩略图栏时，中间项实时联动主图。

根因是 `TabView` 不暴露连续 `contentOffset`，而 `scrollTo` 是事件驱动的离散动画：它只能在选中项变化后把栏“滚过去”，无法做到逐帧同步。

## 2. 目标

### 2.1 必须满足

1. 底部常驻横向缩略图栏，当前项有边框高亮。
2. 主图区左右滑动时，页面跟随手指连续位移；松手后带惯性吸附到上一张/下一张。
3. 主图翻页的同时，缩略图栏连续滚动，当前缩略图始终位于栏中心，两者进度同步。
4. 拖动缩略图栏时，中间项实时联动主图；松手后切换到最近项；点击缩略图直接跳转。

### 2.2 本版不做

- 缩略图选中项“变宽”动画。它会让缩略图中心点随选中状态变化，增加双向映射复杂度；本版用固定尺寸 + 边框/透明度高亮，优先保证同步稳定。
- 缩略图栏的多指缩放、拖拽排序。
- 预览页图片缩放。当前预览页没有缩放功能，本版不引入。

## 3. 总体架构

采用“单一连续进度 + 两个可连续读写 offset 的滚动容器”。

```text
                    ┌──────────────────────────┐
                    │ PreviewScrollCoordinator │
                    │  progress: CGFloat       │
                    │  settledIndex: Int       │
                    │  source: pager / rail    │
                    └────────────┬─────────────┘
                                 │
              ┌──────────────────┴──────────────────┐
              │                                     │
    ┌─────────▼─────────┐                 ┌─────────▼─────────┐
    │ 主图 Pager         │                 │ 缩略图 Rail        │
    │ UICollectionView   │                 │ UICollectionView   │
    │ 整页分页 + 惯性     │                 │ 固定尺寸 + 居中 inset│
    └───────────────────┘                 └───────────────────┘
```

关键原则：

- `progress` 是唯一连续真源，范围 `0...(items.count-1)`。
- 主图和缩略图栏都只是 `progress` 的视图，不允许一边用 `scrollTo` 去追另一边。
- 两个容器都支持 `setContentOffset(..., animated: false)`，因此可以逐帧同步。
- 只有在“松手吸附”和“点击跳转”时才使用动画。

## 4. 组件设计

### 4.1 PreviewScrollCoordinator

职责：

- 保存 `progress` 和 `settledIndex`；
- 接收主图/缩略图栏的滚动回调；
- 把进度分发给另一边；
- 处理双向同步的反馈环；
- 管理拖动来源和交互禁用。

建议接口：

```swift
final class PreviewScrollCoordinator {
    private(set) var progress: CGFloat
    private(set) var settledIndex: Int

    weak var pager: PreviewPagerController?
    weak var rail: ThumbnailRailController?

    func pagerDidScroll(progress: CGFloat)
    func pagerDidSettle(index: Int)
    func railDidScroll(progress: CGFloat)
    func railDidSettle(index: Int)

    func select(index: Int, animated: Bool)
}
```

同步规则：

- 主图滚动回调 → 更新 `progress` → `rail.setProgress(progress, animated: false)`。
- 缩略图栏滚动回调 → 更新 `progress` → `pager.setProgress(progress, animated: false)`。
- 两个容器在程序化设置 offset 时，内部设置 `isApplyingExternalOffset = true`，在 `scrollViewDidScroll` 中直接返回，避免互相触发。
- 主图开始拖动时，禁用缩略图栏用户交互；缩略图栏开始拖动时，禁用主图用户交互。松手后恢复。
- `settledIndex` 只在滚动结束/吸附完成时更新；标题、页码、视频播放、震动反馈使用它。

### 4.2 主图 Pager

用 `UICollectionView` 替代 `TabView`：

- 横向 flow layout；
- item 尺寸 = 容器尺寸；
- item 间距 = 0；
- `contentInsetAdjustmentBehavior = .never`；
- `showsHorizontalScrollIndicator = false`；
- `decelerationRate = .fast`；
- 自定义吸附，保证一次手势最多翻一页。

每个 cell 内嵌 `MediaPreviewPage`。cell 复用后通过 `.id(item.id)` 重建页面状态，避免图片状态串页。

滚动回调：

- `scrollViewDidScroll`：`progress = contentOffset.x / pageWidth`，逐帧上报。
- `scrollViewWillEndDragging`：根据当前页、拖动距离和速度计算目标页，写入 `targetContentOffset`。
- `scrollViewDidEndDragging` / `scrollViewDidEndDecelerating` / `scrollViewDidEndScrollingAnimation`：上报 `settledIndex`。

### 4.3 缩略图 Rail

用 `UICollectionView` 替代 SwiftUI `ScrollView`：

- 横向 flow layout；
- 固定 item 尺寸 `46 x 46`；
- item 间距 `6`；
- 左右 `contentInset = (railWidth - 46) / 2`，保证第一张和最后一张也能停在中心；
- cell 内使用现有 `ThumbnailView`，保留缩略图缓存和异步加载。

进度映射（固定尺寸，线性）：

```text
stride = 46 + 6 = 52
centerX(progress) = inset + progress * stride + 23
railOffset(progress) = centerX(progress) - railWidth / 2
progress(offset) = (offset + railWidth / 2 - inset - 23) / stride
```

首尾 clamp 到 `0...count-1`。

滚动回调：

- 用户拖动：`scrollViewDidScroll` 反算 `progress`，逐帧上报给 coordinator。
- 松手：`scrollViewWillEndDragging` 把目标 offset 吸附到最近缩略图中心。
- 停止：`scrollViewDidEndDecelerating` / `scrollViewDidEndScrollingAnimation` 上报 `settledIndex`。
- 点击：`didSelectItemAt` 上报 `select(index:animated:true)`。

高亮：

- 选中项：2pt 白色描边、opacity 1.0、轻微阴影；
- 非选中项：opacity 0.62；
- 选中索引来自 `settledIndex`，拖动过程中可用最近的 `focusedIndex` 做即时高亮。

## 5. 数据流

### 5.1 主图拖动

```text
手指拖动主图
  → UIScrollView.contentOffset 连续变化
  → pagerDidScroll(progress)
  → coordinator.progress = progress
  → rail.setProgress(progress, animated: false)
  → 缩略图栏逐帧跟随，当前项保持在中心
```

### 5.2 缩略图栏拖动

```text
手指拖动缩略图栏
  → rail.contentOffset 连续变化
  → railDidScroll(progress)
  → coordinator.progress = progress
  → pager.setProgress(progress, animated: false)
  → 主图逐帧跟随，中间项实时联动
```

### 5.3 松手吸附

```text
主图：按速度/位移计算 targetIndex
缩略图栏：按最近中心计算 targetIndex
  → 两边一起动画到 targetIndex
  → settledIndex = targetIndex
  → 标题、页码、视频、震动更新
```

### 5.4 点击缩略图

```text
tap(index)
  → select(index, animated: true)
  → pager 动画到 index 页
  → rail 动画到 index 居中
  → settledIndex = index
```

## 6. 边界与异常处理

- **第一张/最后一张**：靠 rail 的左右 contentInset 保证可居中；主图 offset clamp 到合法范围。
- **快速滑动**：主图一次手势最多跨一页，符合“上一张/下一张”；缩略图栏松手吸附到最近项。
- **拖动过程中点击**：拖动期间禁用对方交互，避免双指互相抢。
- **视频页**：拖动过程中暂停或保持当前视频，`settledIndex` 变化后再切换播放器；不要在每帧切换。
- **页面尺寸变化**：`viewDidLayoutSubviews` 中更新 pager itemSize 和 rail inset，再按当前 `progress` 恢复 offset。
- **无障碍**：保留 `preview.thumbnailStrip` 标识；缩略图 cell 内部仍使用 Button，保证 XCUITest 的 `strip.buttons` 可查询。
- **返回手势**：保留 `PreviewPopGestureDisabler`；主图横向滚动与下拉关闭通过同时手势协调。

## 7. 测试计划

### 7.1 单元测试

新增 `PreviewScrollMathTests`：

- progress 0 时，rail offset 使第一张居中；
- progress 为最后一项时，最后一张居中；
- progress → offset → progress 往返误差小于 0.5；
- 越界 progress clamp；
- 最近索引四舍五入正确。

### 7.2 UI 测试

复用并保证以下现有用例通过（基线中已失败的除外）：

- `testPreviewThumbnailStripSelectionAndEnds`
- `testPreviewSwipeDownMatchesBackButton`
- 预览页左右滑动、页码变化
- 预览页内容居中

新增/补充：

- 点击缩略图后标题与页码更新；
- 主图滑到下一张后，缩略图栏选中项同步变化；
- 拖动缩略图栏到中间项时，主图标题实时更新（按住不松手时断言）。

## 8. 实施步骤

1. 新增本技术文档。
2. 新增 `PreviewScrollMath` 纯函数和单元测试。
3. 用 `UICollectionView` 实现缩略图 Rail，替换现有 SwiftUI `ScrollView`，保持点击、吸附、首尾可达。
4. 用 `UICollectionView` 实现主图 Pager，替换 `TabView`，保留滑动、吸附、下拉关闭、视频播放。
5. 接入 `PreviewScrollCoordinator`，实现双向逐帧同步和反馈环保护。
6. 跑构建、单元测试、相关 UI 测试，截图核对。
7. 更新技术文档中的实测值和已知限制。

## 9. 风险与回退

主要风险：

- `UICollectionView` 与下拉关闭、导航返回手势冲突；
- cell 复用导致图片/视频状态串页；
- 逐帧 `contentOffset` 设置引发反馈环或掉帧；
- 现有 UI 测试依赖 SwiftUI 的可访问性层级。

回退策略：

- 每个步骤独立提交；
- 主图替换前先完成并验证 Rail；
- 若主图 Pager 出现无法稳定修复的回归，保留 Rail + 原 `TabView`，回退到“近似同步”方案；
- 所有构建产物和临时截图不提交。

## 10. 实施结果

### 10.1 已完成

| 模块 | 文件 | 说明 |
|---|---|---|
| 进度几何 | `Qingpian/Views/PreviewScrollMath.swift` | 缩略图栏 progress/offset 映射、主图翻页吸附规则 |
| 缩略图栏 | `Qingpian/Views/ThumbnailRailView.swift` | `UICollectionView` 固定 46pt cell、左右 inset、点击/拖动/吸附 |
| 主图 Pager | `Qingpian/Views/PreviewPagerView.swift` | `UICollectionView` 整页分页、连续 offset、自定义单页吸附 |
| 双向协调 | `Qingpian/Views/PreviewScrollCoordinator.swift` | 主图与缩略图栏逐帧互相同步、反馈环保护、交互锁 |
| 预览页接入 | `Qingpian/Views/MediaPreviewView.swift` | 替换 `TabView`，接入 coordinator、播放状态和下拉关闭 |

### 10.2 同步行为

- 主图拖动：`PreviewPagerView` 的 `scrollViewDidScroll` 逐帧上报 `progress`，coordinator 调用缩略图栏 `setProgress(animated: false)`。
- 缩略图栏拖动：`ThumbnailRailView` 的 `scrollViewDidScroll` 逐帧反算 `progress`，coordinator 调用主图 `setProgress(animated: false)`。
- 松手：两边分别吸附到最近页；`settledIndex` 更新标题、页码、播放器和震动。
- 点击：两边同时动画到目标页。
- 程序化设置 offset 时，两个 controller 都用 `isApplyingExternalOffset` 抑制 delegate 回调，避免互相触发。
- 动画期间设置 0.6s 超时兜底，避免中断后同步标志卡死；用户重新开始拖动时也会取消该标志。

### 10.3 验证记录

- 构建：`xcodebuild build`，`BUILD SUCCEEDED`。
- 单元测试：`PreviewScrollMathTests` 8/8 通过。
- UI 测试通过：
  - `testPreviewThumbnailStripSelectionAndEnds`
  - `testPreviewSwipeDownMatchesBackButton`
  - `testSwipeMarkAndBatchUnmarkFlow`
  - `testPreviewContentIsCenteredOnScreen`（需要 demo 文件夹包含视频资源）
- 逐帧录屏验证：在 176.0s–179.9s 的探针录屏中，主图连续横移的同时缩略图栏同步移动，选中缩略图保持在栏中心。

### 10.4 已知限制

- 本版缩略图栏使用固定 46×46 cell，只做边框/透明度高亮，不实现选中项变宽动画。
- `testDeleteConfirmationPrimaryActionUsesDeleteLabel` 仍是改动前就存在的清理页 UI 失败，与预览页无关。
- `testPreviewContentIsCenteredOnScreen` 依赖 `/tmp/QingpianDemo/功能演示.mov`。当前 demo 文件夹原本只有 `功能演示.mov.png`，缺少真实视频时该用例会在视频查询处失败；临时补入视频后该用例通过。补入视频会改变按固定数据集断言的清理/过滤用例，因此验证后已把临时视频移出，未改动 demo 目录。
- 因此完整 UI 套件在原始 demo 数据下的 2 个失败都属于既有数据/用例问题：清理页删除按钮用例、预览视频资源缺失；预览双向同步相关用例均通过。
- `preview.image` 的可访问性标识目前落在外层容器上，不改变视觉和交互；后续可再细化为图片元素本身。

## 11. 与 origin/main 的最终集成

预览分支原先基于 `59c26ef` 之后的一条清理动画线，`origin/main` 另有 11 个提交。最终集成分支为 `codex/preview-full-merge`，合并 `origin/main` 的 `8d1d8c6`：

- `58e1b73` 上滑标记：卡片按轴缩到 24×24，圆角 24→8
- `4d8eb3d` 上滑标记：下一张卡片随拖动淡入并放大
- `d7a9008` 清理页卡片宽度上限 362
- `77668fe` 下滑撤销：反向播放标记动画
- `f64b337` 下滑撤销：拖动时胶囊轻微被拉出
- `379aba7` 照片页底栏改为「清理 / 选择文件夹 / 更多」
- `704bcc7` 已标记删除弹窗补回删除入口
- `6a99043` 修复切换卡片闪上一张
- `1d6203d` 修复终点菱形和圆角跳变
- `b2f6d2e` 下滑撤销镜像上滑并保持胶囊小图
- `8d1d8c6` 修复上滑落地一帧闪下一张

### 11.1 SwipeDeck 冲突取舍

合并冲突只涉及 `Qingpian.xcodeproj/project.pbxproj` 和 `Qingpian/Views/SwipeDeck.swift`。`SwipeDeck` 采用混合行为：

- 收紧阶段隐藏全部底卡，避免全尺寸下一张或占位卡从缩小卡片后面露出。
- 卡片按自身中心先完成主要收缩，最后 28% 才向胶囊位移。
- 收缩完成后，在飞入胶囊的末段淡入下一张卡。
- 保留 `MarkLiftGeometry` 的非等比尺寸/圆角曲线。
- 保留 `landFlight` 的单事务落地，避免一帧闪下一张。

### 11.2 最终验证

- `BUILD SUCCEEDED`
- 单元测试：`46/46` 通过
- 关键 UI 用例：`8/8` 通过
- 完整 UI 套件：原始 demo 数据 `19/20`，唯一失败是缺少 `/tmp/QingpianDemo/功能演示.mov`；临时补入视频后 `testPreviewContentIsCenteredOnScreen` 通过
- 慢速上滑录屏逐帧核对：卡片从中心缩小到 24×24 期间背景无底卡泄漏，卡片离开后才出现下一张
