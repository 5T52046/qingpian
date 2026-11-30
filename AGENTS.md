# AGENTS.md

本文件规定在本仓库中修改代码时必须遵守的工作流程。
目标：**不允许把已经能用的功能改坏，并且任何结论都必须有证据。**

---

## 0. 铁律

1. **没有 checkpoint，不许开始改。**
2. **一次只改一件事。** 多件事必须拆成多次提交。
3. **没有测试/构建证据，不许说"已完成"。**
4. **不碰与本次任务无关的未提交改动。**
5. **出错时先回到最后一个可用的 checkpoint，而不是继续叠加修改。**
6. **先定位，再改。** 任何改动动手之前，必须先用代码路径 / 日志 / 逐帧截图
   说明问题的根因和触发条件；没有定位结论不许写代码。猜测要标注为猜测，
   并先设计验证手段。定位结论写在汇报里（文件:行 + 证据），再给方案。
7. **先确认方案，再开发。** 用户报问题后，先给「定位 + 方案 + 选项」，等用户
   明确确认再动手；未确认前不 commit、不安装。详见全局 `~/.codex/AGENTS.md` §1.1。

---

## 1. 开工前：建立可回退锚点

```bash
git status                  # 必须清楚当前有哪些改动、属于谁
git log --oneline -1        # 记住当前基线提交
```

- 如果工作区**有未提交改动**：先确认它们是否属于本次任务。
  - 属于本次任务 → 先 `git add -A && git commit -m "checkpoint: 改动前可用状态"`。
  - **不属于本次任务** → 不要提交，也不要覆盖；把它们的位置记下来，后续改动尽量避开同一文件；必须改时，先告知用户。
- 建立功能分支（除非用户要求在当前分支工作）：

```bash
git switch -c codex/<简短任务名>
```

## 2. 基线测试：改之前先证明"现在是好的"

必须在本机模拟器上跑一遍，并记录结果：

```bash
# 1) 构建
xcodebuild build -project Qingpian.xcodeproj -scheme Qingpian \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'

# 2) 全量测试
xcodebuild test -project Qingpian.xcodeproj -scheme Qingpian \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

- 全绿：记录下来（`Tests: N passed`），作为基线。
- 本来就是红的：**先把失败用例和原因报告给用户**，不要假装没看见，也不要以"反正原来就坏"为由忽略。
- UI 用例依赖演示文件夹（`--demo-folder /tmp/...`），缺失时要说明是环境问题还是真失败。

## 3. 实施：小步推进，每步都要验证

把任务拆成可独立验证的小步骤，每一步结束后：

1. 编译通过（`BUILD SUCCEEDED`，不是"看起来没报错"）；
2. 跑相关单元测试；
3. UI 相关改动跑相关 UI 测试或截图核对；
4. `git commit` 一次，提交信息说明"这一步做了什么、验证了什么"。

示例拆法（清理页重做）：

```
commit 1: 重构清理页视图结构，卡片正常显示（截图验证）
commit 2: 上滑时实时缩小（截图 + 数值验证）
commit 3: 卡片层级高于顶部胶囊（截图验证）
commit 4: 松手后飞入胶囊且不闪烁（逐帧截图验证）
```

### 3.1 回合切分与交接

- 单回合上限：25 分钟 / 30 次工具调用 / 1 个 commit / 2 张截图（长边 ≤ 900px）。
- 超限即停下汇报，写清「已完成 / 进行到 / 下一步」。
- 每回合结束覆盖重写 `Docs/HANDOFF.md`（模板见该文件），详细规则见全局 `~/.codex/AGENTS.md`。

## 4. 结论只给可复现的证据

禁止的说法：
- "应该好了"、"看起来正常"、"理论上没问题"

必须给：
- 构建结果（成功/失败 + 错误摘要）
- 测试数量与通过情况（如 `20/20 passed`）
- 关键交互的截图或逐帧结果（必要时说明截图时间点）

## 5. 出现回归时

1. **立刻停止继续叠加修改。**
2. 回到最后一个可用 checkpoint：

```bash
git stash push -m "wip: 出问题的改动"   # 或 git reset --hard <checkpoint>
```

3. 用最小改动重做，并说明"上次坏在哪、这次换什么方案"。
4. 如果连续两次尝试仍无法稳定，**主动告知用户现状，给出回退或换方案的选项**，不要继续盲目试错。

## 6. 环境与产物

- 构建产物目录：`build/`、`DerivedData/`（已在 `.gitignore`，禁止提交）。
- `.figma-export/` 为设计导出临时文件，已忽略。
- 真机安装：
  ```bash
  xcodebuild -project Qingpian.xcodeproj -scheme Qingpian \
    -destination 'id=<设备UDID>' -derivedDataPath build/device build
  xcrun devicectl device install app --device <设备UDID> \
    build/device/Build/Products/Debug-iphoneos/Qingpian.app
  ```

## 7. 提交规范

- 一次提交只包含一个逻辑变更。
- 提交信息首行 ≤ 50 字，说明"做了什么"。
- 正文说明：为什么改、怎么验证的、是否有已知限制。
- 不提交构建产物、临时探针测试、调试打印（`print("[DBG]...")`、写 `/tmp` 日志等）。

## 8. 临时调试代码

- 调试用代码必须明确标注 `// TEMP DEBUG`，**提交前删除**。
- 临时测试文件命名 `*Probe*`，完成后删除，不进入仓库。


---

## 9. 集成分支与发布门禁

### 9.1 唯一发布源

- `main` 是唯一发布源；功能分支不允许直接出包。
- 功能完成后必须 rebase 到最新 `origin/main`、验证、合回 `main`。
- 每次开工前先 `git fetch --all --prune`，并确认本地 `main` 不落后。
- 合并后删除或归档功能分支和工作树；不允许长期保留 detached HEAD 和未登记 WIP。

### 9.2 发布前必须通过

```bash
git fetch --all --prune
test -z "$(git status --porcelain)"
test "$(git rev-list --count HEAD..origin/main)" -eq 0
git branch -a --no-merged HEAD
git worktree list
```

任何一条不满足都禁止打包。未合入分支必须逐个确认：合并、删除或登记为暂停；不能假装不存在。

推荐直接运行：

```bash
Scripts/release.sh --check-only
```

脚本会检查分支、工作区、`origin/main` 包含关系、未合入分支和其他 worktree 脏改动。

### 9.3 版本与溯源

- 每次发布必须递增 `CURRENT_PROJECT_VERSION`；发布脚本默认使用时间戳 build 号。
- `Info.plist` 的 `GitCommitHash` 必须写入发布提交；`Scripts/release.sh` 会自动注入。
- App 设置页显示 `版本 x.y (build)` 和 `commit`。
- 发布后核对手机上显示的版本/build/commit 与 `build/release-provenance-*.txt` 一致。
- 功能状态记录在 `Docs/FeatureLedger.md`。
