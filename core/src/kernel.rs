use crate::model::KERNEL_ABI;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::path::Path;

const MIN_KERNEL_SIZE: u64 = 64 * 1024;
const MAX_KERNEL_SIZE: u64 = 300 * 1024 * 1024;
const REQUIRED_SYMBOLS: &[&str] = &[
    "Java_com_easytier_jni_EasyTierJNI_runNetworkInstance",
    "Java_com_easytier_jni_EasyTierJNI_parseConfig",
    "Java_com_easytier_jni_EasyTierJNI_setTunFd",
    "Java_com_easytier_jni_EasyTierJNI_collectNetworkInfos",
    "Java_com_easytier_jni_EasyTierJNI_deleteNetworkInstance",
    "Java_com_easytier_jni_EasyTierJNI_callJsonRpc",
];

fn hex(bytes: &[u8]) -> String {
    const H: &[u8] = b"0123456789abcdef";
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        s.push(H[(b >> 4) as usize] as char);
        s.push(H[(b & 0x0f) as usize] as char);
    }
    s
}

fn bytes_contain(haystack: &[u8], needle: &[u8]) -> bool {
    if needle.is_empty() || haystack.len() < needle.len() { return false; }
    haystack.windows(needle.len()).any(|w| w == needle)
}

fn elf_abi(class: u8, machine: u16) -> String {
    match (class, machine) {
        (2, 183) => "arm64-v8a".into(),
        (1, 40) => "armeabi-v7a".into(),
        (2, 62) => "x86_64".into(),
        (2, 3) => "x86".into(),
        (1, 3) => "x86".into(),
        _ => format!("unknown(class={class},machine={machine})"),
    }
}

pub fn validate_artifact(params: &Value) -> Result<Value, String> {
    let path = params.get("path").and_then(Value::as_str).unwrap_or("").trim().to_string();
    if path.is_empty() { return Err("缺少内核文件路径".into()); }
    let expected_sha = params.get("expectedSha256").and_then(Value::as_str).unwrap_or("").trim().to_ascii_lowercase();
    let expected_abi = params.get("deviceAbi").and_then(Value::as_str).unwrap_or("").trim().to_string();

    let p = Path::new(&path);
    let meta = std::fs::metadata(p).map_err(|e| format!("无法读取内核文件: {e}"))?;
    if !meta.is_file() { return Err("内核路径不是文件".into()); }
    let size = meta.len();
    let mut errors: Vec<String> = Vec::new();
    if !(MIN_KERNEL_SIZE..=MAX_KERNEL_SIZE).contains(&size) {
        errors.push(format!("内核文件大小异常（{:.2} MB），不在 64 KB–300 MB 范围内", size as f64 / 1048576.0));
    }

    let bytes = if size <= MAX_KERNEL_SIZE * 2 {
        crate::runtime().block_on(async { tokio::fs::read(p).await }).map_err(|e| format!("读取内核文件失败: {e}"))?
    } else {
        Vec::new()
    };
    let sha256 = hex(&Sha256::digest(&bytes).as_slice());
    let mut elf_abi_value = String::new();
    let mut symbols_found = 0usize;

    if bytes.len() < 64 {
        errors.push("文件过小，不是有效的 ELF 共享库".into());
    } else {
        if &bytes[0..4] != b"\x7fELF" {
            errors.push("文件不是 ELF 共享库（缺少 ELF 魔数）".into());
        } else {
            let class = bytes[4];
            let data = bytes[5];
            let e_type = u16::from_le_bytes([bytes[16], bytes[17]]);
            let machine = u16::from_le_bytes([bytes[18], bytes[19]]);
            if data != 1 { errors.push("仅支持小端 ELF".into()); }
            if e_type != 3 { errors.push("内核必须是共享库（ET_DYN）".into()); }
            if class != 2 && class != 1 { errors.push("ELF 位宽无效".into()); }
            elf_abi_value = elf_abi(class, machine);
            if !expected_abi.is_empty() && elf_abi_value != expected_abi {
                errors.push(format!("内核架构为 {elf_abi_value}，与设备架构 {expected_abi} 不匹配"));
            }
            if !matches!(elf_abi_value.as_str(), "arm64-v8a" | "armeabi-v7a" | "x86_64") {
                errors.push(format!("不支持的设备架构: {elf_abi_value}"));
            }
        }
        for sym in REQUIRED_SYMBOLS {
            if bytes_contain(&bytes, sym.as_bytes()) {
                symbols_found += 1;
            } else {
                errors.push(format!("缺少 EasyTier JNI 符号：{sym}"));
            }
        }
        if !bytes_contain(&bytes, KERNEL_ABI.as_bytes()) {
            // 仅作提示：官方上游构建默认不含 TierPulse 的 ABI 标记，因此不作为阻断错误。
        }
    }

    if !expected_sha.is_empty() {
        if expected_sha.len() != 64 || !expected_sha.chars().all(|c| c.is_ascii_hexdigit()) {
            errors.push("期望的 SHA-256 格式无效".into());
        } else if expected_sha != sha256 {
            errors.push("SHA-256 校验失败，文件可能损坏或被替换".into());
        }
    }

    Ok(json!({
        "ok": errors.is_empty(),
        "errors": errors,
        "sha256": sha256,
        "size": size,
        "elfAbi": elf_abi_value,
        "symbolsFound": symbols_found,
        "symbolsRequired": REQUIRED_SYMBOLS.len(),
        "expectedSha256": expected_sha,
    }))
}

