# EasyTier 内核独立更新说明

TierPulse 的 EasyTier 内核（`libeasytier_android_jni.so`）与 APK 解耦：只要新版内核保持与官方 `easytier-android-jni` 相同的 JNI 导出符号（即 `abi = "easytier-android-jni-v1"`），就可以直接在 App 内「检查更新 → 下载校验 → 安装 → 重启生效」，无需重新发布 APK。

App 已预设 GitHub Releases 固定标签更新源：`https://github.com/<owner>/<repo>/releases/download/kernel-latest/kernel-manifest.json`（默认仓库 `LianXia233/TierPulse`，构建时可用 `--dart-define=TIERPULSE_GITHUB_REPO=owner/repo` 覆盖，也可在设置页「更换仓库」修改）。`Build EasyTier Kernel` workflow 会同时发布版本化标签（`kernel-v<version>`）与固定标签（`kernel-latest`）两个 Release，因此后续发布 App `v*` Release 抢占 GitHub `latest` 也不会导致清单 404。App 启动后会自动检测（每 6 小时复查），发现新版本时在仪表盘与设置页提示。

安全约束：
- **清单只通过 HTTPS 直连拉取**，绝不经过第三方加速镜像包装（防止镜像同时篡改清单哈希与二进制）；也不支持 `http://` 或 `file://` 清单地址。
- 下载 `.so` 二进制时可选加速源：自动（gh-proxy.com → gh-proxy 香港 hk.gh-proxy.com → 直连）、GitHub 直连、gh-proxy.com、gh-proxy.org、gh-proxy 香港、ghfast.top（备选）、自定义 `https://` 前缀；任一候选失败会自动尝试下一个，最终下载的内核始终按 HTTPS 直连清单里的 SHA-256 校验。
- 清单内的二进制 `url` 只允许 `https://`（禁止明文 `http://`）。

## 1. 更新清单（kernel-manifest.json）

```json
{
  "schema": 1,
  "version": "2.7.1+tp.1",
  "abi": "easytier-android-jni-v1",
  "minAppVersion": "1.0.0",
  "notes": "更新说明（显示在设置页）",
  "assets": {
    "arm64-v8a": {
      "url": "https://your-host.example/tierpulse-kernel/v2.7.1+tp.1/libeasytier_android_jni.so",
      "sha256": "64 位小写十六进制 SHA-256",
      "size": 24117248
    }
  }
}
```

字段要求（由 `core/src/kernel.rs::parse_manifest` 校验）：

| 字段 | 说明 |
| --- | --- |
| `version` | 必填。可包含字母、数字、`.`、`_`、`+`、`-`，最长 48 字符；与当前内核版本比较判断 `isNewer`（兼容 `1.2.3+tp.1` 这类后缀，按数值段比较） |
| `abi` | 必须等于 `easytier-android-jni-v1` |
| `minAppVersion` | 可选。若当前 App 版本低于此值则判定不兼容 |
| `notes` | 可选。展示给用户的更新说明 |
| `assets` | 按设备 ABI 选择（`arm64-v8a`，兼容别名 `arm64` / `armv7`）。也可以省略 `assets`，在顶层直接写 `url` / `sha256` / `size` |
| `url` | 必填。仅允许 `https://`（明文 http 会被拒绝） |
| `sha256` | 必填。64 位十六进制，下载后强制校验，不匹配则拒绝安装 |
| `size` | 建议填写。用于进度显示与合理范围校验（内核约 10–80 MB） |

App 端可在「设置 → 内核管理 → 生成清单模板」中按当前设备与版本生成一份模板并复制。

## 2. 发布新版内核

### 方式 A：GitHub Actions（推荐）

1. 推送标签 `kernel-v2.7.1+tp.1`；或手动运行 `Build EasyTier Kernel` 并填写 version、勾选 release；或直接更新 `main` 上的 `tools/kernel-version.txt`（或 `tools/build-kernel.sh` / `build-kernel.yml`），推送后会自动触发构建与发布。
2. workflow 会：
   - 克隆 EasyTier `v2.7.1`（或修改 `EASYTIER_REF` 指向新版本）
   - 用 `tools/build-kernel.sh` 构建 `arm64-v8a` 与 `armeabi-v7a` 内核
   - 计算 SHA-256 与文件大小，生成 `kernel-manifest.json` 并附带在 Release 中
3. workflow 会自动把产物上传到版本标签 `kernel-v<version>` 与固定标签 `kernel-latest`（标记 `--latest=false`，不抢占 GitHub latest）。App 默认地址 `releases/download/kernel-latest/kernel-manifest.json` 无需修改即可读到新清单。如需换仓库，可在设置页直接修改仓库名，或填写具体标签下 `kernel-manifest.json` 的 https 链接。

### 方式 B：本地构建并自行托管

