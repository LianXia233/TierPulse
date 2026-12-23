# TierPulse

基于 **EasyTier** 的 Android 点对点组网客户端。界面与动画参考 **NetPulse**，技术栈为 **Flutter + Rust/Tokio + Kotlin(VpnService)**，支持 EasyTier 的全部配置能力与高级参数，并允许 **EasyTier 内核脱离 APK 独立更新**。

- 包名：`com.tierpulse.tierpulse`
- 最低系统：Android 7.0（API 24），当前构建目标 ABI：`arm64-v8a`
- 界面语言：简体中文
- 应用图标：由 `tools/gen_icons.py` 用 Pillow 程序化自绘（深蓝渐变底 + 青蓝紫粉 270° 脉冲仪表弧 + 三节点组网 + 白色心电脉冲），同时生成自适应图标、圆形图标与通知栏单色矢量图标

---

## 功能总览

### 1. 组网与连接（EasyTier 全量能力）

- 组网方式：公共节点（**不预设任何官方/第三方公共服务器**，公共服务器地址由用户自行填写，支持添加任意多个、不限条数，全部转成 `[[peer]]`，支持 TCP / UDP / WebSocket / WSS（可带 `/ws` 路径）/ QUIC / WireGuard / FakeTCP / DERP）、手动节点（多节点、多传输协议、可选固定对端公钥）、独立模式
- 认证：预共享密钥（PSK）与凭证认证（`managed_credentials`，按凭证控制分组、是否允许中继、允许代理的 CIDR、有效期、是否可重复使用）
- 地址：DHCP IPv4 / 指定 DHCP 网段、静态 IPv4 + 前缀滑块、DHCPv6 / 指定网段、静态 IPv6 CIDR
- 监听：`listeners`、`mapped_listeners`、`stun_servers`、`tcp_stun_servers`、`stun_servers_v6`（推荐项 + 少量必要自定义输入）
- 路由：`exit_nodes`、`proxy_network`（CIDR / 映射网段 / 允许节点）、`manual_routes`、动态外部网络与本机广播路由展示
- 代理与转发：SOCKS5（端口选项）、`port_forward`（TCP / UDP）、VPN Portal（WireGuard 监听端口、私钥生成、客户端虚拟 IP 与分组）
- 安全：安全模式（X25519 密钥对自动生成 / 重新生成 / 复制公钥）、TCP & UDP 白名单
- Magic DNS：总开关、默认域名、自定义区域（origin / TTL）与解析记录（A / AAAA / CNAME / TXT / MX / SRV / HTTPS，TTL 选项）
- ACL：分组声明（组名 + 密钥）、成员列表、规则链（入站 / 出站 / 转发、默认动作）与规则（优先级、协议、端口 / 源端口、源 / 目的 IP、源 / 目的分组、动作、状态跟踪、速率限制）
- 内核高级参数（44 个 `flags` 全部提供开关 / 选项 / 滑块）：默认协议、虚拟网卡名、加密开关与算法、压缩算法、MTU、延迟优先、IPv6、多线程与线程数、P2P 相关（禁用 P2P、仅 P2P、need_p2p、lazy_p2p、禁用 UDP/TCP/对称 NAT 打洞、禁用 UPnP、UDP 广播中继、优先节点中继）、中继与出口（作为出口节点、转发开关、中继白名单、全部 RPC 中继）、KCP / QUIC 代理与入站 / 中继开关、跨外网中继 KCP/QUIC、NO_TUN、smoltcp、绑定网卡、私有模式、`accept_dns`、UDP FEC（总开关、KCP、QUIC）、外部网络中继限速、实例接收限速、`SO_MARK`
- 启动即连：`autoConnect` 开关
- 多配置管理：任意数量配置，支持切换、新建、复制、删除、导入、导出（JSON），全部修改自动保存
- 场景预设：家庭 / 办公 / 游戏 / 出口节点 / 纯局域网 / 共享节点，一键套用相关字段且不删除已填名称密钥
- 连接生命周期：Kotlin `VpnService` 前台服务建立 TUN、配置虚拟地址 / 路由 / Magic DNS，并在地址或路由变化时平滑重建 TUN；断线、撤销权限、退出时完整清理

### 2. 仪表盘（NetPulse 风格视觉与动画）

