> **气死我了，安卓前台也杀进程，烂尾了，我不干了。** —— 2026-12-03，真机验收现场

# Agy-Go v1.1.0

面向 Google Antigravity 官方 `agy` CLI 的 Android 本机客户端。原生聊天不再返回固定文案，而是把指令发送到手机 PRoot 沙箱中的官方 `agy`，通过官方 stream-json 协议接收流式回复和工具事件。官方 WebView 页保留。

工业黄 `#FFE600` 是本项目施工单指定的信号色，不声称它是《明日方舟：终末地》的唯一官方色值。UI 的具体借鉴与落点见 [UI-NOTES.md](UI-NOTES.md)。

## 已实现的主线

- **常驻运行时**：进程级唯一 `AgyRuntimeController` 统一管理安装、启动、停止、重启与有限退避恢复；Flutter 页面和前台 Service 共用同一所有者。
- **真实 ARM64 rootfs**：Ubuntu Base 24.04.5 + 官方 Node.js 24.22.1 + 本地 bridge + supervisor + 官方 agy 安装钩子。构建时校验输入哈希，安装时再次校验资产 SHA-256，经 staging 解包后原子发布版本标记。
- **PRoot 随包**：`libproot.so`、loader、`libtalloc.so`、`libandroid-shmem.so` 位于 `arm64-v8a` jniLibs；原生库和许可证清单都随工程交付。
- **真实会话协议**：官方 `agy --input-format stream-json --output-format stream-json`；bridge 转发 `init`、`step_update`、`result`，不伪造模型回答。
- **恢复能力**：会话索引、官方 `conversationId` 和显示事件写入沙箱 `/root/.agy-go`；bridge 重启后按官方 conversation ID 续接。SSE 先恢复快照，再按序号接收新事件。
- **官方登录**：App 内 xterm 通过系统 `script` 分配伪终端，只启动固定命令 `agy`，不接受任意 shell 命令，不把终端内容写入 Agy-Go 日志。
- **可复现构建**：一个脚本同步 MainActivity、RuntimePlugin、Manifest、Kotlin、jniLibs、网络配置和 rootfs，执行哈希校验、测试、analyze 和 ARM64 APK 构建。

协议依据：[Antigravity CLI Headless Mode](https://antigravity.google/docs/cli/headless.md)。agy 本体只从 [官方安装脚本](https://antigravity.google/cli/install.sh) 安装；没有第三方反代、认证绕过或补丁版 agy。

## 构建

CI 标准环境：Java 21、Flutter **3.50.1 stable**、Android SDK 36、Node.js 22。本机构建脚本接受 Java 17–25；本次云主机使用 JDK 25 做补充编译验证。目标设备为 **ARM64 / Android 8.0（API 26）及以上**。

```bash
export JAVA_HOME=/path/to/jdk-21
export ANDROID_HOME=/path/to/android-sdk
export PATH="$JAVA_HOME/bin:$PATH"
bash tooling/build-apk.sh
```

输出：

```text
dist/Agy-Go-v1.1.0-arm64-release.apk
dist/Agy-Go-v1.1.0-arm64-release.apk.sha256
```

脚本要求 `app/assets/runtime/` 和 `app/android-native/jniLibs/` 已存在。本工程已包含构建好的运行时资产。需要重新生成时：

```bash
# 需要 patchelf、binutils、curl；从 Termux 官方软件源提取并校验 ARM64 包
bash runtime/build-native.sh

# 从 Ubuntu 与 Node.js 官方来源重建 rootfs，并复制进 Flutter assets
bash runtime/build-runtime.sh
```

CI 使用 Java 21 和 Flutter 3.50.1，见 `.github/workflows/build.yml`。当前本地 APK 使用 debug key 签名，适合侧载验收，**不是正式发布签名**。

## 使用顺序

1. 打开「本机运行时」，执行「部署运行时」。界面显示的是实际校验/解包进度，不是定时动画。
2. 启动引擎。`RUNNING / READY` 表示 PRoot 进程和官方 agy 可执行文件健康检查同时通过；它不代表 Google OAuth 已完成。
3. 打开「官方 CLI 登录」，按官方 agy 终端提示完成 OAuth。请只使用你指定的日本 Starter Quota 账号。
4. 返回原生聊天，新建或恢复任务并发送指令。回复、工具状态、错误和中断状态都来自真实 bridge 事件。
5. 停止引擎会正常关闭 agy 子进程；仅划掉 Activity 不会主动停止前台运行时。

## 数据与边界

- 工作区：沙箱 `/root/workspace`
- Agy-Go 会话数据：沙箱 `/root/.agy-go`
- 官方 agy 凭据：由官方 CLI 管理，预期位于沙箱 `~/.gemini/antigravity-cli/`
- bridge 默认仅监听 `127.0.0.1:4080`
- rootfs 升级保留 `/root`，从而保留官方登录态、会话和工作区
- 通知、原生运行日志和 Agy-Go 会话索引不主动收集 Google 密码或 OAuth token
- 工具事件可能展示用户任务本身涉及的文件内容；不要要求 agent 读取或打印凭据文件

## 测试

```bash
node --test runtime/bridge/agy-go-bridge/server.test.mjs
cd app
flutter analyze
flutter test
```

bridge 测试覆盖 MCP 路径逃逸、真实 NDJSON 协议夹具、流式增量、工具事件、请求去重、忙碌拒绝、SSE 序号恢复和 bridge 重启后的 conversation 续接。协议夹具不消耗任何 Google 账号额度，也不等于真实 agy 真机验收。

**vivo X200s、真实 Google OAuth、官方 agy ARM64 实际执行、前后台存活与冷启动恢复尚未在本构建环境内验证。** 逐项状态见 [VALIDATION.md](VALIDATION.md)。

## 参考关系

DSH-Go 仅作为架构与功能形态参考：唯一运行时所有者、Service/Flutter 共用状态、串行操作、可恢复安装、会话快照与实时事件。本工程没有整文件复制其实现；DSH-Go 上游许可证为 AGPL-3.0，参考仓库为 <https://github.com/ccch1mneyyy/dsh-Go>。
