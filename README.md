<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="TunBridge Icon" />
</p>

# TunBridge

[![Release](https://img.shields.io/github/v/release/forget-password/TunBridge?display_name=tag)](https://github.com/forget-password/TunBridge/releases)

**macOS Wi-Fi Hotspot Transparent Proxy Gateway**  
macOS Wi-Fi 热点透明代理网关与网络分析工具（Flutter + Swift + Go）

> **直接下载安装包**：前往 [GitHub Releases](https://github.com/forget-password/TunBridge/releases) 下载最新 `.dmg`（macOS arm64），拖入「应用程序」即可使用。若首次打开提示未公证，执行 `xattr -cr /Applications/TunBridge.app` 后再打开。

---

## 简介 / Overview

在 macOS 上同时开启系统「互联网共享（Wi-Fi 热点）」与本机代理客户端（如 Clash Party / Clash-Neo 的 TUN 模式）时，热点客户端流量常常会被宿主机 TUN 路由劫持导致断网，或绕过代理产生 DNS / IPv6 泄漏。

**TunBridge** 通过「**零磁盘配置改动 + 内存态 PF 独立子锚点 + Go 按需唤醒引擎**」解决上述问题：
- 手机/平板/游戏机连上 Mac 热点后**无需手动配置代理**即可走 Mac 的 VPN；
- 不勾选 VPN 时，即使宿主机开着 Clash TUN，也能**自动绕过宿主机 TUN 直连物理网卡上网**；
- 关闭应用或程序意外崩溃时，自动清空内存 PF 规则、销毁专属 `utun` 并退出底层进程，**不影响宿主机任何原有网络配置**。

---

## 核心特性 / Features

- **双开关解耦控制**
  - **开关 1 · Wi-Fi 热点（普通直连）**：实时监测 `bridge100` / `ap1` / `InternetSharing`，带只读有线网卡防呆校验提醒，绝不默认修改 `com.apple.nat.plist`；宿主机开启 TUN 时自动启用纯内核 `route-to + nat` 直连跳过宿主机 VPN。
  - **开关 2 · 热点走 VPN（内存态无痕转发）**：按需唤醒 Go 引擎，创建 FD 绑定的专属 `utun` 并通过 `gVisor netstack` + `mapdns`（`198.19.0.0/16`）将热点 TCP / UDP / DNS 透明转发至本机 `127.0.0.1:mixed-port`。
- **极致低资源消耗（`launchd` Socket Activation）**
  - 首次一键安装按需授权服务（`/Library/LaunchDaemons/com.tunbridge.helper.plist`），日常启停免密；
  - 空闲态由系统 `launchd` 代管 `/var/run/tunbridge-helper.sock`，**0 进程常驻 / 0 CPU / 0 RAM**；
  - 运行态限制 `GOMEMLIMIT=16MiB`、`GOGC=50`，支持一键彻底卸载服务。
- **零磁盘改动 & 崩溃零残留**
  - 不修改 `/etc/pf.conf`、不改宿主机路由表/DNS、不改 Clash/Mihomo 配置文件；
  - 所有 PF 规则仅注入内核内存独立子锚点 `com.apple/050.tunbridge`，严格限定 `bridge100` 子网；
  - 内置 **Socket EOF 看门狗 + 全 goroutine `recover()` + 全信号清理**：无论正常退出、崩溃还是 `kill -9`，毫秒级自动清空内存子锚点并销毁专属 `utun`。
- **断线防泄漏 & IPv6 策略**
  - 本机 VPN 端口离线时自动进入防泄漏阻断锁定（热点流量不会偷偷回退物理出口），VPN 恢复后自动恢复转发；
  - 默认阻断热点公网 IPv6（`block return-icmp6` 毫秒级回退 IPv4 隧道），并可在「规则与引擎」中切换放行模式。
- **实时网络诊断分析 & 中英文切换（i18n）**
  - 保留「总览」「代理与网络」「规则与引擎」「快照与日志」4 个分析视图，每 1.5 秒实时采样接口拓扑、吞吐曲线、DHCP 租约与基线快照比对；
  - 顶部工具栏支持 **中文 / English** 一键切换并持久记忆。

---

## 架构概览 / Architecture

```text
Flutter Desktop UI (lib/)
   │  MethodChannel (只读诊断 / 偏好 / 双开关控制)
   ▼
macOS Swift Bridge (macos/Runner/)
   ├── NetworkDiagnosticsService.swift   # 只读网卡/路由/Mihomo 进程/吞吐采集
   ├── HotspotManagementService.swift    # 热点状态监测 / 方式 2 防呆提醒 / 偏好存储
   ├── SystemSnapshotManager.swift       # 网络基线快照落盘与一致性校验
   └── HelperClientService.swift         # LaunchDaemon 安装卸载 & Unix Socket 长连接
   │  Unix Domain Socket (/var/run/tunbridge-helper.sock, launchd Socket Activation)
   ▼
Go On-Demand Engine (engine/cmd/tunbridge-helper)
   ├── internal/launchd                  # launch_activate_socket 按需唤醒
   ├── internal/pf                       # 纯内存子锚点 com.apple/050.tunbridge (VPN / Direct Bypass)
   ├── internal/tunnel                   # macOS utun + gVisor netstack + SOCKS5 TCP/UDP 转发
   └── internal/dnsmap                   # Fake-IP 198.19.0.0/16 DNS 映射防泄漏
```

---

## 环境要求 / Prerequisites

- **操作系统**：macOS（Apple Silicon / Intel）
- **网络环境**：Mac 需通过**有线网卡**（如 USB-C 网卡 `en7`）连接上游互联网（macOS 不支持内置 Wi-Fi 同时联网与发射热点）
- **系统热点设置**：请在「系统设置 → 通用 → 共享 → 互联网共享」中**取消勾选「创建 NAT64 网络」**（按住 `Option` 点 `i` 可见），确保热点为标准 IPv4 NAT
- **开发环境**：Flutter `3.x`、Go `1.24+`、Xcode Command Line Tools

---

## 快速开始 / Quick Start

推荐使用项目内置的一键自动化脚本 [scripts/tunbridge.sh](scripts/tunbridge.sh)：

```bash
./scripts/tunbridge.sh dev              # 编译 Go 引擎并启动开发模式
./scripts/tunbridge.sh test             # 运行 Go (-race) + Flutter analyze + Flutter test
./scripts/tunbridge.sh install          # 构建 Release 并一键安装到 /Applications 且启动
./scripts/tunbridge.sh build v1.0.0     # 本地打包 dist/*.dmg 与 *.zip
./scripts/tunbridge.sh release v1.0.0   # 全量测试 + 推送 main + 打标签触发 GitHub Releases
```

### 手动分步命令
#### 1. 编译 Go 底层引擎
```bash
cd engine
go test -v -race ./...
CGO_ENABLED=1 go build -ldflags="-s -w" -o ../macos/Runner/Resources/tunbridge-helper ./cmd/tunbridge-helper
```

### 2. 开发模式运行
```bash
flutter pub get
flutter run -d macos
```

### 3. 运行测试与静态检查
```bash
flutter analyze
flutter test
```

### 4. 构建 Release 并安装到 `/Applications`
```bash
flutter build macos --release
rm -rf /Applications/TunBridge.app
cp -R build/macos/Build/Products/Release/TunBridge.app /Applications/
open /Applications/TunBridge.app
```

> 首次使用（或更新 Go 引擎后），在「总览」的开关 2 卡片中点击 **「安装按需授权服务」**（如已安装旧版请先点「卸载服务」再重新安装），输入一次管理员密码后即可免密启停。

---

## 目录结构 / Project Structure

```text
TunBridge/
├── engine/                 # Go 按需唤醒底层引擎 (tunbridge-helper)
│   ├── cmd/tunbridge-helper/
│   └── internal/           # launchd / pf / tunnel / dnsmap / hotspot
├── lib/                    # Flutter 桌面端代码
│   ├── l10n/               # 中英文双语词典 (app_strings.dart)
│   ├── models/             # 数据模型
│   ├── services/           # MethodChannel 客户端
│   ├── state/              # TunBridgeController 状态机
│   ├── theme/              # macOS 暗色主题
│   └── views/              # 4 个分析与控制视图
├── macos/Runner/           # Swift 原生桥接与打包资源 (Resources/tunbridge-helper)
└── test/                   # Flutter Widget 自动化测试
```

```

### 3. 运行测试与静态检查
```bash
flutter analyze
flutter test
```

### 4. 构建 Release 并安装到 `/Applications`
```bash
flutter build macos --release
rm -rf /Applications/TunBridge.app
cp -R build/macos/Build/Products/Release/TunBridge.app /Applications/
open /Applications/TunBridge.app
```

> 首次使用（或更新 Go 引擎后），在「总览」的开关 2 卡片中点击 **「安装按需授权服务」**（如已安装旧版请先点「卸载服务」再重新安装），输入一次管理员密码后即可免密启停。

---

## 目录结构 / Project Structure

```text
TunBridge/
├── engine/                 # Go 按需唤醒底层引擎 (tunbridge-helper)
│   ├── cmd/tunbridge-helper/
│   └── internal/           # launchd / pf / tunnel / dnsmap / hotspot
├── lib/                    # Flutter 桌面端代码
│   ├── l10n/               # 中英文双语词典 (app_strings.dart)
│   ├── models/             # 数据模型
│   ├── services/           # MethodChannel 客户端
│   ├── state/              # TunBridgeController 状态机
│   ├── theme/              # macOS 暗色主题
│   └── views/              # 4 个分析与控制视图
├── macos/Runner/           # Swift 原生桥接与打包资源 (Resources/tunbridge-helper)
└── test/                   # Flutter Widget 自动化测试
```