- 渐变 Hero 概览卡：组网状态、网络名称（未填写时提示并可一键跳转填写）/ 连接后的虚拟 IPv4、在线节点、在线时长、内核版本、错误提示
- 组网连接卡片：实时下载 / 上传速率与 Mbps 小标、醒目的连接 / 断开主按钮与状态说明（不再使用类似测速表的圆形仪表）
- 实时流量曲线（过去一分钟 Mbps 双线图）、累计流量统计
- 预警条（来自 Rust 遥测聚合：实例未运行、尚未发现节点、重复虚拟 IP、高丢包、内核版本不一致等）
- 在线节点预览、六宫格快捷工具、最近事件
- 下拉刷新、告警一键跳转「配置体检」错误面板

### 3. 节点与路由

- 本机节点卡：主机名、虚拟 IPv4 / IPv6、实例名、内核版本、NAT 类型、公网 IPv4 / IPv6、STUN 探测地址、监听地址、广播路由、Peer ID（可复制）
- 在线节点：直连优先排序，展示关系（直连 / 中继）、虚拟地址、版本、隧道类型、延迟（带颜色分级）、丢包、收发字节、跳数、下一跳、代理子网；可展开查看每条连接（本端 / 对端 / 解析地址、收发包与字节、延迟、丢包、features、是否主动发起、是否关闭）
- 路由表、节点代理子网、本机广播路由
- 事件日志（按等级着色、可选文字复制）

### 4. 工具箱（真实执行，不是占位）

| 工具 | 实现 |
| --- | --- |
| TOML 预览 | 调用 Rust `config/build_toml`，脱敏 / 完整切换、错误与提醒提示、复制 |
| 运行日志 | Rust 日志环（内核事件 + App 事件），等级筛选（全部 / 信息 / 警告 / 错误 / 调试）、刷新、清空 |
| RPC 调试 | 经 JNI 调用 EasyTier `callJsonRpc`（服务选项、推荐方法、domainName、JSON payload），响应自动格式化 |
| 配置体检 | Rust `config/validate` 列出全部错误与提醒，支持重新体检、跳转编辑 |
| 内核自检 | 调用 `EasyTierJNI.parseConfig` 解析最小 TOML，并展示内核来源、版本、路径、ABI、加载错误 |
| 场景预设 | 卡片式套用与说明 |

### 5. 设置

- 外观：主题模式（跟随系统 / 浅色 / 深色）、8 种强调色、纯黑 OLED 背景、界面动画开关
- 内核管理：当前内核与来源（内置 / 独立更新）、加载路径与错误、待重启提示、**预设 GitHub Releases 更新源**（可更换仓库或切自定义地址）、**启动时自动检测更新**（每 6 小时复查，发现新版本在仪表盘与设置页提示，不自动安装）、**可选 GitHub 加速源**（自动 / 直连 / gh-proxy.com / gh-proxy.org / gh-proxy 香港 / ghfast.top / 自定义前缀，失败自动回退直连）、下载进度、SHA-256/ELF/符号校验后安装、重启生效、回退内置内核、更新清单模板生成
- 数据：导出并复制 JSON、粘贴 JSON 导入、重置全部数据
- 关于：版本、包名、ABI、SDK、内核版本、Rust 核心 ABI、架构说明

---

## 架构

```
┌──────────────────────────── Flutter UI (Dart) ────────────────────────────┐
│  main.dart / HomeShell(5 Tab)   pages/{dashboard,networks,nodes,tools,    │
│  settings}    theme / widgets / page_kit / form_kit / gen_kit              │
│  core/store.dart (TpStore: 配置、主题、连接编排、日志、内核更新、1s 轮询)     │
│  core/ffi_core.dart (JSON FFI)        core/native.dart (MethodChannel)      │
└───────────────┬───────────────────────────────────────┬───────────────────┘
                │ DynamicLibrary.open                   │ tierpulse/native
                ▼                                       ▼
┌──── libtierpulse_core.so (Rust + Tokio) ────┐  ┌──── MainActivity / VpnService (Kotlin) ────┐
│ lib.rs      JSON 分发 tp_call/tp_free/...   │  │ MethodChannel 方法：appInfo/appPaths/      │
│ model.rs    Profile/Flags/预设/随机/归一化    │  │ kernelInfo/stageKernel/clearKernelUpdate/  │
│ toml_build.rs 校验 + 生成 EasyTier TOML      │  │ startVpn/stopVpn/vpnStatus/collectInfos/   │
│ telemetry.rs  实例信息 → 节点/路由/流量/预警  │  │ callKernelRpc/kernelTest/restartApp...     │
│ android_bridge.rs  为 Kotlin 提供 memfd 桥接 │  │ KernelLoader: filesDir 优先 → memfd → 内置  │
│ kernel.rs   清单解析/兼容性/产物 SHA-256/ELF  │  │ TierpulseVpnService: TUN/路由/DNS/通知      │
└─────────────────────────────────────────────┘  └───────────────┬────────────────────────────┘
                                                                   │ JNI (com.easytier.jni.EasyTierJNI)
                                                                   ▼
                                           libeasytier_android_jni.so（EasyTier 官方 easytier-android-jni，未改动 JNI ABI）
```

