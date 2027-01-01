<div align="center">
  <img src="docs/images/icon.png" width="90" alt="">
  <h1>XOXHUB</h1>
  <p>在 Mac 刘海下查看 AI 剩余额度、重置时间，以及任务完成与审批提醒。</p>
  <p><strong>macOS 14+ · Apple Silicon · SwiftUI · MIT</strong></p>
  <p><a href="https://github.com/janellkienitzupu-png/XOXHUB/releases/latest"><strong>下载 Mac 安装包</strong></a>　·　<a href="XOXHUB/XOXHUB使用指南.md">使用指南</a>　·　<a href="XOXHUB/README.md">开发与测试</a></p>
  <img src="docs/images/notch.png" width="440" alt="刘海面板中的四个智能体和剩余用量，使用演示数据">
</div>

## 开始使用

1. 从 [Releases](https://github.com/janellkienitzupu-png/XOXHUB/releases/latest) 选择一个安装包。**轻量版** `.dmg`（约 1.8 MB）含完整应用。**离线完整版** `-offline.zip`（约 659 MB）另含本机模型和推理引擎，解压即可找到同一个 DMG。升级时先从偏好设置退出旧版。
2. 双击 DMG，把 **XOXHUB** 拖进 **Applications（应用程序）** 或原安装位置。需要本机复核且已下载完整版时，保留完整解压目录，双击里面的 `Install-Model.command`。同版模型只需安装一次。
3. 在「应用程序」里双击 XOXHUB，会直接显示额度总览。希望从桌面打开时，可在访达选中应用，按 ⌘L 制作替身并放到桌面。
4. 鼠标向上碰到屏幕顶部中央即可再次展开。悬停查看倒计时，点图标查看详情，长按可添加、移除、替换或交换智能体。

应用不占用 Dock 或菜单栏。没有刘海的 Mac 使用主屏幕顶部中央。需要退出时，打开任一平台的详情，点右上角齿轮并滚动到底部。

**首次打开**　发布包采用本地临时签名，尚未经过 Apple 公证。遇到开发者验证提示时，请先核对来源和文件校验值，参阅 [Apple 关于安全打开 App 的说明](https://support.apple.com/zh-cn/102445)。也可在本机从源码构建。

## 连接你的工具

| 服务 | 用量和重置时间 | 完成与待确认提醒 |
| --- | --- | --- |
| Codex | 已登录的本机 Codex App Server | 本地完成、新回复与 PermissionRequest 回调 |
| Antigravity | 已登录的 `agy usage --json` | Stop 回调、本机完成记录和等待状态 |
| Claude | 官方用量页或 Claude Code 状态栏 | Claude Code 回调、对话窗口或桌面识别 |
| Grok | 官方用量页 | Grok Build 回调、对话窗口或桌面识别 |
| DeepSeek、Kimi、Gemini、ChatGPT 和自定义链接 | 手动记录 | 点击已添加图标，在对话窗口识别生成结束和确认按钮。可选关联桌面应用或接入本机事件。 |

点铃铛可测试完成和确认两种弹窗。点提醒可返回对应应用或对话，审批仍由你决定。桌面识别默认关闭，开启后需允许 macOS 辅助功能。网站或应用未提供可识别状态时可能漏报。详见[接入说明](XOXHUB/XOXHUB使用指南.md#任务通知)。

个人周期和官方额外重置分开显示。Mac 唤醒且应用联网运行时，约每分钟检查四家官网并核实发现的 X 公告。新预告直接弹出本地时间。若原帖只提供大致日期，进入预计范围后会显示「等待官方确认」。收到确认后，旧预告和日历中的对应时间会自动撤下。公开时间线限流或新帖收录延迟可能造成漏报。公告发布时间、双倍用量活动和重置卡到期日不会直接变成下次自动重置的时间。部分账号没有可读的余额或重置时刻，面板会显示当前状态。

<div align="center">
  <img src="docs/images/overview.png" width="305" alt="额度总览">
  <img src="docs/images/calendar.png" width="305" alt="重置日历">
  <p><sub>界面使用模拟数据</sub></p>
  <img src="docs/images/toolbar.gif" width="232" alt="悬停与点击工具栏图标的回弹动效">
</div>

### 可选的本机公告复核

应用先用本地规则识别公告。对于新出现的模糊表述，可使用 [Qwen3 0.6B](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF) 和 [llama.cpp](https://github.com/ggml-org/llama.cpp/releases/tag/b13880) 在 Mac 上离线复核。模型只做分类，日期、时区和回复关系都由程序核验。没有可信时间时不会自行生成时刻。

轻量版也可以在源码仓库根目录运行 `./packaging/install-notice-model.sh` 补装模型（下载约 657 MB）。两种安装方式均校验 SHA-256。重新打开应用，在偏好设置里查看「公告智能复核」和各来源本轮的读取情况。离线指安装和模型推理，查询官网、X 和在线账号仍需联网。关闭模型后，规则识别、用量查询和任务通知仍可使用。

查看 [1.9.14 验收记录](docs/verification-1.9.14.md) 和 [192 道公告测试题与答案](docs/XOXHUB-1.9.14-notice-tests.xlsx)。发布前还用解压后的离线包复核了 [三轮新题](XOXHUB/Tests/Release-1.9.14/)。

## 数据与隐私

- 账号额度、首页布局、回调备份保存在本机。应用可读取本机 Codex 会话中的项目名、标题和任务摘要，通知可能显示这些内容。共享屏幕前可关闭弹窗。
- Claude、Grok 和四个预设链接分别使用独立的 WebKit 登录会话。可选的任务回调会更新对应客户端配置，修改前会备份。卸载前请先在设置里关闭回调和登录启动。
- 应用运行时会访问四家公开的官方说明页，通过公开时间线、Radar Ultra、ResetToken、Antigravity Resets、AI Reset Alert、NextReset 和 AI Resets 查找原帖链接，再向 X 核验发布者与内容。公开查询不发送个人额度和任务内容。覆盖受网络、账号权限和公告格式影响，可能漏报或延迟。
- 复核只使用公开公告，模型按需启动、完成后退出。分类结果按发布来源与内容摘要缓存在本机，不需要云端 API 密钥。
- 详见 [数据来源、刷新频率及卸载方法](XOXHUB/XOXHUB使用指南.md)。

## 从源码构建

需要 Apple 芯片 Mac 和 Apple Command Line Tools。在仓库根目录执行以下命令。

```sh
./XOXHUB/build.sh
open XOXHUB/build/XOXHUB.app
```

运行测试和制作安装包可使用下列命令。DMG 和 SHA-256 校验文件会写入 `dist/`。

```sh
./XOXHUB/build.sh build test
./XOXHUB/build.sh
./packaging/make-dmg.sh
```

如需制作离线完整版，接着运行 `./packaging/make-offline.sh`。脚本从上游下载固定版本的组件，在临时目录校验并试装，生成含模型、安装命令和许可文件的 ZIP。

## 许可证

项目代码采用 [MIT 许可证](LICENSE)。离线包中的 [Qwen3 模型](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/tree/23749fefcc72300e3a2ad315e1317431b06b590a) 和 [llama.cpp](https://github.com/ggml-org/llama.cpp/releases/tag/b13880) 保留各自的上游许可。各平台的名称与商标归其所有者所有。XOXHUB 是独立项目，与所列服务商没有隶属关系。
