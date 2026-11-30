# 功能台账

每次完成一个功能，必须更新本文件。状态只允许：`WIP`、`已合入 main`、`已发布`、`暂停`、`废弃`。

| 功能 | 关键分支/提交 | 状态 | 验证 | 发布版本 |
|---|---|---|---|---|
| 预览页双向缩略图同步 | `codex/preview-progress-sync` / `eead85f` | 已合入 main | 单元 46/46，关键 UI 8/8，慢速上滑/拖动录屏逐帧核对 | 1.0 (202611071743) |
| App 图标替换为花瓣版 | `74662a2` | 已合入 main | 1024×1024 且无 alpha；IPA 内 120px 图标确认为新图；已装真机 | 1.0 (202611111123) |
| 共享元素预览转场（网格 → 预览页 Hero 飞行） | `codex/gallery-pinch-no-black-frame` / `48909f5` | 已合入 main | 单元 64/64；`PreviewHeroGeometryTests` 11 例钉住两端交接；照片项/视频项逐帧录屏；下拉关闭用例通过 | 1.0 (202611101740) |
| 清理页上滑标记动画 | `origin/main` / `58e1b73..8d1d8c6` | 已合入 main | UI 标记/撤销用例通过，逐帧确认无底卡泄漏 | 1.0 (202611071743) |
| 清理页卡片收紧修复（中心锚点、隐藏底卡） | `899d63a` + 合并冲突手工移植 | 已合入 main | 慢速上滑录屏确认 | 1.0 (202611071743) |
| 首页网格双指缩放 | `619f90f` | 已合入 main | 捏合 UI 用例通过 | 1.0 (202611071743) |
| 照片页底栏「清理 / 选择文件夹 / 更多」 | `379aba7` | 已合入 main | 底栏 UI 用例通过 | 1.0 (202611071743) |
| 已标记删除弹窗删除入口 | `704bcc7` | 已合入 main | 对应清理页 UI 用例通过 | 1.0 (202611071743) |
| 发布门禁 / 构建版本信息 | `20ca337`、`fded611` | 已发布 | 门禁 check-only 通过；设置页 buildInfo UI 用例通过 | 1.0 (202611071743) |
| 标记落地胶囊缩略图闪一下 | `codex/fix-mark-pill-handoff` / `697eb14`、`d70191f` | 已发布 | 单元+标记/撤销 UI 48/48；慢速上滑录屏逐帧核对 | 1.0 (202611072223) |
| 飞行中胶囊保持上一张、落地遮住后换图 | `codex/fix-pill-handoff-cover` / `7047fe3`、`a011df3` | 已发布 | 单元+标记/撤销 UI 48/48；慢速上滑录屏确认飞行中不提前换图 | 1.0 (202611072312) |
| 撤销时胶囊离开即切换下一张 | `codex/fix-undo-pill-handoff` / `f92d171`、`de61903` | 已发布 | 单元+标记/撤销 UI 48/48；胶囊缩略图不再显示加载圈 | 1.0 (202611080009) |
| 标记飞行末帧与胶囊槽位精确对齐 | `codex/mark-final-frame-alignment` / `40b4576`、`06d70bd` | 已发布 | 单元+标记/撤销 UI 48/48；动画 completion + 最终帧保持；慢速上滑逐帧核对 | 1.0 (202611080111) |
| 方案 B：飞行期间冻结胶囊计数与槽位布局 | `codex/plan-b-flight-overlay` / `08b86d7`、`e6c79cd` | 已发布 | 单元+标记/撤销 UI 48/48；飞行开始即显示落地数量，槽位不因文本宽度变化 | 1.0 (202611080203) |
| 方案 B：飞行末帧与胶囊共用 PillThumbnail | `codex/pill-thumbnail-shared` / `663c10c`、`67b8b05` | 已发布 | 单元+标记/撤销 UI 48/48；飞行最后一帧使用胶囊同一 View | 1.0 (202611080310) |
| 上滑飞行中叠出第二张缩略图 | `codex/cleanup-mark-clip` / `1aa9b9c` | WIP | 飞行截帧确认只剩一张图；标记/撤销 UI 2/2；完整 65/66，补齐 `功能演示.mov` 后 66/66 | 待发布 |
| 上滑标记末帧突然加速缩小 | `codex/cleanup-mark-final-ease` / `56f5bc7` | WIP | 60fps 逐帧确认原末帧跳变 8–10pt；改为 80ms ease-out；标记/撤销 UI 2/2 | 待发布 |
| 下一张卡片随上滑同步淡入 | `codex/cleanup-next-card-crossfade` / `361d2db` | WIP | 拖动开始按 liftPhase 淡入，24×24 时 100%；飞行截帧 + 标记/撤销 UI 2/2 | 待发布 |
| 下一张卡片阴影保持不淡出 | `codex/cleanup-next-card-shadow` / `87c0f3d` | WIP | 阴影只随 isCurrent 飞行卡片淡出；标记/撤销 UI 2/2 | 待发布 |
| 首页 2 列→1 列黑屏修复 | `codex/gallery-pinch-no-black-frame` / `1295a48` | WIP | 捏合期间按一列布局预留滚动高度；单测+捏合 UI 11/11；20ms 截帧无空白 | 待发布 |
| 捏合可在 1/2/3 列之间反复切换 | `codex/gallery-pinch-no-black-frame` / `de22e07` | 已合入 main | 改用 UIKit 捏合识别器，每次手势都回调；捏合不再误开预览；全量 69/69 通过 | 待发布 |
| 预览页横滑露出右侧空白 | `codex/gallery-pinch-no-black-frame` / `2b4cbe6` | 已合入 main | 关闭手势仅在竖向主导时生效；横滑逐帧不再出现背景带；全量 72/72 | 待发布 |
| 预览页缩略图条通栏 | `codex/gallery-pinch-no-black-frame` / `1218d9f` | 已合入 main | 缩略图条去掉左右 16pt 内边距，截帧确认覆盖 0..全宽；全量 72/72 | 1.0 (202611081950) |
| 预览页翻页 40pt 间距 | `codex/gallery-pinch-no-black-frame` / `9950fee` | 已合入 main | 页间 40pt 间距，逐帧实测 120px=40.0pt；全量 74/74 | 待发布 |
| 只看已标记删除的图片（旧分支） | `codex/只看已标记删除的图片` / `a5a66cd` | 废弃 | 功能已由 main 的 `GalleryFilter.markedImages` 实现；该分支为 10-30 旧快照，合并会把 `LibraryView` 回退 211 行 | — |
| 照片/视频展示（旧分支） | `codex/照片/视频展示` / `831b775` | 废弃 | 视频预览已在 main 实现（`preview.video` 用例通过）；该分支为 10-30 旧快照 | — |
| 下一张卡片同步淡入 / 阴影保持（另一套方案） | `codex/cleanup-next-card-shadow` / `87c0f3d` | 暂停 | 实现方式与 main 已发布的「飞行末帧共用 PillThumbnail」冲突，合并会删掉该覆盖层；需重新做末帧视觉核对后才能合入 | — |
| 旧 worktree 中的 Figma/视觉实验 | `25d1`、`388d`、`9587` 等未提交改动 | 废弃 | 旧快照，合并会回退当前清理页/首页 | — |