详见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) 与 [`docs/KERNEL_UPDATE.md`](docs/KERNEL_UPDATE.md)。

### 目录结构

```
app/                      Flutter 应用（lib/、android/、test/、assets/）
core/                     Rust 核心 tierpulse_core（cdylib + rlib，含 17 个单元测试）
tools/build-kernel.sh     独立构建 EasyTier Android 内核（easytier-android-jni）
tools/gen_icons.py        程序化生成全部应用图标与通知图标
third_party/EasyTier/     EasyTier 官方源码（v2.7.1，仅在构建内核时使用）
kernel-manifest.example.json   独立内核更新清单模板
docs/                     架构与内核更新文档
.github/workflows/        CI：构建内核 / 构建 APK（仅使用 Node24 版 actions）
dist/                     构建产物输出目录
```

### 关键设计：内核与业务核心解耦

- **EasyTier 内核**：直接使用官方 `easytier-android-jni` crate 编译出的 `libeasytier_android_jni.so`，不修改其 JNI ABI。升级内核只需替换该 `.so`，无需改动 Rust 核心或 Dart 代码。
- **Rust 核心** `tierpulse_core` **不链接 EasyTier**，只做配置建模、TOML 生成/校验、遥测聚合、诊断、内核产物校验；通过 JSON FFI（`tp_call` / `tp_free` / `tp_abi_version`）供 Dart 调用。这样内核更新不会引起 Rust 核心 ABI 冲突。
- **TUN 与路由** 由 Kotlin `VpnService` 处理：启动实例 → 轮询 `collectNetworkInfos` 等待虚拟地址 → `VpnService.Builder` 建立 TUN（含 peer 代理子网、静态路由、出口路由、Magic DNS `100.100.100.101`，并把自己加入 `addDisallowedApplication` 防止回环）→ `setTunFd`。路由或地址变化时先切到新 TUN 再关闭旧 TUN。

### 「能不手输就不手输」

- 枚举项全部为选项芯片 / 选择器：协议、认证方式、压缩、加密算法、默认协议、SOCKS/Portal 端口、带宽限制、DNS 记录类型、ACL 协议/动作/链类型、错误等级筛选等；添加节点 / 公共服务器时先选协议，地址框同时支持 `host:port` 简写和完整 URI（如 `wss://example.com:443/ws`）
- 数值项尽量为滑块：MTU、IPv4 前缀、线程数、ACL 优先级、TTL 等
- 列表项使用「推荐选项多选 + 自定义输入」弹层，且自动去重
- **网络名称与网络密钥（PSK）必须由用户手动填写**，默认留空且不提供随机生成按钮；未填写时配置体检与连接前校验会直接提示
- 其余可生成的辅助值仍提供随机按钮：主机名、虚拟 IPv4、X25519 密钥对、WireGuard 私钥、凭证密钥
- 只有本质上必须由用户决定的值才保留文本输入（网络名称、网络密钥、自定义地址、主机名等）
- 界面只保留 EasyTier 组网本身的功能（仪表盘、网络配置、节点/路由/事件、TOML 预览、运行日志、RPC 调试、配置体检、内核自检、场景预设、设置），不包含 NetPulse 的测速、下载、网页嗅探、局域网透视、IP 归属地、TCP/DNS 探测等工具；只沿用其视觉与动画

---

## 构建

### 环境要求

- Linux x86_64（本地验证环境：Ubuntu 22.04）
- Flutter 3.50.1（Dart 3.14）
- JDK 17、Android SDK（compileSdk 由 Flutter 决定）、Android NDK `27.3.13750724`
- Rust：构建 EasyTier 内核使用 `1.95`（仓库内有 `rust-toolchain.toml` 时以其为准），构建 `tierpulse_core` 使用 stable 即可
- `protoc`（用于 EasyTier 的 protobuf 生成）、`clang` / `libclang`、Python 3 + Pillow（重新生成图标）

### 1. 构建 EasyTier 内核

