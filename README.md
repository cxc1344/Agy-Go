# Agy-Go // Endfield Neo-Industrial Mobile Client for Google Antigravity

参考 [ccch1mneyyy/dsh-Go](https://github.com/ccch1mneyyy/dsh-go) 的分层架构，面向 [Google Antigravity](https://antigravity.google/blog/remote-control-for-antigravity/) 构建的终末地工业风（黑/白/灰/高饱和工业黄 `#FFE600` + 45° 切角）移动端客户端工程。

## 能否直接构建？

- **Flutter Android APK**：本工程包含完整的 `app/lib/main.dart`、Endfield 工业风主题、Riverpod 状态管理、三栏自适应主壳与纯 Dart 客户端包。在任意已安装 **Flutter SDK (≥ 3.27)** 与 **Android SDK** 的机器上执行：
  ```bash
  bash tooling/build-apk.sh
  ```
  脚本会自动执行 `flutter create --platforms=android .` 补齐原生 Gradle 壳、拉取依赖、跑静态分析并编译 `app-release.apk`。
- **本地桥接层 (`agy-go-bridge`)**：零第三方依赖的 Node.js (≥ 20) 服务，可直接运行并通过内置单元测试：
  ```bash
  node --test runtime/bridge/agy-go-bridge/server.test.mjs
  node runtime/bridge/agy-go-bridge/server.mjs
  ```
- **仍需真机集成的部分**：手机本机免 Root 运行 Ubuntu 24.04 + `agy` CLI 所需的 PRoot rootfs 打包流程，以及 Android 无障碍/Shizuku 手机操控原生插件（参考 DSH-Go `runtime/build-runtime.sh` 与 `app/android/.../phone/`）。