fn parse_version_nums(v: &str) -> Vec<u64> {
    let mut out = Vec::new();
    let mut cur = String::new();
    for ch in v.trim().trim_start_matches(['v', 'V']).chars() {
        if ch.is_ascii_digit() {
            cur.push(ch);
        } else if !cur.is_empty() {
            out.push(cur.parse::<u64>().unwrap_or(0));
            cur.clear();
        }
    }
    if !cur.is_empty() { out.push(cur.parse::<u64>().unwrap_or(0)); }
    out
}

/// 解析版本号：`[v]主版本[+tp.N][+其它]`。
/// - 主版本：`+`/`-` 之前的数字段（如 2.7.1）
/// - TierPulse 修订号：`+tp.N`（大小写不敏感；缺省视为 0）
/// - 其它 `+` 后缀：仅作数字兜底比较
fn parse_version(v: &str) -> (Vec<u64>, u64, Vec<u64>) {
    let s = v.trim();
    let s = s.strip_prefix('v').or_else(|| s.strip_prefix('V')).unwrap_or(s);
    let (core_part, suffix) = match s.split_once('+') {
        Some((core, rest)) => (core, Some(rest)),
        None => (s, None),
    };
    let core = parse_version_nums(core_part);
    let mut tp_rev: u64 = 0;
    let mut extra: Vec<u64> = Vec::new();
    if let Some(suf) = suffix {
        let lower = suf.trim().to_ascii_lowercase();
        if let Some(rest) = lower.strip_prefix("tp") {
            let digits: String = rest.chars().skip_while(|c| !c.is_ascii_digit()).take_while(|c| c.is_ascii_digit()).collect();
            if !digits.is_empty() {
                tp_rev = digits.parse::<u64>().unwrap_or(0);
            }
        } else {
            extra = parse_version_nums(&lower);
        }
    }
    (core, tp_rev, extra)
}

pub fn compare_versions(a: &str, b: &str) -> i32 {
    let (ca, ta, ea) = parse_version(a);
    let (cb, tb, eb) = parse_version(b);
    // 1. 主版本数字段逐段比较（2.7.2 > 2.7.1+tp.99）
    let n = ca.len().max(cb.len());
    for i in 0..n {
        let x = *ca.get(i).unwrap_or(&0);
        let y = *cb.get(i).unwrap_or(&0);
        if x > y { return 1; }
        if x < y { return -1; }
    }
    // 2. TierPulse 修订号比较（+tp.10 > +tp.2 > 无后缀）
    if ta > tb { return 1; }
    if ta < tb { return -1; }
    // 3. 其它 + 后缀兜底
    let m = ea.len().max(eb.len());
    for i in 0..m {
        let x = *ea.get(i).unwrap_or(&0);
        let y = *eb.get(i).unwrap_or(&0);
        if x > y { return 1; }
        if x < y { return -1; }
    }
    0
}

