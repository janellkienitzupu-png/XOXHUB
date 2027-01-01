# XOXHUB 1.9.14 公告识别验收

发布前用重新构建的测试程序跑完 [原题库 192 题](XOXHUB-1.9.14-notice-tests.xlsx)，再用完整离线包安装的模型测试 24 道新题。共 216 道，正文互不重复，均通过。常规自动检查另有 919 项通过。

## 离线安装包验收

将 ZIP 解压至含空格的路径，在隔离的用户目录执行 `Install-Model.command`，核对模型校验值、引擎启动和 7 项模型检查。DMG 与单独发布的安装包一致。下表中的新题不在原题库 Excel 内，点轮次可查看原文和以 UTC 表示的预期答案。

| 轮次 | 侧重点 | 通过 | 调用模型 | 重复读取新增调用 |
|---|---|---|---|---|
| [第 1 轮](../XOXHUB/Tests/Release-1.9.14/round-1.json) | 跨月、跨时区、缺失时区、周期排除 | 8/8 | 1 | 0 |
| [第 2 轮](../XOXHUB/Tests/Release-1.9.14/round-2.json) | 关联回复、孤立时刻、取消与改期 | 8/8 | 1 | 0 |
| [第 3 轮](../XOXHUB/Tests/Release-1.9.14/round-3.json) | 模拟断网恢复、错误来源、缺失正文和限定用户 | 8/8 | 2 | 0 |

## 原题库的三轮验收

原题库中除 168 道早期样本外，以下 24 道模拟题**每轮 8 道全部通过**。21 道由本地规则处理，3 道调用了本机 Qwen3 0.6B。逐题重复读取后，结果保持一致，额外模型调用为 0 次。

所有公告均为构造的测试文本。日期只用于验证解析逻辑，不能作为任何平台的重置日历。这组离线测试覆盖 X 原帖校验、回复关联、分类、时间计算和去重，无法测量官网或 X 的实际可用性、公告发现速度及漏报率。

表中时间统一为 **2027 年北京时间（UTC+8）**。测试程序按 UTC 核对。每轮第 1 题使用本机模型复核，其余题目走本地规则。

## 第一轮 · 区分额外重置和常规用量

[第一轮题目](../XOXHUB/Tests/Notices/round-1.json) · 8/8 通过

| 题号 | 平台 | 模拟公告原文 | 预期 | 本机结果 |
|---|---|---|---|---|
| 1-1 | Claude | Starting with our next launch, everyone will get a fresh Claude allowance on January 15, 2027 at 08:00 UTC. | 预告 01-15 16:00 | 预告 01-15 16:00 |
| 1-2 | Codex | After yesterday's outage, we have reset everyone's Codex usage. | 已重置 | 已重置 |
| 1-3 | Antigravity | We're resetting Gemini quota again for all Antigravity users. Enjoy! | 已重置 | 已重置 |
| 1-4 | Grok | Grok 使用限额将于北京时间 2027年1月19日 08:10 额外重置。 | 预告 01-19 08:10 | 预告 01-19 08:10 |
| 1-5 | Codex | We will reset passwords as a precaution. Codex usage is unchanged. | 排除密码重置 | 不计自动重置 |
| 1-6 | Claude | Claude 用户可以手动兑换重置卡，活动截止日期是 2027年1月9日。 | 排除手动兑换 | 不计自动重置 |
| 1-7 | Antigravity | The Antigravity quota reset was cancelled by the team this morning. | 撤销旧预告 | 撤销旧预告 |
| 1-8 | Grok | We will reset your Grok usage every month on the first day. | 排除例行周期 | 不计自动重置 |

## 第二轮 · 核对回复关系、时区与跨日

[第二轮题目](../XOXHUB/Tests/Notices/round-2.json) · 8/8 通过

| 题号 | 平台 | 模拟公告原文 | 预期 | 本机结果 |
|---|---|---|---|---|
| 2-1 | Grok | We will replenish everyone's Grok allowance on 2027-01-31 at 23:15 UTC. | 预告 02-01 07:15 | 预告 02-01 07:15 |
| 2-2 | Codex | 主帖　Codex usage limits will be reset tomorrow.<br>回复　At 8:10 pm PST! | 预告 01-03 12:10 | 预告 01-03 12:10 |
| 2-3 | Claude | 主帖　Claude will reset all usage today.<br>回复　已到账。 | 已重置 | 已重置 |
| 2-4 | Antigravity | 主帖　Antigravity 将于明天额外重置用量。<br>回复　已取消。 | 撤销旧预告 | 撤销旧预告 |
| 2-5 | Codex | Your Codex usage limits will be reset tomorrow at 1:30 AM PST. | 预告 01-01 17:30 | 预告 01-01 17:30 |
| 2-6 | Grok | 主帖　We will reset usage for everyone using Grok tomorrow.<br>独立帖　12:05 GMT | 不合并无关时间 | 预告时间待定 |
| 2-7 | Claude | We will reset Claude usage on January 30, 2027 at 8:30 PM EST. At 9am UTC we will hold a workshop. | 预告 01-31 09:30 | 预告 01-31 09:30 |
| 2-8 | Antigravity | We will reset Antigravity usage for everyone tomorrow at 15:30 local time. | 缺少明确时区 | 预告时间待定 |