```bash
# 如 third_party/EasyTier 为空：
git clone --depth 1 --branch v2.7.1 --recurse-submodules --shallow-submodules \
  https://github.com/EasyTier/EasyTier.git third_party/EasyTier

./tools/build-kernel.sh arm64-v8a
# 产物：build-cache/kernel/arm64-v8a/libeasytier_android_jni.so
```

脚本会设置交叉编译器、`LIBCLANG_PATH`（NDK r27 的 `libclang.so` 位于 `$TOOLCHAIN/musl/lib`）、thin LTO 与静态 zstd 等参数，适合 2 核 4GB 级别的构建机。

### 2. 构建 Rust 核心

```bash
./tools/build-core.sh arm64-v8a
# 自动探测 $ANDROID_HOME/ndk 下最新 NDK，先 cargo test 再交叉编译，
# 产物复制到 app/android/app/src/main/jniLibs/arm64-v8a/libtierpulse_core.so
```

### 3. 打包 APK

```bash
mkdir -p app/android/app/src/main/jniLibs/arm64-v8a
cp build-cache/kernel/arm64-v8a/libeasytier_android_jni.so app/android/app/src/main/jniLibs/arm64-v8a/
# 再复制上面的 libtierpulse_core.so 到同一目录
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
# 产物：app/build/app/outputs/flutter-apk/app-release.apk
# 发布时复制到 dist/TierPulse-<版本>-arm64-v8a.apk 并附带 .sha256
```

> release 构建默认从环境变量 `TIERPULSE_KEYSTORE_FILE` / `TIERPULSE_KEYSTORE_PASSWORD` / `TIERPULSE_KEY_ALIAS` / `TIERPULSE_KEY_PASSWORD` 读取持久签名（CI 通过同名 Secrets 注入）；未配置时回退 debug 签名并在构建日志给出警告。可运行 `bash tools/setup-release-signing.sh` 一键生成本地密钥库并上传 4 个 GitHub Secrets（密钥库与密码不入库）。
>
> 运行 `flutter build` 需要 `JAVA_HOME` 指向 JDK 17、`ANDROID_HOME` 指向 Android SDK。若处于 TLS 拦截网络，可将系统 CA 导入信任库并通过 `GRADLE_OPTS="-Djavax.net.ssl.trustStore=..."` 传给 Gradle。

### 4. 图标

```bash
python3 tools/gen_icons.py   # 需要 Pillow
```

会生成 `app/assets/brand_logo.png`、各密度 `mipmap-*/ic_launcher*.png`、`mipmap-anydpi-v26/ic_launcher*.xml`、`drawable/ic_launcher_background.xml`、`drawable/ic_stat_tierpulse.xml`。应用内设置页的关于卡片直接使用 `brand_logo.png`。

---

## 内核独立更新

TierPulse 的内置内核版本为 EasyTier **2.7.1+tp.1**。版本号的唯一来源是 [`tools/kernel-version.txt`](tools/kernel-version.txt)：APK 构建时由 Gradle 注入 `BuildConfig.BUNDLED_KERNEL_VERSION` 与 `--dart-define=TIERPULSE_BUNDLED_KERNEL_VERSION`，独立内核 Release 也读取同一文件，因此内置内核与独立内核的版本号始终一致；版本比较先比主版本数字段，主版本相同时再比 `+tp.N` 修订号，不会因为 `+tp.1` 后缀而把相同版本误判为有更新。独立更新流程：

