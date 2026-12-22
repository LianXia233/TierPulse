# TierPulse 架构说明

## 1. 分层

| 层 | 位置 | 职责 |
| --- | --- | --- |
| UI 层 | `app/lib/main.dart`、`pages/`、`theme.dart`、`widgets.dart`、`page_kit.dart`、`form_kit.dart`、`gen_kit.dart`、`floating_nav.dart` | 5 个 Tab（仪表盘 / 网络配置 / 节点 / 工具 / 设置）+ 工具详情页；NetPulse 风格的配色、圆角、弹簧按压、圆弧仪表、渐变卡片与展开动画 |
| 状态层 | `app/lib/core/store.dart`（`TpStore`） | 配置列表持久化（`filesDir/tierpulse_state.json`，250ms 防抖 + 临时文件 rename）、主题、连接/断开编排、1 秒轮询 `vpnStatus → collectInfos → Rust status/summarize`、日志、内核检查/安装/回退/重启、导入导出/重置 |
| FFI 桥 | `app/lib/core/ffi_core.dart` | `DynamicLibrary.open('libtierpulse_core.so')`，用 libc `malloc/free` 传递 UTF-8 JSON；`FfiCore.call(method, params)` 返回 `data`，失败抛 `CoreException` |
| 原生桥 | `app/lib/core/native.dart` | `NativeBridge` 封装 MethodChannel `tierpulse/native`；`KernelUpdateService` 下载清单/内核并调用 Rust 校验后交给 Kotlin 安装 |
| Rust 核心 | `core/src/*.rs` | 不链接 EasyTier；提供配置、TOML、遥测、诊断、内核校验、日志六类能力（Tokio 多线程运行时） |
| Android 原生 | `app/android/app/src/main/kotlin/` | `MainActivity`（MethodChannel + VPN 授权）、`TierpulseVpnService`（TUN/路由/DNS/通知）、`KernelLoader`（内核选择与动态加载；memfd 兜底通过 Rust 核心的 JNI 函数 `nativeMemfdFromFile` 实现）、`VpnRuntime`（运行态快照）、`com.easytier.jni.EasyTierJNI`（与上游签名一致的 JNI 包装，去掉了 `System.loadLibrary` 初始化块） |
| 内核 | `libeasytier_android_jni.so` | EasyTier 官方 `easytier-android-jni` crate（v2.7.1），由 `tools/build-kernel.sh` 编译 |

## 2. Rust JSON FFI

导出符号：

- `tp_abi_version() -> i32`：当前为 1
- `tp_call(req_ptr, req_len) -> *mut c_char`：请求 `{"method": "...", "params": {...}}`，返回 `{"ok": true, "data": ...}` 或 `{"ok": false, "error": {"code": "...", "message": "..."}}`
- `tp_free(ptr)`：释放返回的 C 字符串

方法列表：

| 方法 | 说明 |
| --- | --- |
| `app/ping` | 健康检查（返回 ABI、版本、Tokio 运行时信息） |
| `config/default` | 生成默认 Profile（随机 UUID、默认主机名/实例名；**网络名称与网络密钥留空，必须由用户手动填写**） |
| `config/normalize` | 把任意 JSON 归一化为完整 Profile（补齐新字段、推导 `acceptDns`、处理 `enableMagicDns` 等） |
| `config/validate` | 返回 `{errors:[], warnings:[]}` |
| `config/build_toml` | 归一化 + 校验 + 生成 EasyTier TOML 与脱敏 TOML；返回 `{ok, errors, warnings, toml, redactedToml, instanceName, profile, kernelAbi}` |
| `config/presets` / `config/apply_preset` | 预设列表 / 应用预设（只修改相关字段） |
| `config/random` | 随机 `secret`（用于凭证密钥）/ `hostname` / `ipv4` / `port` / `keypair`；界面不再为网络名称与网络密钥提供随机按钮 |
| `config/rotate_keys` | 生成新的 X25519 密钥对并开启安全模式 |
| `status/summarize` | 输入 `{raw: collectNetworkInfos 返回的字符串, instanceName}`；输出节点、路由、流量、历史曲线、事件、预警、日志 |
| `status/reset` / `log/append` / `log/list` / `log/clear` | 遥测与日志状态 |
| `kernel/validate_artifact` | 校验内核 `.so`：SHA-256、大小范围、ELF 头（64 位、小端、aarch64/PIE）、必需 JNI 符号字符串 |
| `kernel/parse_manifest` | 解析更新清单并判断 ABI、最低 App 版本、版本号新旧 |

更新源逻辑（`app/lib/core/kernel_source.dart`）：默认清单地址为 GitHub Releases 最新版本的 `kernel-manifest.json`（构建期可用 `TIERPULSE_GITHUB_REPO` 覆盖）；加速源把 GitHub 地址改写为 `前缀 + 原地址`，按候选顺序尝试并在失败时回退直连。`TpStore` 在启动后约 1.6 秒静默检查一次、之后每 6 小时复查，只做检测与提示，不自动下载安装。
| `kernel/abi` | 返回内核 ABI 字符串与 FFI 版本 |

遥测聚合（`telemetry.rs`）把内核 `collectNetworkInfos()` 返回的 protobuf-JSON 结构做兼容解析（字段名同时兼容 snake_case / camelCase），计算实时速率（1 秒差分）、维护 60 点历史曲线，并把内核事件并入日志环。