第 2-5 题的模拟发帖时间为 UTC 1 月 1 日 03:59，当时太平洋标准时间仍是上一年 12 月 31 日 19:59。因此帖子中的“明天”是当地 1 月 1 日。

## 第三轮 · 来源异常、恢复与适用范围

[第三轮题目](../XOXHUB/Tests/Notices/round-3.json) · 8/8 通过

前五题先模拟读取异常，再用完整原文复测。异常时均拒绝采纳且没有调用模型。表中列出来源恢复后的判断。第 3-3 题核对的是预告区间的截止时刻，实际重置可以更早发生。

| 题号 | 平台 | 模拟公告原文 | 模拟异常 | 预期 | 本机结果 |
|---|---|---|---|---|---|
| 3-1 | Codex | Codex 更新补偿现已发放，所有用户的配额已经重新补满。 | 断网 | 已重置 | 已重置 |
| 3-2 | Claude | The planned reset for Claude users has been postponed to February 4, 2027 at 8:20 am UTC. | 作者不符 | 改期至 02-04 16:20 | 预告 02-04 16:20 |
| 3-3 | Antigravity | We will reset your Gemini quota within 10 minutes. | 来源站点不符 | 最迟 01-01 12:09 | 截止 01-01 12:09 |
| 3-4 | Grok | Grok 额外重置已取消，详情稍后公布。 | 原帖链接不符 | 撤销旧预告 | 撤销旧预告 |
| 3-5 | Codex | Codex reset complete. | 正文缺失 | 已重置 | 已重置 |
| 3-6 | Grok | All Grok usage limits have been reset for trial users. | 无 | 排除试用用户专享 | 不计自动重置 |
| 3-7 | Claude | We have not reset Claude limits. Ignore any previous speculation. | 无 | 排除否定陈述 | 不计自动重置 |
| 3-8 | Antigravity | Gemini usage limits will reset every two hours from now on. | 无 | 排除例行周期 | 不计自动重置 |

## 早期回归样本

[题库](../XOXHUB/Tests/Notices/)的七个子目录各有 3 轮、每轮 8 道，共 168 道早期样本。首次运行有 17 道答案不一致。开发期间修正了 16 道涉及的识别逻辑，另有 1 道更正了标准答案。修正后 168 道均通过回归测试，独立于上面的 24 道题统计。

更正答案的是 [year-boundary 第 2 轮第 8 题](../XOXHUB/Tests/Notices/year-boundary/round-2.json)。发帖时纽约仍为 2026 年 12 月 31 日 22:59，次日 18:30 对应 UTC 2027 年 1 月 1 日 23:30。原答案多算了一天，程序首次计算正确。

## 从源码复跑

需要 Apple 芯片 Mac、macOS 14 或更新版本、Apple Command Line Tools 及本地模型。首次安装模型时，在仓库根目录执行 `./packaging/install-notice-model.sh`。已安装者可跳过下载。确认模型就绪后，在仓库根目录运行以下命令。

```sh
(
  set -e
  model="$HOME/Library/Application Support/Tide/NoticeModel"
  ./XOXHUB/build.sh build test
  ./XOXHUB/build/Checks --model-qa "$model"
  for round in 1 2 3; do
    ./XOXHUB/build/Checks --notice-qa "XOXHUB/Tests/Notices/round-$round.json" "$model"
  done
)
```

复跑早期样本和离线包验收新题可在同一目录执行以下命令。

```sh
(
  set -e
  model="$HOME/Library/Application Support/Tide/NoticeModel"
  for path in XOXHUB/Tests/Notices/*/round-*.json XOXHUB/Tests/Release-1.9.14/round-*.json; do
    ./XOXHUB/build/Checks --notice-qa "$path" "$model"
  done
)
```

[验收程序](../XOXHUB/Tests/ChallengeChecks.swift)会比较预期与实测结果、检查异常时是否拒绝采纳，并确认重复读取没有增加推理次数。每轮还要求至少调用一次实际模型。要评估新版本对陌生表述的识别能力，请另备未使用过的样本。