1. 使用 `tools/build-kernel.sh` 或 GitHub Actions `Build EasyTier Kernel` 构建新版 `libeasytier_android_jni.so`（未改动 JNI ABI）。
2. 在 GitHub 仓库创建 Release，把 `libeasytier_android_jni.so` 与 `kernel-manifest.json`（格式见 [`kernel-manifest.example.json`](kernel-manifest.example.json) 与 [`docs/KERNEL_UPDATE.md`](docs/KERNEL_UPDATE.md)）作为 Release 附件上传。
3. App 已**预设 GitHub Releases 固定标签地址**：`https://github.com/<默认仓库>/releases/download/kernel-latest/kernel-manifest.json`（默认仓库 `LianXia233/TierPulse`，可用 `--dart-define=TIERPULSE_GITHUB_REPO=owner/repo` 在构建时改掉，也可在「设置 → 内核管理 → 更换仓库」里改）。内核发布 workflow 会把清单同步到固定的 `kernel-latest` Release，发布 App `v*` Release 不会抢占或改变该地址。清单只允许 `https://` 直连拉取（不经过第三方镜像）；下载加速源仅用于二进制下载，二进制 `url` 同样仅允许 `https://` 且严格按清单 SHA-256 校验。
4. App 启动后**自动检测更新**（约 1.6 秒后静默检查，之后每 6 小时复查；失败只记入事件日志，不打扰使用）。发现兼容新版本时，仪表盘顶部显示「发现新内核 vX」提示条、设置页「内核管理」卡片徽标变为「新内核 vX」。
5. **加速源可选**：自动（gh-proxy.com → gh-proxy 香港 hk.gh-proxy.com → 直连）、GitHub 直连、gh-proxy.com、gh-proxy.org、gh-proxy 香港、ghfast.top（备选）、自定义 `https://` 前缀。更新清单只通过 HTTPS 直连拉取（不经过第三方镜像包装），加速源仅作用于内核二进制下载并在失败时自动回退直连；二进制 `url` 只允许 `https://`，文件始终按 HTTPS 直连清单中的 SHA-256 强制校验。
6. 点击「检查内核更新」/安装 → Rust 核心解析清单并判断 ABI、最低 App 版本与版本号新旧 → 下载到缓存目录 → Rust 校验 SHA-256、ELF 架构（aarch64）与必需 JNI 符号（`setTunFd`、`parseConfig`、`runNetworkInstance`、`collectNetworkInfos`、`callJsonRpc`、`getLastError` 等）→ Kotlin 安装到 `filesDir/kernel/<version>/libeasytier_android_jni.so` 并写 `active.json`。
7. 重启 App 后 `KernelLoader` 优先加载 `filesDir` 中的独立内核（先尝试 `System.load(绝对路径)`；受 Android 10+ W^X 限制时，由 Rust 核心的 `KernelLoader.nativeMemfdFromFile` 通过 `memfd_create` 生成只读匿名内存文件，再 `System.load("/proc/self/fd/<fd>")`；仍失败则 `System.loadLibrary` 回退内置库）。加载失败会自动回退内置 2.7.1+tp.1 并在「内核自检」显示 `loadError`。
8. 在「设置 → 内核管理」可一键「回退内置内核」。

CI 发布的清单示例与生成逻辑见 `.github/workflows/build-kernel.yml`。

---

## 测试与验证

- Rust 核心：`cd core && cargo test`（24 个单元测试：默认配置要求手动填写网络名称/密钥、归一化、校验、TOML 生成、遥测汇总、流量历史、清单解析、产物校验、FFI 往返、未知方法等）
- Flutter：`cd app && flutter analyze && flutter test`（标签格式化、速率换算、工具标题、GitHub Releases 预设地址规范化、加速源前缀改写、候选地址顺序、内核版本规范化与下一修订号推断等）
- 产物检查：`file` / `readelf` / `llvm-nm -D` 确认两个 `.so` 均为 `ELF 64-bit LSB shared object, ARM aarch64`，并确认导出 `Java_com_easytier_jni_EasyTierJNI_*` 与 `tp_call` / `tp_free` / `tp_abi_version`
- APK：`unzip -l` 确认 `lib/arm64-v8a/libeasytier_android_jni.so` 与 `libtierpulse_core.so` 已打包，`apksigner verify --print-certs` 校验签名证书（配置 Release Secrets 后为持久 release 证书）

## 已知限制与说明

- 当前仅内置 `arm64-v8a`（Android 7.0+ 的主流设备）；内核构建脚本与 CI 已支持 `armeabi-v7a`，如有需要可在 `app/android/app/build.gradle.kts` 的 `abiFilters` 增加并同步打包对应 `libtierpulse_core.so`。
- 应用完全本地运行，不上传任何遥测或配置；日志仅保存在应用内存环中（重启清空）。
- 独立内核更新预设指向 GitHub 仓库 `LianXia233/TierPulse` 的 Releases（可用 `--dart-define=TIERPULSE_GITHUB_REPO=owner/repo` 或设置页「更换仓库」换成你自己的仓库）；如果该仓库还没有发布带 `kernel-manifest.json` 的 Release，自动检测会在事件日志记录一次警告，不影响其他功能。加速源属于第三方代理，仅用于改善连通性，清单与内核均可在设置页切回「GitHub 直连」。
- 「自动连接」在打开 App 后触发；若系统尚未授予 VPN 权限，会弹出系统授权框。
- 界面视觉与交互参考 NetPulse（https://github.com/LianXia233/NetPulse），核心组网能力来自 EasyTier（https://github.com/EasyTier/EasyTier）；请遵循各自的开源许可使用。
