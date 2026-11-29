# Agy-Go v1.1 验证记录

验证日期：2026-11-29。此文件区分本机构建验证、协议夹具验证和 Android 真机验收，不能把前两者当成后者。

## 本机已执行

| 项目 | 结果 | 依据 |
|---|---|---|
| Node bridge 自动化测试 | 通过：3 项，0 失败 | `node --test runtime/bridge/agy-go-bridge/server.test.mjs` |
| Flutter 静态分析 | 通过：0 问题 | Flutter 3.50.1，`cd app && flutter analyze` |
| Flutter 组件测试 | 通过 | `cd app && flutter test` |
| ARM64 rootfs 构建 | 通过 | `bash runtime/build-runtime.sh`；SHA-256 见 `app/assets/runtime/rootfs.sha256` |
| PRoot ARM64 原生包构建 | 通过 | `bash runtime/build-native.sh`；逐库哈希见 `native-manifest.json` |
| 官方协议字段复核 | 通过 | 官方文档：<https://antigravity.google/docs/cli/headless.md> |
| 官方 x86_64 CLI 隔离启动 | 通过；未登录任何账号 | 官方安装器安装 agy 1.5.20；未认证 stream-json 返回 `ERROR`，stderr 含 authentication required |
| Android/Kotlin/APK 编译 | 本地未完成，按用户要求交给 GitHub Actions | Workflow 固定 Java 21 + Flutter 3.50.1，构建脚本先跑全部测试再编 APK |

协议夹具覆盖流式增量、工具事件、请求去重、单会话忙碌拒绝、SSE 序号恢复、bridge 重启后的 conversation 续接、MCP 工具与路径逃逸防护。测试使用本地假 agy 进程，不消耗用户额度，不证明真实官方 agy 已在 ARM64 手机上运行。

## 真机验收逐条对照

目标设备：vivo X200s。当前构建环境没有连接该设备，也没有 adb 或用户 Google 账号，因此下列真机项目不得默认视为通过。

1. **安装 APK、首次部署 rootfs、状态显示已安装：未测。**

   已实现资产 SHA-256 校验、staging 解包、完整载荷检查与版本提交；真实 Android 文件系统上的解包尚未执行。

2. **前台服务通知、切后台和杀界面后引擎仍活：未测。**

   已实现 `specialUse` 前台服务、PARTIAL_WAKE_LOCK、唯一运行时所有者、划掉 Activity 不主动停止、异常退出有限退避恢复；厂商系统上的实际保活策略尚未验证。

3. **日本 Google 号 OAuth、凭据仅落沙箱：未测。**

   未登录任何账号，也未接触申诉中的 Pro 号。已实现固定官方 `agy` 交互终端，终端内容不写 Agy-Go 日志；真实浏览器跳转和凭据路径需要用户在自己的设备与账号上核验。

4. **原生聊天由 agy 真执行并流式返回：协议夹具通过，真实 agy 真机未测。**

   Dart 客户端、SSE、会话状态与 UI 已接通，旧固定回声已移除；官方 ARM64 agy 的真实回复和工具调用仍需真机验收。

5. **关闭并重开 App 后会话与登录态仍在：bridge 恢复测试通过，App 冷启动真机未测。**

   bridge 已验证重启后按官方 conversation ID 续接；rootfs 升级保留 `/root`。Android Activity/Service 冷启动、官方凭据持久性和 Flutter 会话页恢复尚未联合验收。

6. **工业黄与终末地设计语言：代码和组件测试通过，真机视觉未测。**

   五条规则的实现位置见 [UI-NOTES.md](UI-NOTES.md)。尚未在 vivo X200s 的屏幕尺寸、字体缩放和深色模式下做视觉对照。

## 已知限制

- 当前 release APK 采用 debug key 签名，仅用于侧载验收。
- 只交付 ARM64 包，不提供 x86 或 32 位 ARM 运行时。
- 首次启动官方 agy 前需要在 guest 内联网安装少量 Ubuntu 工具，并执行官方安装脚本；耗时取决于设备和网络。
- headless 模式不能交互批准工具。实现没有启用 `--dangerously-skip-permissions`；需要审批的操作会按官方 CLI 策略处理，可能在结果或诊断中显示为未获批准。
- 真机验收完成前，本工程不应被描述为“已在 vivo X200s 全链路通过”。
