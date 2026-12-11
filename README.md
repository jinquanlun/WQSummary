# WQSummary — 微信聊天 AI 日报 · 待办 · 灵感 · 问答 · 账单助手 (iOS)

> 直接在 iPhone 本地读取微信聊天数据库，结合任意 **OpenAI 兼容大模型**（DeepSeek / OpenAI / Gemini / OpenRouter / 硅基流动 / 火山方舟 / 通义千问 / 本地 Ollama 等），一键生成**群聊日报、待办提醒、灵感票根、本地缓存 AI 问答与转账红包账单**。

---

## 核心功能

- **零导出直读微信数据库**：基于 `worse_query`（支持未修补 iOS 版本，保留 App Group 签名）直接读取微信容器 `WCDB_Contact.sqlite` 与 `message_*.sqlite`（完整解析 Protobuf 备注/群名、`OpenIMContact`、微信标签、`WCDB_CT_Message` Zstd 压缩消息与多账号切换）；也支持手动导入 `.sqlite/.zip` 文件作为备用方式。
- **极简白绿 / 黑绿主题（WeChat & Fomo 风格）**：支持「跟随系统 / 浅色·白绿 / 深色·黑绿」一键切换，高对比度原生 SwiftUI 卡片设计。
- **群聊日报总结（参考专业群聊日报结构）**：
  - 支持 **完整版群日报** 与 **简化版群日报** 双模式
  - **本地精确统计（零幻觉）**：活跃人数、时间跨度、**话唠榜**发言条数、**熬夜冠军（23:00–06:00）**均在本地 Swift 直接统计，再由 AI 提炼深度内容
  - 包含：热点话题与热度分布、实用教程与资源分享（保留原链接）、重要消息汇总、有趣对话/金句、群内 Q&A、已拍板决策、悬而未决分歧、热门词云
  - 支持一键复制 **Markdown** 或导出独立 **HTML 日报页面**
- **单次请求联合提取**：一次 JSON 请求同时产出 **群聊日报 + 待办事项（支持到期本地通知）+ 灵感票根**，支持 30 天以前任意历史区间与自定义日期范围，内置 iPhone 本地离线 Apple Vision 图片文字 OCR。
- **会话页深度自定义配置**：
  - 全局配置：默认进入视图、排序方式（最近活跃 / 消息最多 / 名称）、显示选项、自定义会话分组（如「投研」「AI学习」「核心项目」）、默认分析偏好
  - 单会话配置：自定义显示名称、归入自定义分组、专属日报模式、专属 AI 模型覆写、专属分析提示词（内置投研 / AI工具 / 工作项目 / 吃瓜金句快捷模板）
- **通用自定义 AI 模型配置**：支持保存多个 OpenAI `/v1` 兼容配置，一键切换服务商、支持 `/models` 自动拉取模型列表、自定义 Temperature / Max Tokens / `response_format` 开关 / 自定义 HTTP 请求头，API Key 安全存储在 iOS 钥匙串（Keychain）。
- **扩展能力**：
  - **AI 提问（全局 / 问本群）**：基于本地缓存聊天记录、历史总结与灵感卡片检索回答，并可一键存为灵感卡片
  - **转账与红包账单**：从聊天记录自动扫描核对转账、红包与微信支付记录

---

## 一、直接下载 IPA 安装（无需编译）

1. 前往本仓库右侧 [**Releases**](../../releases/latest) 页面，下载最新的 **`WQSummary-unsigned.ipa`**。
2. 使用 **保留 App Group 权限的签名工具** 安装到 iPhone：
   - **AltStore / SideStore / Sideloadly（付费账号）/ Impactor**
   - ⚠️ 请确保签名工具**保留** `com.apple.security.application-groups`（App Group）权限，否则无法直接访问微信容器（仍可使用手动导入数据库模式）。
3. 打开 App →「设置」→「AI 模型配置」填入任意兼容 API Key（如 DeepSeek / OpenAI / OpenRouter 等）→ 回到「会话」页点右上角同步即可使用。

---

## 二、交给 AI / 本地一键克隆并编译 IPA

把本仓库地址直接发给任意编程 AI（如 Claude Code / Cursor / Antigravity / Codex），只需运行以下命令即可一键构建未签名 IPA：

```bash
git clone https://github.com/jinquanlun/WQSummary.git
cd WQSummary
./scripts/build_ipa.sh
```

> 环境要求：macOS + Xcode（iOS 17+ SDK），可选 `brew install xcodegen`（仓库已提交 `WQSummary.xcodeproj`，未安装 XcodeGen 也可直接构建）。
>
> 构建产物默认输出至：`./WQSummary-unsigned.ipa`

---

## 项目结构

```text
WQSummary/
├── project.yml                  # XcodeGen 工程配置
├── WQSummary.xcodeproj          # 已生成的 Xcode 工程
├── WQSummary.entitlements       # App Group 权限配置
├── scripts/build_ipa.sh         # 一键编译打包 IPA 脚本
└── Sources/
    ├── WQSummaryApp.swift       # App 入口与主题外观绑定
    ├── AppModel.swift           # 全局状态管理
    ├── DeepSeek.swift           # 通用 OpenAI 兼容多模型客户端与容错 JSON 解析
    ├── LocalStore.swift         # 本地 3 层 SQLite 缓存、元数据与日报结构化存储
    ├── ChatRepo.swift           # 微信联系人/群名/消息/OCR 读取与合并
    ├── WeChatParser.swift       # Protobuf 备注、群成员 XML 与消息清洗
    ├── WeChatAccess.swift       # 微信容器直读与多账号发现
    ├── Snapshot.swift           # 临时快照与手动导入管理
    ├── Pipelines.swift          # 群聊日报提示词、本地精确统计与联合提取流水线
    ├── QAEngine.swift           # 本地缓存检索与 AI 问答引擎
    ├── Billing.swift            # 转账 / 红包 / 微信支付记录扫描引擎
    ├── ImageOCR.swift           # Apple Vision 本地离线图片文字识别
    ├── Views/                   # SwiftUI 界面（Theme / Chats / Todos / Inspirations / Summaries / QA / Billing / Settings）
    └── Vendor/
        ├── WCLab/               # 上游 WCLab 沙盒容器访问代码 (GPL-3.0-only)
        └── zstd/                # 单文件 Zstandard 解压库 (BSD/GPLv2)
```

---

## 隐私与安全

- 所有微信聊天数据库与本地缓存**仅保存在你的 iPhone 本地**。
- 只有当你主动点击「分析」或「AI 提问」时，对应时间窗内清洗后的文本才会发送给你自己配置的模型接口。
- 聊天图片 OCR 完全通过 iPhone 本地 Apple Vision 离线完成，**不上传原图**。
- API Key 仅保存在系统 **Keychain** 中，不会明文落盘。

---

## 致谢与开源协议

- `Sources/Vendor/WCLab/` 源自 [WCLab](Sources/Vendor/WCLab/README.md)（`worse_query` 机制原作者 forcequit / Taj C），遵循 **GPL-3.0-only** 协议。
- `Sources/Vendor/zstd/` 源自 [Facebook Zstandard](Sources/Vendor/zstd/LICENSE)（BSD-3-Clause / GPLv2）。
- 本项目整体基于 **GNU General Public License v3.0** 开源，详见 [LICENSE](LICENSE)。
