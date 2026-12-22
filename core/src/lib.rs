pub mod android_bridge;
pub mod kernel;
pub mod model;
pub mod telemetry;
pub mod toml_build;

use model::{KERNEL_ABI, now_ms};
use serde_json::{Value, json};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::OnceLock;
use tokio::runtime::Runtime;

pub const CORE_VERSION: &str = env!("CARGO_PKG_VERSION");
pub const FFI_ABI: u32 = 1;

pub fn runtime() -> &'static Runtime {
    static RT: OnceLock<Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("tierpulse-core")
            .enable_all()
            .build()
            .expect("failed to initialize tokio runtime")
    })
}

fn ok(data: Value) -> Value { json!({ "ok": true, "data": data }) }
fn err(code: &str, message: impl Into<String>) -> Value {
    json!({ "ok": false, "error": { "code": code, "message": message.into() } })
}

pub fn dispatch(method: &str, params: &Value) -> Result<Value, String> {
    match method {
        "app/ping" => Ok(json!({
            "coreVersion": CORE_VERSION,
            "ffiAbi": FFI_ABI,
            "kernelAbi": KERNEL_ABI,
            "timestamp": now_ms(),
            "runtime": "rust+tokio"
        })),
        "config/default" => {
            let p = model::normalize_profile(model::Profile::default());
            serde_json::to_value(p).map_err(|e| e.to_string())
        }
        "config/normalize" => {
            let profile = params.get("profile").cloned().ok_or("缺少 profile")?;
            let p = model::profile_from_value(profile)?;
            serde_json::to_value(p).map_err(|e| e.to_string())
        }
        "config/validate" => {
            let profile = params.get("profile").cloned().ok_or("缺少 profile")?;
            toml_build::config_validate_result(profile)
        }
        "config/build_toml" => {
            let profile = params.get("profile").cloned().ok_or("缺少 profile")?;
            let p = model::profile_from_value(profile)?;
            let (errors, warnings) = toml_build::validate_profile(&p);
            if !errors.is_empty() {
                return Ok(json!({
                    "ok": false,
                    "errors": errors,
                    "warnings": warnings,
                    "toml": "",
                    "redactedToml": "",
                    "instanceName": p.instance_name,
                    "profile": p,
                    "kernelAbi": KERNEL_ABI
                }));
            }
            let toml = toml_build::build_toml(&p).map_err(|e| e.join("；"))?;
            let redacted = toml_build::redact_toml(&toml);
            Ok(json!({
                "ok": true,
                "errors": [],
                "warnings": warnings,
                "toml": toml,
                "redactedToml": redacted,
                "instanceName": p.instance_name,
                "profile": p,
                "kernelAbi": KERNEL_ABI
            }))
        }
        "config/presets" => Ok(json!({ "presets": model::preset_list() })),
        "config/apply_preset" => {
            let profile = params.get("profile").cloned().ok_or("缺少 profile")?;
            let preset_id = params.get("presetId").and_then(Value::as_str).ok_or("缺少 presetId")?;
            let out = model::apply_preset(profile, preset_id)?;
            Ok(json!({ "profile": out }))
        }
        "config/random" => {
            let kind = params.get("kind").and_then(Value::as_str).ok_or("缺少 kind")?;
            let len = params.get("length").and_then(Value::as_u64).map(|v| v as usize);
            model::random_value(kind, len)
        }
        "config/rotate_keys" => {
            let profile = params.get("profile").cloned().ok_or("缺少 profile")?;
            let mut p = model::profile_from_value(profile)?;
            let (sk, pk) = model::gen_keypair();
            p.secure_private_key = sk;
            p.secure_public_key = pk;
            p.secure_mode = true;
            p = model::normalize_profile(p);
            Ok(json!({ "profile": p }))
        }
        "status/summarize" => Ok(telemetry::summarize(params, None)),
        "status/reset" => {
            let instance = params.get("instanceName").and_then(Value::as_str);
            telemetry::reset_state(instance);
            Ok(json!({ "ok": true }))
        }
        "log/append" => Ok(telemetry::append_log(params)),
        "log/list" => Ok(telemetry::list_logs(params)),
        "log/clear" => Ok(telemetry::clear_logs()),
        "kernel/validate_artifact" => kernel::validate_artifact(params),
        "kernel/parse_manifest" => kernel::parse_manifest(params),
        "kernel/abi" => Ok(json!({ "abi": KERNEL_ABI, "ffiAbi": FFI_ABI })),
        other => Err(format!("未知方法: {other}")),
    }
}

fn handle_request(raw: &str) -> String {
    let parsed: Value = match serde_json::from_str(raw) {
        Ok(v) => v,
        Err(e) => return err("bad_json", format!("请求不是有效 JSON: {e}")).to_string(),
    };
    let method = match parsed.get("method").and_then(Value::as_str) {
        Some(m) if !m.is_empty() => m,
        _ => return err("bad_request", "缺少 method").to_string(),
    };
    let params = match parsed.get("params") {
        Some(v) if !v.is_null() => v.clone(),
        _ => json!({}),
    };
    match dispatch(method, &params) {
        Ok(data) => ok(data).to_string(),
        Err(message) => err("operation_failed", message).to_string(),
    }
}

#[no_mangle]
pub extern "C" fn tp_abi_version() -> u32 { FFI_ABI }

/// Flutter 通过 dart:ffi 调用：传入 JSON 字符串，返回新分配的 JSON 字符串（需用 tp_free 释放）。
#[no_mangle]
pub extern "C" fn tp_call(req: *const c_char) -> *mut c_char {
    let response = if req.is_null() {
        err("bad_request", "空请求指针").to_string()
    } else {
        match unsafe { CStr::from_ptr(req) }.to_str() {
            Ok(s) => handle_request(s),
            Err(_) => err("bad_request", "请求不是有效 UTF-8").to_string(),
        }
    };
    CString::new(response)
        .unwrap_or_else(|_| CString::new("{\"ok\":false,\"error\":{\"code\":\"internal\",\"message\":\"response contained NUL\"}}").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn tp_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe { drop(CString::from_raw(ptr)); }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_roundtrip_works() {
        let req = CString::new(r#"{"method":"config/default","params":{}}"#).unwrap();
        let out_ptr = tp_call(req.as_ptr());
        let out = unsafe { CStr::from_ptr(out_ptr) }.to_str().unwrap().to_string();
        tp_free(out_ptr);
        let v: Value = serde_json::from_str(&out).unwrap();
        assert_eq!(v["ok"], true);
        assert_eq!(v["data"]["networkingMethod"], "public");
        assert_eq!(v["data"]["dhcp"], true);
    }

    #[test]
    fn unknown_method_returns_error_envelope() {
        let v = handle_request(r#"{"method":"nope"}"#);
        let v: Value = serde_json::from_str(&v).unwrap();
        assert_eq!(v["ok"], false);
        assert!(v["error"]["message"].as_str().unwrap().contains("未知方法"));
    }

    #[test]
    fn build_toml_reports_validation_errors() {
        let mut p = model::Profile::default();
        p.network_name = "x".into();
        let v = dispatch("config/build_toml", &json!({ "profile": p })).unwrap();
        assert_eq!(v["ok"], false);
        assert!(!v["errors"].as_array().unwrap().is_empty());
    }
}