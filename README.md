# 清片 · Qingpian

一款 iOS 本地照片/视频清理工具：**把不必要的图片和视频，一张张滑出去。**

- 全程本地处理，不上传任何文件
- 按文件夹扫描图片与视频，双列瀑布流浏览
- 清理页卡片式浏览：左右滑翻页、上滑标记删除、下划撤销
- 支持已标记列表、批量删除、撤销上一步
- 支持浅色 / 深色 / 跟随系统外观

## 运行

需要 Xcode 27+ 与 iOS 27 模拟器或真机。

```bash
# 生成工程（工程文件由 XcodeGen 管理）
brew install xcodegen
xcodegen generate
open Qingpian.xcodeproj
```

真机运行时，把 `project.yml` 里的 `DEVELOPMENT_TEAM` 改成你自己的 Apple 开发者团队 ID。

## 结构

```
Qingpian/
  App/        入口
  Design/     设计系统（颜色、字体、间距、玻璃材质）
  Models/     媒体数据模型
  Services/   扫描、删除、书签持久化
  State/      清理会话状态
  Views/      首页、照片页、清理页、预览页
QingpianTests/      单元测试
QingpianUITests/    UI 测试
```

## 测试

```bash
xcodebuild test -project Qingpian.xcodeproj -scheme Qingpian \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```