## 3. 连接时序

1. 用户点击仪表盘仪表按钮 → `TpStore.connect()`
2. `FfiCore.call('config/build_toml', {profile})` → 校验 + 生成 TOML 与 `instanceName`
3. `NativeBridge.ensureVpnPermission()` → 若未授权则 `VpnService.prepare` 并等待 `onActivityResult`
4. `FfiCore.call('status/reset')` 清空遥测状态
5. `NativeBridge.startVpn(toml, instanceName, specJson)`：
   - `spec` 由 Dart `buildVpnSpec(profile)` 生成并附加 `disallowed: [packageName]`，包含 `routes`（来自 `exitNodes`/`proxyNetworks` 等推导的静态路由）、`exitNode`、`magicDns`、`mtu`
   - Kotlin 侧切到单线程执行器：`KernelLoader.ensureLoaded()` → `EasyTierJNI.parseConfig(toml)` → `runNetworkInstance(toml)` → 每 500ms 轮询 `collectNetworkInfos`，最多 15 秒等待虚拟 IPv4 出现
   - 使用 `VpnService.Builder` 创建 TUN：`setSession`、`setMtu`、`addAddress(IPv4/32, IPv6/128)`、`allowFamily(AF_INET6)`、Magic DNS 时 `addDnsServer("100.100.100.101")` + 路由 `100.100.100.101/32`、`addDisallowedApplication(packageName)`、`addRoute` 本机虚拟网段 / peer `proxy_cidrs` / 静态路由 / 出口模式 `0.0.0.0/0`（与 `::/0`）
   - `establish()` → `setTunFd(instanceName, fd)` → 状态置为 `running`，启动前台通知
6. Dart 侧开始 1 秒轮询：`vpnStatus()` + `collectInfos()` → `FfiCore.call('status/summarize', {raw, instanceName})` 更新仪表盘、节点页与告警
7. 运行中每 2.5 秒采集一次节点信息；若路由或虚拟地址变化，先用新 fd `setTunFd` 成功后再关闭旧 TUN
8. 断开 / 撤销 VPN 权限 / 服务销毁：停止轮询、`deleteNetworkInstance(instanceName)`、关闭 TUN、移除通知

## 4. 配置模型（Profile）

`core/src/model.rs` 的 `Profile` 使用 camelCase JSON，完整覆盖 EasyTier 配置（对应用户可编辑项见 README 功能总览）：

- 身份：`id, name, networkName, networkSecret, authMode, networkingMethod, publicServerUrls[], peers[], hostname, instanceName, autoConnect`
- 地址：`dhcp, dhcpCidr, dhcpv6, dhcpv6Cidr, ipv4, prefixLen, ipv6Cidr`
- 网络：`listeners[], mappedListeners[], exitNodes[], proxyNetworks[], manualRoutes[], enableManualRoutes, stunServers[], tcpStunServers[], stunServersV6[]`
- 代理：`socks5Enabled, socks5Port, portForwards[], vpnPortalEnabled, vpnPortalListen, vpnPortalPrivateKey, vpnPortalClients[]`
- 安全：`secureMode, securePrivateKey, securePublicKey, tcpWhitelist[], udpWhitelist[], managedCredentials[]`
- DNS：`enableMagicDns, dnsDomain, dnsZones[{origin,ttl,records[{name,type,value,ttl}]}]`
- ACL：`aclEnabled, aclChains[], aclGroupDeclares[], aclGroupMembers[]`
- 内核 flags：`flags{...44 项...}`

修改流程：UI 调 `TpStore.updateActiveProfile((p) { ... })` 直接就地修改 Profile Map → 防抖保存 JSON → 下次生成 TOML 时由 Rust 归一化与校验。

## 5. UI 与 NetPulse 的对应

- `theme.dart`、`widgets.dart`、`page_kit.dart`、`floating_nav.dart` 沿用 NetPulse 的设计 token 与动画（`PmColors`、圆角、Superellipse 边框、弹簧 `PmPressable`、`PmChart` 曲线、`PmCard`、`PmStat`、`PmPill`、`PmSegmented`、`showPmSheet`、`pmToast` 等），但**不包含 NetPulse 的功能**（无测速、下载器、网页嗅探、局域网透视、IP 归属地、iperf3、TCP/DNS 探测等），所有工具均为 EasyTier 组网相关
- 仪表盘的结构与动画对应 NetPulse Dashboard：30px 大标题 `PmPageHeader`、渐变 Hero 卡、268px 仪表、双线流量图、三列快捷工具网格
- 自建的 `form_kit.dart` / `gen_kit.dart` 使用同一套视觉语言，提供开关、选项芯片、滑块、展开卡片、字符串列表编辑器与条目嵌套卡片

## 6. 安全注意事项

- 导出的 JSON、完整 TOML、私钥、凭证密钥均为敏感数据；界面默认脱敏展示，复制前有提示
- 独立内核下载只接受 `http(s)` 地址且强制 SHA-256 校验（清单缺 sha256 直接拒绝安装），并校验 ELF 架构与必需 JNI 符号
- VPN 服务把自身包名加入 `disallowedApplications`，防止 App 自身流量回环进入隧道
- 远程 RPC 调试仅调用本机已加载内核，不开放网络监听端口