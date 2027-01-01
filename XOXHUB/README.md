# XOXHUB 开发与测试

使用 macOS 14 或更新版本、Apple 芯片和 Apple Command Line Tools。基础功能无需外部依赖。本次使用 macOS 27.2.1、Swift 6.4.2 和 Swift 5 语言模式编译。

在仓库的 XOXHUB 子目录中运行以下命令。

```sh
./build.sh
./build.sh build test
./build/Checks --render
```

构建产物在 build/XOXHUB.app。运行 `./build/Checks --verify` 会短暂显示面板和测试弹窗，在测试窗口内依次点击四个背光按钮并核对边缘像素，还会验证关闭、重新启用和隐藏后恢复的颜色。用 `./build/Checks --lighting-qa` 单独运行背光验收，并在当前目录导出窗口内容与背光合成的 PNG。--render 可传入本机额度快照的路径以渲染界面。用下列命令验证真实系统文件事件的投递。应在允许 FSEvents 的普通终端中运行。

```sh
dir="$(mktemp -d /private/tmp/tide-test-XXXXXX)"
TIDE_TEMP_ROOT="$dir" ./build/Checks --alerts-qa
TIDE_TEMP_ROOT="$dir" ./build/Checks --signal-test "$PWD/build/XOXHUB.app/Contents/MacOS/XOXHUB"
```

`Quota.swift` 定义数据结构及官方输出解析，`Sources.swift` 处理 CLI 与回调，`Model.swift` 管理数据，`Desktop.swift` 控制窗口与鼠标触发，`Views.swift` 包含原生界面，`Portal.swift` 处理官方用量页面。`Lineup.swift`、`AgentPicker.swift` 和 `LinkEditor.swift` 管理布局、手势与链接。 `Hover.swift`、`TaskInfo.swift` 处理倒计时、完成摘要及其显示。

安装到固定位置之后再在应用里启用相应回调。不要在应用运行时移动包文件。

`Glow.swift` 在独立、忽略鼠标的窗口中绘制流动边框。测试程序可通过 `./build/Checks --render --loop` 导出 6 秒的 GIF 预览。

运行 `./build/Checks --jelly-qa` 可在三列测试窗口中模拟触顶、悬停、切换和移开，检查面板回弹及图标轮廓的宽高和停稳状态，并在当前目录生成 `drop.gif`、`hover.gif`。可用 `--snapshot` 指定本地额度快照。不传快照时，程序使用未连接状态测试。

运行 `./build/Checks --toast-qa` 会显示本地测试通知，检查从左到右的浮动顺序、连续弹窗、点击关闭和关闭背光时的动画，并在当前目录生成 `toast.gif`。

`LightingStyle.swift` 包含四种背光样式和切换控件。`CodexIndex.swift` 只读检查本机线程库的最新发布记录。运行以下命令可在临时目录独立验证备用检测、未读标记和去重。

```sh
dir="$(mktemp -d /private/tmp/tide-test-XXXXXX)"
TIDE_TEMP_ROOT="$dir" ./build/Checks --poll-test
```

## 双重置与后台同步

`OfficialPage.swift` 读取四家官网说明页，`OfficialPost.swift` 校验 X 发布者、原帖编号、文本与日期，`PublicResets.swift` 发现链接、协调独立查询和缓存。个人余额与重置日期保存在独立的用量快照。公开查询使用临时会话。每轮都向来源发请求，`ResetTransport.swift` 只在收到 HTTP 304 时复用该 URL 的解析结果。不会重用过期预告，也不让 X 嵌入接口的长期缓存掩盖更新。`Tests/TransportChecks.swift` 通过独立的 URLProtocol 测试条件请求、修改、到期和失败。悬停面板由 `ResetPair.swift` 绘制。

运行以下测试会查询公开页面和 X 官方接口，临时显示面板，在当前目录保存悬停、详情、日历和离线状态截图。可选参数 `--snapshot` 用于读取本机用量快照，截图会包含用量数值。默认单元测试使用本地样本。