fn is_sha256_hex(s: &str) -> bool {
    s.len() == 64 && s.chars().all(|c| c.is_ascii_hexdigit())
}

pub fn parse_manifest(params: &Value) -> Result<Value, String> {
    let text = params.get("text").and_then(Value::as_str).unwrap_or("");
    if text.trim().is_empty() { return Err("更新清单内容为空".into()); }
    let root: Value = serde_json::from_str(text).map_err(|e| format!("更新清单不是有效 JSON: {e}"))?;
    let current_version = params.get("currentVersion").and_then(Value::as_str).unwrap_or("").trim().to_string();
    let app_version = params.get("appVersion").and_then(Value::as_str).unwrap_or("1.0.0").trim().to_string();
    let device_abi = params.get("deviceAbi").and_then(Value::as_str).unwrap_or("arm64-v8a").trim().to_string();

    let version = root.get("version").and_then(Value::as_str).unwrap_or("").trim().to_string();
    let abi = root.get("abi").and_then(Value::as_str).unwrap_or("").trim().to_string();
    let notes = root.get("notes").and_then(Value::as_str).unwrap_or("").to_string();
    let min_app_version = root.get("minAppVersion").and_then(Value::as_str).unwrap_or("").trim().to_string();

    let mut reasons: Vec<String> = Vec::new();
    if version.is_empty() { reasons.push("清单缺少 version".into()); }
    if abi != KERNEL_ABI {
        reasons.push(format!("内核 ABI “{}” 与当前 App 所需的 {KERNEL_ABI} 不兼容", if abi.is_empty() { "未知" } else { &abi }));
    }
    if !min_app_version.is_empty() && compare_versions(&app_version, &min_app_version) < 0 {
        reasons.push(format!("该内核需要 App 版本 ≥ {min_app_version}（当前 {app_version}）"));
    }

    let mut url = root.get("url").and_then(Value::as_str).unwrap_or("").trim().to_string();
    let mut sha256 = root.get("sha256").and_then(Value::as_str).unwrap_or("").trim().to_ascii_lowercase();
    let mut size = root.get("size").and_then(Value::as_u64).unwrap_or(0);
    let mut abi_name = root.get("abiName").and_then(Value::as_str).unwrap_or("").trim().to_string();

    if let Some(assets) = root.get("assets") {
        if let Some(map) = assets.as_object() {
            let selected = map.get(&device_abi).or_else(|| {
                // 兼容简写 arm64 / armv7
                let alias = match device_abi.as_str() { "arm64-v8a" => "arm64", "armeabi-v7a" => "armv7", other => other };
                map.get(alias)
            });
            if let Some(asset) = selected {
                url = asset.get("url").and_then(Value::as_str).unwrap_or("").trim().to_string();
                sha256 = asset.get("sha256").and_then(Value::as_str).unwrap_or("").trim().to_ascii_lowercase();
                size = asset.get("size").and_then(Value::as_u64).unwrap_or(0);
                abi_name = device_abi.clone();
            } else {
                reasons.push(format!("更新清单不包含适配 {device_abi} 的内核"));
            }
        }
    } else if !abi_name.is_empty() && abi_name != device_abi {
        reasons.push(format!("清单内核适配 {abi_name}，当前设备为 {device_abi}"));
    }

    if !url.is_empty() && !url.starts_with("https://") {
        reasons.push("下载地址必须以 https:// 开头（禁止明文 http 下载原生库）".into());
    } else if url.is_empty() && reasons.is_empty() {
        reasons.push("清单缺少内核下载地址 url".into());
    }
    if !sha256.is_empty() && !is_sha256_hex(&sha256) {
        reasons.push("sha256 必须是 64 位十六进制字符串".into());
    } else if sha256.is_empty() && reasons.is_empty() {
        reasons.push("清单缺少 sha256 校验值（拒绝安装未校验的内核）".into());
    }
    if size > 0 && !(MIN_KERNEL_SIZE..=MAX_KERNEL_SIZE).contains(&size) {
        reasons.push("清单中的文件大小超出合理范围".into());
    }

    let compatible = reasons.is_empty();
    let is_newer = if version.is_empty() { false } else if current_version.is_empty() { true } else { compare_versions(&version, &current_version) > 0 };

    Ok(json!({
        "compatible": compatible,
        "isNewer": is_newer,
        "reason": reasons.join("；"),
        "currentVersion": current_version,
        "appVersion": app_version,
        "deviceAbi": device_abi,
        "manifest": {
            "schema": root.get("schema").and_then(Value::as_u64).unwrap_or(1),
            "version": version,
            "abi": abi,
            "abiName": abi_name,
            "notes": notes,
            "minAppVersion": min_app_version,
            "url": url,
            "sha256": sha256,
            "size": size,
        }
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write_fake_elf(abi: &str, sha_suffix: &str) -> std::path::PathBuf {
        let mut bytes = vec![0u8; 70 * 1024];
        bytes[0..4].copy_from_slice(b"\x7fELF");
        bytes[4] = if abi == "armeabi-v7a" { 1 } else { 2 };
        bytes[5] = 1;
        bytes[16..18].copy_from_slice(&3u16.to_le_bytes());
        let machine: u16 = match abi { "arm64-v8a" => 183, "armeabi-v7a" => 40, _ => 62 };
        bytes[18..20].copy_from_slice(&machine.to_le_bytes());
        let mut blob = Vec::new();
        for s in REQUIRED_SYMBOLS { blob.extend_from_slice(s.as_bytes()); blob.push(0); }
        blob.extend_from_slice(KERNEL_ABI.as_bytes());
        bytes[4096..4096 + blob.len()].copy_from_slice(&blob);
        bytes.extend_from_slice(sha_suffix.as_bytes());
        let p = std::env::temp_dir().join(format!("tp_fake_kernel_{}_{}.so", abi, std::process::id()));
        std::fs::write(&p, bytes).unwrap();
        p
    }

    #[test]
    fn validates_elf_and_hash() {
        let p = write_fake_elf("arm64-v8a", "a");
        let out = validate_artifact(&json!({"path": p, "deviceAbi": "arm64-v8a"})).unwrap();
        assert_eq!(out["ok"], true, "{out}");
        assert_eq!(out["elfAbi"], "arm64-v8a");
        let sha = out["sha256"].as_str().unwrap().to_string();
        let out2 = validate_artifact(&json!({"path": p, "deviceAbi": "arm64-v8a", "expectedSha256": sha})).unwrap();
        assert_eq!(out2["ok"], true);
        let out3 = validate_artifact(&json!({"path": p, "deviceAbi": "arm64-v8a", "expectedSha256": "0".repeat(64)})).unwrap();
        assert_eq!(out3["ok"], false);
        assert!(out3["errors"].as_array().unwrap().iter().any(|e| e.as_str().unwrap().contains("SHA-256")));
        let out4 = validate_artifact(&json!({"path": p, "deviceAbi": "armeabi-v7a"})).unwrap();
        assert_eq!(out4["ok"], false);
        let _ = std::fs::remove_file(p);
    }

    #[test]
    fn rejects_non_elf() {
        let p = std::env::temp_dir().join(format!("tp_not_elf_{}.so", std::process::id()));
        std::fs::write(&p, vec![b'x'; 70 * 1024]).unwrap();
        let out = validate_artifact(&json!({"path": p, "deviceAbi": "arm64-v8a"})).unwrap();
        assert_eq!(out["ok"], false);
        let _ = std::fs::remove_file(p);
    }

    #[test]
    fn compares_versions() {
        assert_eq!(compare_versions("2.7.2", "2.7.1"), 1);
        assert_eq!(compare_versions("2.7.1+tp.2", "2.7.1+tp.1"), 1);
        assert_eq!(compare_versions("2.7.1", "2.7.1"), 0);
        assert_eq!(compare_versions("2.6.9", "2.7.0"), -1);
        // 内置版本与独立内核清单版本完全一致时绝不能误报更新
        assert_eq!(compare_versions("2.7.1+tp.1", "2.7.1+tp.1"), 0);
        // 前导 v、大小写、数字前导零视为同一版本
        assert_eq!(compare_versions("v2.7.1+tp.1", "2.7.1+tp.1"), 0);
        assert_eq!(compare_versions("2.7.1+TP.1", "2.7.1+tp.1"), 0);
        assert_eq!(compare_versions("2.7.1+tp.01", "2.7.1+tp.1"), 0);
        // +tp.N 按数字比较而非字符串比较
        assert_eq!(compare_versions("2.7.1+tp.10", "2.7.1+tp.2"), 1);
        assert_eq!(compare_versions("2.7.1+tp.9", "2.7.1+tp.10"), -1);
        // 主版本优先于修订号
        assert_eq!(compare_versions("2.7.2+tp.1", "2.7.1+tp.9"), 1);
        assert_eq!(compare_versions("2.7.1+tp.1", "2.7.1"), 1);
    }

    #[test]
    fn same_manifest_version_is_not_newer() {
        let manifest = json!({
            "schema": 1,
            "version": "2.7.1+tp.1",
            "abi": "easytier-android-jni-v1",
            "minAppVersion": "1.0.0",
            "notes": "test",
            "assets": {
                "arm64-v8a": { "url": "https://example.com/kernel-arm64.so", "sha256": "a".repeat(64), "size": 123456 }
            }
        });
        let out = parse_manifest(&json!({
            "text": manifest.to_string(), "currentVersion": "2.7.1+tp.1",
            "appVersion": "1.0.0", "deviceAbi": "arm64-v8a"
        })).unwrap();
        assert_eq!(out["compatible"], true, "{out}");
        assert_eq!(out["isNewer"], false, "{out}");
        let out2 = parse_manifest(&json!({
            "text": manifest.to_string(), "currentVersion": "v2.7.1+TP.1",
            "appVersion": "1.0.0", "deviceAbi": "arm64-v8a"
        })).unwrap();
        assert_eq!(out2["isNewer"], false, "{out2}");
    }

    #[test]
    fn manifest_selects_device_asset() {
        let manifest = json!({
            "schema": 1,
            "version": "2.7.1+tp.2",
            "abi": "easytier-android-jni-v1",
            "minAppVersion": "1.0.0",
            "notes": "test",
            "assets": {
                "arm64-v8a": { "url": "https://example.com/kernel-arm64.so", "sha256": "a".repeat(64), "size": 123456 },
                "armeabi-v7a": { "url": "https://example.com/kernel-armv7.so", "sha256": "b".repeat(64), "size": 123456 }
            }
        });
        let out = parse_manifest(&json!({
            "text": manifest.to_string(), "currentVersion": "2.7.1+tp.1",
            "appVersion": "1.0.0", "deviceAbi": "arm64-v8a"
        })).unwrap();
        assert_eq!(out["compatible"], true, "{out}");
        assert_eq!(out["isNewer"], true);
        assert!(out["manifest"]["url"].as_str().unwrap().contains("arm64"));
        let out2 = parse_manifest(&json!({
            "text": manifest.to_string(), "currentVersion": "2.7.1+tp.2",
            "appVersion": "1.0.0", "deviceAbi": "x86_64"
        })).unwrap();
        assert_eq!(out2["compatible"], false);
        let mut http_manifest = manifest.clone();
        http_manifest["assets"]["arm64-v8a"]["url"] = json!("http://example.com/kernel-arm64.so");
        let out3 = parse_manifest(&json!({
            "text": http_manifest.to_string(), "currentVersion": "2.7.1+tp.1",
            "appVersion": "1.0.0", "deviceAbi": "arm64-v8a"
        })).unwrap();
        assert_eq!(out3["compatible"], false, "{out3}");
        assert!(out3["reason"].as_str().unwrap().contains("https://"));
    }
}