## 更新规则

1. 每个功能完成后，记录分支、关键 commit、验证证据。
2. 功能合入 `main` 后才可从 `WIP` 改为 `已合入 main`。
3. 发布后填写版本号，并确认 App 设置页显示的版本/build/commit 与发布记录一致。
4. 暂停功能必须写清楚 stash/补丁位置和已知问题，不允许只留在某个 worktree 里。


## 当前发布记录

- 版本：`1.0 (202611071743)`
- 提交：`c24b8e2`
- IPA：`/Users/edy/Desktop/清片-1.0-202611071743.ipa`
- Archive：`build/Qingpian-Release-202611071743.xcarchive`
- 发布脚本单测：`QingpianTests` 46/46 通过
- 合并后关键 UI：8/8 通过；完整 UI 原始 demo 数据 19/20，唯一失败为缺少 `功能演示.mov`，临时补入后 20/20


## 最新发布记录（标记落地闪图修复）

- 版本：`1.0 (202611072223)`
- 提交：`9675ae7`
- IPA：`/Users/edy/Desktop/清片-1.0-202611072223.ipa`
- Archive：`build/Qingpian-Release-202611072223.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；慢速上滑逐帧确认胶囊槽位提前持有同一缩略图


## 最新发布记录（胶囊交接修正）

- 版本：`1.0 (202611072312)`
- 提交：`f7f0ef1`
- IPA：`/Users/edy/Desktop/清片-1.0-202611072312.ipa`
- Archive：`build/Qingpian-Release-202611072312.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；飞行阶段胶囊保持上一张