```sh
dir="$(mktemp -d /private/tmp/tide-test-XXXXXX)"
TIDE_TEMP_ROOT="$dir" ./build/Checks --resets-qa
```

### 本地模型与分轮验收

`NoticeMeaning.swift` 在规则无法判定时检查来源、受众、时态与回复关系。`NoticeModel.swift` 使用离线 Qwen3 0.6B，仅允许输出四类标签。模型进程串行启动，54 秒内最多尝试 5 次，单次超时 8 秒。连续失败时依次等待 1、2、4、8、16 分钟。缓存最多保存 128 条摘要、分类和时间，最长复用 90 天。停用智能复核后仍会检查官网、原帖和个人用量。

在仓库的 XOXHUB 子目录中执行。首次安装约需下载 657 MB。安装脚本也接受本地缓存目录作为第一个参数，需包含与脚本校验值相符的模型和引擎压缩包。使用可选引擎时还需满足其运行环境要求。

```sh
(
  set -e
  ../packaging/install-notice-model.sh
  model="$HOME/Library/Application Support/Tide/NoticeModel"
  ./build/Checks --model-qa "$model"
  for round in 1 2 3; do
    ./build/Checks --notice-qa "Tests/Notices/round-$round.json" "$model"
  done
)
```

每轮使用不同的模拟公告并加载真实模型。验收同时检查重复读取不再调用模型、来源错误时拒绝采纳以及恢复后的结果。所有时间按 UTC 核对，只有日期范围时用范围终点检查边界。旧题保留在 `Tests/Notices` 的各子目录中。新一轮验收请另备新题，既有样本只用于回归。

## 工具栏和开关

`GlassSwitch.swift` 绘制玻璃开关，`ToolbarTool.swift` 控制小图标的悬停和回弹。执行以下命令可在独立测试面板上依次悬停并点击刷新、日历、通知、设置，验收图标的升起、挤压、回弹与稳定状态，并在当前目录导出 `toolbar.gif`。开关颜色及位置测试包含在 `--verify` 中。

```sh
dir="$(mktemp -d /private/tmp/tide-test-XXXXXX)"
TIDE_TEMP_ROOT="$dir" ./build/Checks --toolbar-qa
```

`NoticeDiscovery.swift` 从多个公开索引中查找链接。只有已通过平台和原帖验证的内容才能用于公告。近期公告类型由 `RecentNotice.swift` 识别，发布时间独立于个人限额、未来倒计时与日历事件。

`ChatWatch.swift` 识别网页按钮并区分等待、恢复和生成结束。`NativeWatch.swift` 只读检查 Antigravity 的等待状态，并提供可选的桌面按钮检测。`--alerts-qa` 使用隔离目录和离线 WebKit 夹具，显示测试队列和四种预设链接的刘海弹窗，导出本应用的窗口画面。运行这些检查不需要登录真实账号。

## 更新后的安装版验收

每次更新后先确认桌面替身打开的是刚装的版本，再对已运行的应用执行以下命令。默认安装位置为用户的 Applications 文件夹。需先构建相同版本的测试程序。请保留提醒开关开启，等待其他通知收起。

```sh
../packaging/verify-update.sh "$HOME/Applications/XOXHUB.app" "$PWD/build"
```

脚本检查本机签名和版本，用临时目录验证多平台回调，再验证面板、动画和背光。最后发送一个带空错误字段的 [Antigravity Stop](https://antigravity.google/docs/hooks/) 成功样例，并仅按安装版进程与窗口尺寸确认弹出一次、自动关闭和程序继续运行。会短暂显示测试窗口，不发送在线任务。

`GravityCompletions.swift` 只读核对 Antigravity 会话摘要与对应记录的最后一步。可运行 `./build/Checks --gravity-replay 会话UUID 最后一步编号` 检查指定会话最近一天内的完成记录及去重，默认不发弹窗。数据库正写入且记录未齐时会在下轮重试。