```bash
./tools/build-kernel.sh arm64-v8a
sha256sum build-cache/kernel/arm64-v8a/libeasytier_android_jni.so
stat -c%s build-cache/kernel/arm64-v8a/libeasytier_android_jni.so
```

把 `.so` 与填写好 `url`、`sha256`、`size` 的 `kernel-manifest.json` 上传到任意静态托管即可。

> 升级到新 EasyTier 版本时：如果上游修改了 `easytier-android-jni` 的导出函数名或签名（目前为 `setTunFd / parseConfig / runNetworkInstance / retainNetworkInstance / deleteNetworkInstance / collectNetworkInfos / listInstances / callJsonRpc / getLastError / stopAllInstances / startConfigServerClient / stopConfigServerClient / isConfigServerClientConnected`），需要同步更新 `EasyTierJNI.kt` 与 `core/src/kernel.rs` 的必需符号列表并提升 `abi` 版本，此时应发布新版 APK。

## 3. 校验与安装流程

1. `KernelUpdateService.checkManifest`：HTTPS 直连拉取清单文本（不经过镜像）→ Rust `kernel/parse_manifest` 返回 `{compatible, isNewer, reason, manifest}`（清单内 `url` 强制 `https://`）。
2. 用户点击安装 → 下载到 `cacheDir/kernel_update_<ts>.so`，实时回调进度。
3. Rust `kernel/validate_artifact`：
   - 文件存在、大小在合理区间
   - SHA-256 与清单一致
   - ELF 64 位、小端、`ET_DYN`、机器类型 `aarch64`
   - 二进制中包含必需 JNI 符号字符串
4. `NativeBridge.stageKernel(version, path)`：Kotlin 复制到 `filesDir/kernel/<version>/libeasytier_android_jni.so`，写入 `filesDir/kernel/active.json`：
   ```json
   {"version":"2.7.1+tp.1","file":"v2.7.1+tp.1/libeasytier_android_jni.so","installedAt":1730000000000,"size":24117248}
   ```
   并清理旧版本目录；临时文件删除。
5. App 提示「重启后生效」，红色/彩色「重启生效」按钮调用 `AlarmManager` 450ms 后重新拉起 `MainActivity` 并退出当前进程（如正在连接会先断开）。
6. 启动时 `KernelLoader.ensureLoaded()`：
   - 读取 `active.json`，校验版本号格式（`^[A-Za-z0-9._+\-]{1,48}$`）并确认路径位于 `kernel/` 目录内
   - `System.load(绝对路径)`；失败时调用 `libtierpulse_core.so` 导出的 JNI 函数 `Java_com_tierpulse_tierpulse_KernelLoader_nativeMemfdFromFile`（Rust 通过 `memfd_create` syscall 创建匿名只读内存文件并拷入内核），成功则 `System.load("/proc/self/fd/<fd>")`；再失败则 `System.loadLibrary("easytier_android_jni")` 回退内置版本
   - 成功的版本号、路径、`usingUpdate`、`loadError` 通过 `kernelInfo` 显示在设置页与内核自检页

## 4. 回退

设置页「回退内置内核」会调用 `clearKernelUpdate` 删除 `active.json` 与独立版本目录，并提示重启；重启后将加载 APK 内置的 EasyTier 内核（版本号见 `tools/kernel-version.txt`，当前 `2.7.1+tp.1`）。若新内核在加载阶段崩溃，`KernelLoader` 的兜底加载也会自动回退到内置内核（`loadError` 会记录首次失败原因）。

## 5. 常见问题

- **提示「清单不兼容：内核 ABI …」**：清单的 `abi` 不是 `easytier-android-jni-v1`，或 `assets` 中没有 `arm64-v8a`。
- **提示「已是最新版本」**：清单 `version` 不高于当前 `effectiveKernelVersion`。比较规则：忽略前导 `v` 与大小写；先逐段比较主版本数字（`2.7.2` 高于 `2.7.1+tp.99`），主版本相同时再比较 `+tp.N` 修订号（`+tp.10 > +tp.2 > +tp.1 > 无后缀`，`+tp.01` 与 `+tp.1` 视为相同）。
- **内置内核版本与独立内核版本保持一致**：两者共用 `tools/kernel-version.txt`（APK 构建时由 Gradle 读取并注入 `BuildConfig.BUNDLED_KERNEL_VERSION`）。若修改了内置内核相关源码需要让 App 识别为新版本，请同步更新该文件（例如 `2.7.1+tp.2`），`Build EasyTier Kernel` 会自动发布对应的 `kernel-v*` 与 `kernel-latest` 清单；同版本号不会误报有更新。
- **下载 403 / 404**：GitHub Release 附件需要仓库为公开，或把清单与内核放到可匿名访问的地址。
- **SHA-256 不匹配**：重新计算并更新清单；不要绕过校验。