## 最新发布记录（撤销胶囊交接）

- 版本：`1.0 (202611080009)`
- 提交：`548d971`
- IPA：`/Users/edy/Desktop/清片-1.0-202611080009.ipa`
- Archive：`build/Qingpian-Release-202611080009.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；撤销时胶囊离开槽位即换下一张，槽位不显示加载圈


## 最新发布记录（标记末帧对齐）

- 版本：`1.0 (202611080111)`
- 提交：`fc1af46`
- IPA：`/Users/edy/Desktop/清片-1.0-202611080111.ipa`
- Archive：`build/Qingpian-Release-202611080111.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；真实槽位测量 + 动画 completion + 最终帧保持


## 最新发布记录（方案 B 布局冻结）

- 版本：`1.0 (202611080203)`
- 提交：`f8214dc`
- IPA：`/Users/edy/Desktop/清片-1.0-202611080203.ipa`
- Archive：`build/Qingpian-Release-202611080203.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；飞行开始即固定胶囊数量与槽位布局


## 最新发布记录（共享胶囊缩略图）

- 版本：`1.0 (202611080310)`
- 提交：`58e416c`
- IPA：`/Users/edy/Desktop/清片-1.0-202611080310.ipa`
- Archive：`build/Qingpian-Release-202611080310.xcarchive`
- 验证：构建成功；单元+标记/撤销 UI 48/48；飞行末帧与胶囊共用 PillThumbnail


## 最新发布记录（预览翻页后下滑回落到当前张）

- 版本：`1.0 (202611121215)`
- 提交：`ddd1198`
- IPA：`build/Qingpian-Release-202611121215-ipa/Qingpian.ipa`
- Archive：`build/Qingpian-Release-202611121215.xcarchive`
- 验证：QingpianTests 63/63；14 张探针 `pullBegan liveIdx=9 id=img_005`；真机确认回落正确；设备侧版本 `1.0 (202611121215)`
- 修复：回落坐标改用真实滚动偏移（`4667c5b`）；回落页码改用实时滚动位置（`ddd1198`）


## 最新发布记录（预览转场：页码 / 重影 / 网格渐显）

- 版本：`1.0 (202611121346)`
- 提交：`ef5dda1`
- IPA：`build/Qingpian-Release-202611121346-ipa/Qingpian.ipa`
- Archive：`build/Qingpian-Release-202611121346.xcarchive`
- 验证：QingpianTests 63/63；14 张探针三项（页码、无重影、网格 50% 显影）；真机确认；设备侧版本 `1.0 (202611121346)`
- 修复：`ddd1198` 回落页码读实时偏移 / `915ebcb` 去掉同图重影 / `320cd9e` 网格从下拉第一像素渐显、松手 100% / `ef5dda1` 转场期间隐藏当前格位


## 最新发布记录（缩略图条联动解锁）

- 版本：`1.0 (202611121421)`
- 提交：`bcefe0a`
- IPA：`build/Qingpian-Release-202611121421-ipa/Qingpian.ipa`
- Archive：`build/Qingpian-Release-202611121421.xcarchive`
- 验证：QingpianTests 63/63；探针三种条带操作 `started=false`（confirm 旧 0.5s 锁是纯等待）；真机确认拖条带后仍可下滑
- 修复：`bf1c198` 条带联动改用真实动画结束回调解锁 / `bcefe0a` 补上「无动画时立刻解锁」（此前导致拖条带后下滑失效）


## 最新发布记录（预览交互：触摸即接管）

- 版本：`1.0 (202611121517)`
- 提交：`ac26bcb`
- IPA：`build/Qingpian-Release-202611121517-ipa/Qingpian.ipa`
- Archive：`build/Qingpian-Release-202611121517.xcarchive`
- 验证：QingpianTests 63/63；UI 冒烟（拖条带后下滑）通过；真机确认连续快滑与条带中断手感
- 变更：移除 pager / 缩略图条之间全部 `isUserInteractionEnabled` 锁；新触摸用 `stopProgrammaticAnimation` 接管在途动画；新增入库文档 `Docs/PreviewTransition.md`
