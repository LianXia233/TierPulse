use crate::model::now_ms;
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::{Ipv4Addr, Ipv6Addr};
use std::sync::{Mutex, OnceLock};

const HISTORY_LEN: usize = 60;
const LOG_CAP: usize = 600;
const EVENT_DEDUP_CAP: usize = 500;

#[derive(Debug, Clone)]
struct LogEntry {
    ts: u64,
    level: String,
    source: String,
    message: String,
}

impl LogEntry {
    fn to_json(&self) -> Value {
        json!({ "ts": self.ts, "level": self.level, "source": self.source, "message": self.message })
    }
}

struct TelemetryInner {
    instance: String,
    last_ts_ms: u64,
    last_rx: u64,
    last_tx: u64,
    rx_bps: f64,
    tx_bps: f64,
    rx_total: u64,
    tx_total: u64,
    rx_hist: VecDeque<f64>,
    tx_hist: VecDeque<f64>,
    logs: VecDeque<LogEntry>,
    event_order: VecDeque<String>,
    event_seen: HashSet<String>,
    last_instance_version: String,
    /// 最近一次看到每个节点的快照与时间：内核快照短暂缺少某个节点时（即使仍有中继服务器），
    /// 在 8 秒窗口内保留该节点，避免界面节点闪断/消失。
    peer_cache: HashMap<u64, (Value, u64)>,
}

impl Default for TelemetryInner {
    fn default() -> Self {
        Self {
            instance: String::new(),
            last_ts_ms: 0,
            last_rx: 0,
            last_tx: 0,
            rx_bps: 0.0,
            tx_bps: 0.0,
            rx_total: 0,
            tx_total: 0,
            rx_hist: VecDeque::with_capacity(HISTORY_LEN),
            tx_hist: VecDeque::with_capacity(HISTORY_LEN),
            logs: VecDeque::with_capacity(LOG_CAP),
            event_order: VecDeque::with_capacity(EVENT_DEDUP_CAP),
            event_seen: HashSet::new(),
            last_instance_version: String::new(),
            peer_cache: HashMap::new(),
        }
    }
}

impl TelemetryInner {
    fn push_history(&mut self, rx: f64, tx: f64) {
        if self.rx_hist.len() >= HISTORY_LEN { self.rx_hist.pop_front(); }
        if self.tx_hist.len() >= HISTORY_LEN { self.tx_hist.pop_front(); }
        self.rx_hist.push_back(rx);
        self.tx_hist.push_back(tx);
    }

    fn push_log(&mut self, level: &str, source: &str, message: &str) {
        if self.logs.len() >= LOG_CAP { self.logs.pop_front(); }
        self.logs.push_back(LogEntry {
            ts: now_ms(),
            level: level.to_string(),
            source: source.to_string(),
            message: message.to_string(),
        });
    }

    fn push_event(&mut self, event: &str) -> bool {
        if self.event_seen.contains(event) { return false; }
        if self.event_order.len() >= EVENT_DEDUP_CAP {
            if let Some(old) = self.event_order.pop_front() { self.event_seen.remove(&old); }
        }
        self.event_seen.insert(event.to_string());
        self.event_order.push_back(event.to_string());
        let lower = event.to_ascii_lowercase();
        let level = if lower.contains("error") || lower.contains("failed") || lower.contains("panic") {
            "error"
        } else if lower.contains("warn") {
            "warn"
        } else {
            "info"
        };
        self.push_log(level, "kernel", event);
        true
    }

    fn reset(&mut self) {
        self.last_ts_ms = 0;
        self.last_rx = 0;
        self.last_tx = 0;
        self.rx_bps = 0.0;
        self.tx_bps = 0.0;
        self.rx_total = 0;
        self.tx_total = 0;
        self.rx_hist.clear();
        self.tx_hist.clear();
        self.event_seen.clear();
        self.event_order.clear();
        self.peer_cache.clear();
    }
}

fn state() -> &'static Mutex<TelemetryInner> {
    static STATE: OnceLock<Mutex<TelemetryInner>> = OnceLock::new();
    STATE.get_or_init(|| Mutex::new(TelemetryInner::default()))
}

fn get_ci<'a>(obj: &'a Value, names: &[&str]) -> Option<&'a Value> {
    let map = obj.as_object()?;
    for name in names {
        if let Some(v) = map.get(*name) {
            if !v.is_null() { return Some(v); }
        }
    }
    None
}

fn as_u64(v: Option<&Value>) -> u64 {
    match v {
        Some(Value::Number(n)) => n.as_u64().or_else(|| n.as_i64().map(|i| i.max(0) as u64)).unwrap_or(0),
        Some(Value::String(s)) => s.trim().parse().unwrap_or(0),
        Some(Value::Bool(b)) => u64::from(*b),
        _ => 0,
    }
}

fn as_i64(v: Option<&Value>) -> i64 {
    match v {
        Some(Value::Number(n)) => n.as_i64().or_else(|| n.as_u64().map(|u| u as i64)).unwrap_or(0),
        Some(Value::String(s)) => s.trim().parse().unwrap_or(0),
        _ => 0,
    }
}

fn as_f64(v: Option<&Value>) -> f64 {
    match v {
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0),
        Some(Value::String(s)) => s.trim().parse().unwrap_or(0.0),
        _ => 0.0,
    }
}

fn as_str(v: Option<&Value>) -> String {
    match v {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        Some(Value::Bool(b)) => b.to_string(),
        _ => String::new(),
    }
}

fn as_str_list(v: Option<&Value>) -> Vec<String> {
    match v {
        Some(Value::Array(items)) => items.iter().map(|x| as_str(Some(x))).filter(|s| !s.is_empty()).collect(),
        Some(Value::String(s)) if !s.is_empty() => vec![s.clone()],
        _ => vec![],
    }
}

fn decode_ipv4(v: Option<&Value>) -> Option<String> {
    let v = v?;
    if let Some(s) = v.as_str() {
        return if s.is_empty() { None } else { Some(s.to_string()) };
    }
    if let Some(obj) = v.as_object() {
        if let Some(addr) = obj.get("addr") {
            let raw = as_u64(Some(addr)) as u32;
            return Some(Ipv4Addr::from(raw).to_string());
        }
        if let Some(inner) = obj.get("address") {
            return decode_ipv4(Some(inner));
        }
        if let Some(inner) = obj.get("ipv4") {
            return decode_ipv4(Some(inner));
        }
        if let Some(s) = obj.get("ip") {
            return decode_ipv4(Some(s));
        }
    }
    None
}

fn decode_ipv6(v: Option<&Value>) -> Option<String> {
    let v = v?;
    if let Some(s) = v.as_str() {
        return if s.is_empty() { None } else { Some(s.to_string()) };
    }
    let obj = v.as_object()?;
    if let Some(inner) = obj.get("address") { return decode_ipv6(Some(inner)); }
    if obj.contains_key("part1") {
        let parts = [
            as_u64(obj.get("part1")) as u32,
            as_u64(obj.get("part2")) as u32,
            as_u64(obj.get("part3")) as u32,
            as_u64(obj.get("part4")) as u32,
        ];
        let mut bytes = [0u8; 16];
        for (i, part) in parts.iter().enumerate() {
            bytes[i * 4..i * 4 + 4].copy_from_slice(&part.to_be_bytes());
        }
        let ip = Ipv6Addr::from(bytes);
        if ip.is_unspecified() { return None; }
        return Some(ip.to_string());
    }
    None
}

fn decode_inet4(v: Option<&Value>) -> Option<String> {
    let v = v?;
    if let Some(s) = v.as_str() {
        if s.contains('/') { return Some(s.to_string()); }
        return None;
    }
    let obj = v.as_object()?;
    if let Some(inner) = obj.get("ipv4") { return decode_inet4(Some(inner)); }
    let ip = decode_ipv4(obj.get("address").or_else(|| obj.get("address")))?;
    let len = as_u64(obj.get("network_length").or_else(|| obj.get("networkLength")));
    if len == 0 { Some(ip) } else { Some(format!("{ip}/{len}")) }
}

fn decode_inet6(v: Option<&Value>) -> Option<String> {
    let v = v?;
    if let Some(s) = v.as_str() {
        if s.contains('/') { return Some(s.to_string()); }
        return None;
    }
    let obj = v.as_object()?;
    if let Some(inner) = obj.get("ipv6") { return decode_inet6(Some(inner)); }
    let ip = decode_ipv6(obj.get("address"))?;
    let len = as_u64(obj.get("network_length").or_else(|| obj.get("networkLength")));
    if len == 0 { Some(ip) } else { Some(format!("{ip}/{len}")) }
}

fn split_inet(s: &str) -> (String, Option<u8>) {
    match s.split_once('/') {
        Some((ip, p)) => (ip.to_string(), p.parse::<u8>().ok()),
        None => (s.to_string(), None),
    }
}

fn uuid_value(v: &Value) -> String {
    if let Some(s) = v.as_str() { return s.to_string(); }
    if let Some(obj) = v.as_object() {
        if obj.contains_key("part1") {
            let p1 = as_u64(obj.get("part1")) as u32;
            let p2 = as_u64(obj.get("part2")) as u32;
            let p3 = as_u64(obj.get("part3")) as u32;
            let p4 = as_u64(obj.get("part4")) as u32;
            return uuid::Uuid::from_u64_pair(((p1 as u64) << 32) | p2 as u64, ((p3 as u64) << 32) | p4 as u64).to_string();
        }
    }
    String::new()
}

fn nat_label(v: Option<&Value>) -> String {
    let s = match v {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.as_u64().unwrap_or(0).to_string(),
        _ => return String::new(),
    };
    match s.as_str() {
        "0" | "Unknown" => "未知".into(),
        "1" | "OpenInternet" => "开放互联网".into(),
        "2" | "NoPAT" => "无端口转换".into(),
        "3" | "FullCone" => "全锥型 NAT".into(),
        "4" | "Restricted" => "受限锥型 NAT".into(),
        "5" | "PortRestricted" => "端口受限锥型".into(),
        "6" | "Symmetric" => "对称型 NAT".into(),
        "7" | "SymUdpFirewall" => "对称 UDP 防火墙".into(),
        "8" | "SymmetricEasyInc" => "对称型（易增量）".into(),
        "9" | "SymmetricEasyDec" => "对称型（易减量）".into(),
        other => other.to_string(),
    }
}

fn tunnel_url(v: Option<&Value>) -> String {
    match v {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Object(map)) => as_str(map.get("url")),
        _ => String::new(),
    }
}

fn summarize_peer(route: &Value, peer: Option<&Value>) -> Value {
    let peer_id = as_u64(get_ci(route, &["peer_id", "peerId"]))
        .max(as_u64(peer.and_then(|p| get_ci(p, &["peer_id", "peerId"]))));
    let hostname = {
        let h = as_str(get_ci(route, &["hostname"]));
        if h.is_empty() { format!("节点-{peer_id}") } else { h }
    };
    let ipv4_inet = decode_inet4(get_ci(route, &["ipv4_addr", "ipv4Addr"]));
    let (ipv4, prefix) = ipv4_inet.as_deref().map(split_inet).unwrap_or((String::new(), None));
    let ipv6_inet = decode_inet6(get_ci(route, &["ipv6_addr", "ipv6Addr"])).unwrap_or_default();
    let proxy_cidrs = as_str_list(get_ci(route, &["proxy_cidrs", "proxyCidrs"]));
    let cost = as_i64(get_ci(route, &["cost"]));
    let path_latency = as_i64(get_ci(route, &["path_latency", "pathLatency"]));
    let next_hop = as_u64(get_ci(route, &["next_hop_peer_id", "nextHopPeerId"]));
    let version = as_str(get_ci(route, &["version"]));

    let direct_ids: Vec<String> = get_ci(peer.unwrap_or(&Value::Null), &["directly_connected_conns", "directlyConnectedConns"])
        .and_then(Value::as_array)
        .map(|a| a.iter().map(uuid_value).filter(|s| !s.is_empty()).collect())
        .unwrap_or_default();

    let mut conns_out = Vec::new();
    let mut total_rx = 0u64;
    let mut total_tx = 0u64;
    let mut best_latency: Option<f64> = None;
    let mut best_tunnel = String::new();
    let mut direct = false;
    let mut max_loss: f64 = 0.0;

    if let Some(conns) = peer.and_then(|p| get_ci(p, &["conns"])).and_then(Value::as_array) {
        for conn in conns {
            let conn_id = as_str(get_ci(conn, &["conn_id", "connId"]));
            let tunnel = get_ci(conn, &["tunnel"]).unwrap_or(&Value::Null);
            let tunnel_type = as_str(get_ci(tunnel, &["tunnel_type", "tunnelType"]));
            let local_addr = tunnel_url(get_ci(tunnel, &["local_addr", "localAddr"]));
            let remote_addr = tunnel_url(get_ci(tunnel, &["remote_addr", "remoteAddr"]));
            let resolved = tunnel_url(get_ci(tunnel, &["resolved_remote_addr", "resolvedRemoteAddr"]));
            let stats = get_ci(conn, &["stats"]).unwrap_or(&Value::Null);
            let rx = as_u64(get_ci(stats, &["rx_bytes", "rxBytes"]));
            let tx = as_u64(get_ci(stats, &["tx_bytes", "txBytes"]));
            let rx_packets = as_u64(get_ci(stats, &["rx_packets", "rxPackets"]));
            let tx_packets = as_u64(get_ci(stats, &["tx_packets", "txPackets"]));
            let latency_us = as_u64(get_ci(stats, &["latency_us", "latencyUs"]));
            let loss_rate = as_f64(get_ci(conn, &["loss_rate", "lossRate"]));
            let is_closed = get_ci(conn, &["is_closed", "isClosed"]).and_then(Value::as_bool).unwrap_or(false);
            let features = as_str_list(get_ci(conn, &["features"]));
            total_rx = total_rx.saturating_add(rx);
            total_tx = total_tx.saturating_add(tx);
            max_loss = max_loss.max(loss_rate);
            let is_direct = direct_ids.iter().any(|id| id == &conn_id)
                || (!direct_ids.is_empty() && !tunnel_type.to_ascii_lowercase().contains("relay"));
            if is_direct && !is_closed { direct = true; }
            let latency_ms = if latency_us > 0 { Some((latency_us as f64 / 1000.0 * 100.0).round() / 100.0) } else { None };
            if is_direct {
                if let Some(l) = latency_ms {
                    best_latency = Some(best_latency.map(|b| b.min(l)).unwrap_or(l));
                }
                if best_tunnel.is_empty() && !tunnel_type.is_empty() { best_tunnel = tunnel_type.clone(); }
            }
            conns_out.push(json!({
                "connId": conn_id,
                "tunnelType": tunnel_type,
                "localAddr": local_addr,
                "remoteAddr": remote_addr,
                "resolvedRemoteAddr": resolved,
                "rxBytes": rx,
                "txBytes": tx,
                "rxPackets": rx_packets,
                "txPackets": tx_packets,
                "latencyMs": latency_ms,
                "lossRate": loss_rate,
                "isClient": get_ci(conn, &["is_client", "isClient"]).and_then(Value::as_bool).unwrap_or(false),
                "features": features,
                "isClosed": is_closed,
                "isDirect": is_direct,
            }));
        }
    }
    if best_tunnel.is_empty() {
        best_tunnel = conns_out.iter().filter_map(|c| c.get("tunnelType").and_then(Value::as_str))
            .find(|s| !s.is_empty()).unwrap_or("").to_string();
    }
    let relation = if direct {
        "direct"
    } else if !conns_out.is_empty() {
        "relay"
    } else {
        "unknown"
    };
    if direct_ids.is_empty() && conns_out.len() == 1 {
        // 仅有一条连接时，如果隧道类型不是 relay，则视为直连
        let t = best_tunnel.to_ascii_lowercase();
        if !t.is_empty() && !t.contains("relay") && !t.contains("public") {
            if let Some(first) = conns_out.first_mut() { first["isDirect"] = Value::Bool(true); }
        }
    }

    json!({
        "peerId": peer_id,
        "hostname": hostname,
        "virtualIpv4": ipv4,
        "virtualIpv4Inet": ipv4_inet.unwrap_or_default(),
        "prefixLen": prefix,
        "virtualIpv6": ipv6_inet,
        "version": version,
        "cost": cost,
        "pathCost": path_latency,
        "nextHopPeerId": next_hop,
        "proxyCidrs": proxy_cidrs,
        "relation": relation,
        "direct": direct,
        "tunnelType": best_tunnel,
        "latencyMs": best_latency,
        "lossRate": max_loss,
        "rxBytes": total_rx,
        "txBytes": total_tx,
        "conns": conns_out,
    })
}

fn select_instance<'a>(root: &'a Value, instance_name: &str) -> Option<&'a Value> {
    if let Some(map) = get_ci(root, &["map"]).and_then(Value::as_object) {
        if !instance_name.is_empty() {
            if let Some(v) = map.get(instance_name) { return Some(v); }
        }
        return map.values().next();
    }
    // 某些版本可能直接返回单个 RunningInfo 或 {instanceName: info}
    if root.get("my_node_info").is_some() || root.get("myNodeInfo").is_some() || root.get("running").is_some() {
        return Some(root);
    }
    let map = root.as_object()?;
    if !instance_name.is_empty() {
        if let Some(v) = map.get(instance_name) { return Some(v); }
    }
    map.values().find(|v| v.get("my_node_info").is_some() || v.get("myNodeInfo").is_some())
}

pub fn reset_state(instance: Option<&str>) {
    let mut st = state().lock().unwrap_or_else(|e| e.into_inner());
    st.reset();
    if let Some(i) = instance {
        st.instance = i.to_string();
    }
}

pub fn summarize(params: &Value, force_now_ms: Option<u64>) -> Value {
    let now = force_now_ms.unwrap_or_else(now_ms);
    let instance_name = as_str(get_ci(params, &["instanceName", "instance_name"]));
    let raw_value = get_ci(params, &["raw", "info"]).cloned();
    let root_opt: Option<Value> = match raw_value {
        Some(Value::String(s)) if !s.trim().is_empty() => serde_json::from_str::<Value>(&s).ok(),
        Some(v @ Value::Object(_)) => Some(v),
        _ => None,
    };

    let mut st = state().lock().unwrap_or_else(|e| e.into_inner());
    if st.instance != instance_name && !instance_name.is_empty() {
        // 切换实例时重置速率基线与节点缓存，保留历史日志
        st.instance = instance_name.clone();
        st.last_ts_ms = 0;
        st.last_rx = 0;
        st.last_tx = 0;
        st.rx_bps = 0.0;
        st.tx_bps = 0.0;
        st.peer_cache.clear();
    }
    let logs: Vec<Value> = st.logs.iter().rev().take(200).rev().map(LogEntry::to_json).collect();

    let Some(root) = root_opt else {
        return json!({
            "connected": false,
            "running": false,
            "instanceName": st.instance,
            "kernelVersion": "",
            "peerId": 0,
            "hostname": "",
            "virtualIpv4": "",
            "virtualIpv4Inet": "",
            "virtualIpv6": "",
            "listeners": [],
            "publicIpv4": "",
            "publicIpv6": "",
            "natType": "",
            "peers": [],
            "routes": [],
            "advertisedRoutes": [],
            "foreignNetworks": [],
            "traffic": { "rxBps": 0.0, "txBps": 0.0, "rxTotal": st.rx_total, "txTotal": st.tx_total, "history": [], "rxHistory": [], "txHistory": [] },
            "events": [],
            "alerts": [],
            "logs": logs,
            "updatedAt": now,
        });
    };

    let Some(info) = select_instance(&root, &instance_name) else {
        return json!({
            "connected": false,
            "running": false,
            "instanceName": st.instance,
            "error": "未找到运行中的网络实例",
            "peers": [], "routes": [], "advertisedRoutes": [], "foreignNetworks": [],
            "traffic": { "rxBps": 0.0, "txBps": 0.0, "rxTotal": st.rx_total, "txTotal": st.tx_total, "history": [], "rxHistory": [], "txHistory": [] },
            "events": [], "alerts": [ { "level": "warn", "message": "未找到运行中的网络实例" } ],
            "logs": logs,
            "updatedAt": now,
        });
    };

    let running = get_ci(info, &["running"]).and_then(Value::as_bool).unwrap_or(false);
    let error_msg = as_str(get_ci(info, &["error_msg", "errorMsg"]));
    let my = get_ci(info, &["my_node_info", "myNodeInfo"]).unwrap_or(&Value::Null);
    let peer_id = as_u64(get_ci(my, &["peer_id", "peerId"]));
    let hostname = as_str(get_ci(my, &["hostname"]));
    let kernel_version = as_str(get_ci(my, &["version"]));
    let virtual_ipv4_inet = decode_inet4(get_ci(my, &["virtual_ipv4", "virtualIpv4"])).unwrap_or_default();
    let (virtual_ipv4, _) = split_inet(&virtual_ipv4_inet);
    let virtual_ipv6_inet = decode_inet6(get_ci(my, &["virtual_ipv6", "virtualIpv6"])).unwrap_or_default();
    let (virtual_ipv6, _) = split_inet(&virtual_ipv6_inet);

    let ips = get_ci(my, &["ips"]).unwrap_or(&Value::Null);
    let mut public_ipv4 = decode_ipv4(get_ci(ips, &["public_ipv4", "publicIpv4"])).unwrap_or_default();
    if public_ipv4 == "0.0.0.0" { public_ipv4.clear(); }
    let public_ipv6 = decode_ipv6(get_ci(ips, &["public_ipv6", "publicIpv6"])).unwrap_or_default();
    let mut listeners = as_str_list(get_ci(my, &["listeners"]));
    if listeners.is_empty() {
        listeners = get_ci(my, &["listeners"]).and_then(Value::as_array)
            .map(|a| a.iter().map(|v| tunnel_url(Some(v))).filter(|s| !s.is_empty()).collect())
            .unwrap_or_default();
    }
    if listeners.is_empty() {
        listeners = get_ci(ips, &["listeners"]).and_then(Value::as_array)
            .map(|a| a.iter().map(|v| tunnel_url(Some(v))).filter(|s| !s.is_empty()).collect())
            .unwrap_or_default();
    }
    // my_node_info.listeners 元素可能就是 {url: "..."}，上面的 as_str_list 会得到空串，这里再兜底一次
    if listeners.is_empty() {
        if let Some(arr) = get_ci(my, &["listeners"]).and_then(Value::as_array) {
            listeners = arr.iter().map(|v| tunnel_url(Some(v))).filter(|s| !s.is_empty()).collect();
        }
    }

    let stun = get_ci(my, &["stun_info", "stunInfo"]).unwrap_or(&Value::Null);
    let nat_type = nat_label(get_ci(stun, &["udp_nat_type", "udpNatType"]));
    let mut stun_public_ips = as_str_list(get_ci(stun, &["public_ip", "publicIp"]));
    if stun_public_ips.is_empty() {
        if let Some(p) = decode_ipv4(get_ci(stun, &["public_ip", "publicIp"])) { stun_public_ips.push(p); }
    }
    if public_ipv4.is_empty() {
        public_ipv4 = stun_public_ips.iter().find(|x| x.parse::<Ipv4Addr>().is_ok()).cloned().unwrap_or_default();
    }

    // 事件并入日志
    let mut new_events = Vec::new();
    if let Some(events) = get_ci(info, &["events"]).and_then(Value::as_array) {
        for ev in events {
            if let Some(s) = ev.as_str() {
                if !s.is_empty() && st.push_event(s) {
                    new_events.push(s.to_string());
                }
            }
        }
    }
    if !kernel_version.is_empty() && st.last_instance_version != kernel_version {
        st.last_instance_version = kernel_version.clone();
        st.push_log("info", "system", &format!("EasyTier 内核已就绪：v{kernel_version}"));
    }
    if !error_msg.is_empty() {
        if st.push_event(&format!("instance_error: {error_msg}")) {
            new_events.push(format!("实例错误：{error_msg}"));
        }
    }

    // 组装节点与路由
    let routes_arr = get_ci(info, &["routes"]).and_then(Value::as_array).cloned().unwrap_or_default();
    let peers_arr = get_ci(info, &["peers"]).and_then(Value::as_array).cloned().unwrap_or_default();
    let pairs_arr = get_ci(info, &["peer_route_pairs", "peerRoutePairs"]).and_then(Value::as_array).cloned().unwrap_or_default();

    let mut peers_out: Vec<Value> = Vec::new();
    let mut traffic_peers_src: Vec<Value> = Vec::new();
    let find_peer = |pid: u64| -> Option<&Value> {
        peers_arr.iter().find(|p| as_u64(get_ci(p, &["peer_id", "peerId"])) == pid)
    };
    if !pairs_arr.is_empty() {
        for pair in &pairs_arr {
            let route = get_ci(pair, &["route"]).unwrap_or(&Value::Null);
            let route_pid = as_u64(get_ci(route, &["peer_id", "peerId"]));
            let peer = get_ci(pair, &["peer"]).or_else(|| find_peer(route_pid));
            peers_out.push(summarize_peer(route, peer));
            if let Some(p) = peer { traffic_peers_src.push(p.clone()); }
        }
    }
    // 路由表里缺失但 peer 表仍存在的节点（例如中继/节点刚发现、路由尚未收敛）也要展示，
    // 不能因为 peer_route_pairs 非空就忽略 peers 里的其余节点，否则会表现为“节点时有时无”。
    for route in &routes_arr {
        let pid = as_u64(get_ci(route, &["peer_id", "peerId"]));
        if !peers_out.iter().any(|p| as_u64(p.get("peerId")) == pid) {
            peers_out.push(summarize_peer(route, find_peer(pid)));
        }
    }
    for peer in &peers_arr {
        let pid = as_u64(get_ci(peer, &["peer_id", "peerId"]));
        if pid != 0 && !peers_out.iter().any(|p| as_u64(p.get("peerId")) == pid) {
            let fake_route = json!({ "peer_id": pid });
            peers_out.push(summarize_peer(&fake_route, Some(peer)));
        }
    }
    if traffic_peers_src.is_empty() { traffic_peers_src = peers_arr.clone(); }
    peers_out.sort_by(|a, b| {
        let da = a.get("direct").and_then(Value::as_bool).unwrap_or(false);
        let db = b.get("direct").and_then(Value::as_bool).unwrap_or(false);
        db.cmp(&da).then_with(|| as_u64(a.get("peerId")).cmp(&as_u64(b.get("peerId"))))
    });
    // 节点列表防抖：内核快照偶发短暂缺项 / 顺序抖动时，8 秒内沿用上一次非空列表，
    // 避免界面上的在线节点反复消失、重载。真正断开（running=false）时立即清空。
    if running {
        let mut merged: Vec<Value> = Vec::with_capacity(peers_out.len());
        let mut seen: HashSet<u64> = HashSet::new();
        for p in peers_out.drain(..) {
            let pid = as_u64(p.get("peerId"));
            if pid != 0 {
                seen.insert(pid);
                st.peer_cache.insert(pid, (p.clone(), now));
            }
            merged.push(p);
        }
        for (pid, (p, ts)) in st.peer_cache.iter() {
            if !seen.contains(pid) && now.saturating_sub(*ts) < 8_000 {
                merged.push(p.clone());
            }
        }
        st.peer_cache.retain(|_, (_, ts)| now.saturating_sub(*ts) < 8_000);
        peers_out = merged;
    } else {
        st.peer_cache.clear();
    }

    // 流量按去重后的 peer conns 统计
    let mut total_rx = 0u64;
    let mut total_tx = 0u64;
    for p in &peers_out {
        total_rx = total_rx.saturating_add(as_u64(p.get("rxBytes")));
        total_tx = total_tx.saturating_add(as_u64(p.get("txBytes")));
    }
    let _ = &traffic_peers_src;

    let dt_ms = if st.last_ts_ms == 0 { 0 } else { now.saturating_sub(st.last_ts_ms) };
    if dt_ms > 0 && now > st.last_ts_ms {
        if total_rx >= st.last_rx && total_tx >= st.last_tx {
            let dt_s = dt_ms as f64 / 1000.0;
            st.rx_bps = (total_rx - st.last_rx) as f64 / dt_s;
            st.tx_bps = (total_tx - st.last_tx) as f64 / dt_s;
        } else {
            st.rx_bps = 0.0;
            st.tx_bps = 0.0;
        }
        st.last_ts_ms = now;
        st.last_rx = total_rx;
        st.last_tx = total_tx;
        st.rx_total = total_rx;
        st.tx_total = total_tx;
        let rx_now = st.rx_bps;
        let tx_now = st.tx_bps;
        st.push_history(rx_now, tx_now);
    } else if st.last_ts_ms == 0 {
        st.last_ts_ms = now;
        st.last_rx = total_rx;
        st.last_tx = total_tx;
        st.rx_total = total_rx;
        st.tx_total = total_tx;
    }

    let mut advertised_routes: Vec<String> = Vec::new();
    let push_route = |r: String, list: &mut Vec<String>| {
        if !r.is_empty() && !list.contains(&r) { list.push(r); }
    };
    for p in &peers_out {
        if let Some(cidrs) = p.get("proxyCidrs").and_then(Value::as_array) {
            for c in cidrs { push_route(as_str(Some(c)), &mut advertised_routes); }
        }
    }
    let mut routes_out: Vec<Value> = routes_arr.iter().map(|r| {
        json!({
            "peerId": as_u64(get_ci(r, &["peer_id", "peerId"])),
            "hostname": as_str(get_ci(r, &["hostname"])),
            "virtualIpv4": decode_inet4(get_ci(r, &["ipv4_addr", "ipv4Addr"])).unwrap_or_default(),
            "virtualIpv6": decode_inet6(get_ci(r, &["ipv6_addr", "ipv6Addr"])).unwrap_or_default(),
            "nextHopPeerId": as_u64(get_ci(r, &["next_hop_peer_id", "nextHopPeerId"])),
            "cost": as_i64(get_ci(r, &["cost"])),
            "pathLatency": as_i64(get_ci(r, &["path_latency", "pathLatency"])),
            "proxyCidrs": as_str_list(get_ci(r, &["proxy_cidrs", "proxyCidrs"])),
            "version": as_str(get_ci(r, &["version"])),
        })
    }).collect();
    routes_out.sort_by_key(|r| as_u64(r.get("peerId")));

    // 外部网络汇总
    let mut foreign_networks = Vec::new();
    if let Some(info_map) = get_ci(info, &["foreign_network_summary", "foreignNetworkSummary"])
        .and_then(|s| get_ci(s, &["info_map", "infoMap"]))
        .and_then(Value::as_object)
    {
        for (k, v) in info_map {
            foreign_networks.push(json!({
                "peerId": as_u64(get_ci(v, &["peer_id", "peerId"])).max(k.parse::<u64>().unwrap_or(0)),
                "networkCount": as_u64(get_ci(v, &["network_count", "networkCount"])),
                "peerCount": as_u64(get_ci(v, &["peer_count", "peerCount"])),
            }));
        }
    }

    // 健康提示
    let mut alerts: Vec<Value> = Vec::new();
    if !running {
        alerts.push(json!({ "level": "error", "message": if error_msg.is_empty() { "实例未运行".to_string() } else { error_msg.clone() } }));
    }
    if running && peers_out.is_empty() {
        alerts.push(json!({ "level": "info", "message": "尚未发现其他节点，正在通过节点发现…".to_string() }));
    }
    let mut seen_ips = HashSet::new();
    for p in &peers_out {
        let ip = as_str(p.get("virtualIpv4"));
        if !ip.is_empty() && !seen_ips.insert(ip.clone()) {
            alerts.push(json!({ "level": "warn", "message": format!("检测到重复的虚拟 IP：{ip}") }));
        }
        let loss = as_f64(p.get("lossRate"));
        if loss > 0.1 {
            alerts.push(json!({ "level": "warn", "message": format!("{} 丢包率较高（{:.0}%）", as_str(p.get("hostname")), loss * 100.0) }));
        }
        let pv = as_str(p.get("version"));
        let peer_ip = as_str(p.get("virtualIpv4"));
        let local_mm = major_minor(&kernel_version);
        let peer_mm = major_minor(&pv);
        // 只对本网络内、版本号可解析的节点提示版本差异；
        // 公共服务器/中继节点（如 cf-ws-relay）与自定义版本串不参与比较，避免刷屏误报。
        if !peer_ip.is_empty()
            && !local_mm.is_empty()
            && !peer_mm.is_empty()
            && peer_mm != local_mm
        {
            alerts.push(json!({ "level": "warn", "message": format!("{} 的内核版本为 {pv}，与本机 {kernel_version} 不同", as_str(p.get("hostname"))) }));
        }
    }

    let rx_hist: Vec<f64> = st.rx_hist.iter().copied().collect();
    let tx_hist: Vec<f64> = st.tx_hist.iter().copied().collect();
    let history: Vec<Value> = rx_hist.iter().zip(tx_hist.iter()).map(|(rx, tx)| json!({ "rx": rx, "tx": tx })).collect();
    let logs: Vec<Value> = st.logs.iter().rev().take(200).rev().map(LogEntry::to_json).collect();

    json!({
        "connected": running && !virtual_ipv4_inet.is_empty(),
        "running": running,
        "instanceName": if st.instance.is_empty() { instance_name } else { st.instance.clone() },
        "kernelVersion": kernel_version,
        "peerId": peer_id,
        "hostname": hostname,
        "virtualIpv4": virtual_ipv4,
        "virtualIpv4Inet": virtual_ipv4_inet,
        "virtualIpv6": virtual_ipv6,
        "virtualIpv6Inet": virtual_ipv6_inet,
        "listeners": listeners,
        "publicIpv4": public_ipv4,
        "publicIpv6": public_ipv6,
        "stunPublicIps": stun_public_ips,
        "natType": nat_type,
        "peers": peers_out,
        "routes": routes_out,
        "advertisedRoutes": advertised_routes,
        "foreignNetworks": foreign_networks,
        "traffic": {
            "rxBps": st.rx_bps,
            "txBps": st.tx_bps,
            "rxTotal": st.rx_total,
            "txTotal": st.tx_total,
            "history": history,
            "rxHistory": rx_hist,
            "txHistory": tx_hist,
        },
        "events": new_events,
        "alerts": alerts,
        "logs": logs,
        "updatedAt": now,
    })
}

fn major_minor(v: &str) -> String {
    let cleaned = v.trim_start_matches('v');
    let parts: Vec<&str> = cleaned.split(|c: char| !c.is_ascii_digit()).collect();
    let nums: Vec<&str> = parts.into_iter().filter(|s| !s.is_empty()).take(2).collect();
    nums.join(".")
}

pub fn append_log(params: &Value) -> Value {
    let level = {
        let l = as_str(get_ci(params, &["level"]));
        if matches!(l.as_str(), "info" | "warn" | "error" | "debug") { l } else { "info".into() }
    };
    let source = {
        let s = as_str(get_ci(params, &["source"]));
        if s.is_empty() { "app".into() } else { s }
    };
    let message = as_str(get_ci(params, &["message"]));
    if !message.is_empty() {
        let mut st = state().lock().unwrap_or_else(|e| e.into_inner());
        st.push_log(&level, &source, &message);
    }
    json!({ "ok": true })
}

pub fn list_logs(params: &Value) -> Value {
    let limit = as_u64(get_ci(params, &["limit"])).clamp(1, 600) as usize;
    let since_ts = as_u64(get_ci(params, &["sinceTs", "since_ts"]));
    let st = state().lock().unwrap_or_else(|e| e.into_inner());
    let logs: Vec<Value> = st.logs.iter()
        .filter(|l| since_ts == 0 || l.ts > since_ts)
        .rev().take(limit).collect::<Vec<_>>().into_iter().rev().map(LogEntry::to_json).collect();
    json!({ "logs": logs, "total": st.logs.len() })
}

pub fn clear_logs() -> Value {
    let mut st = state().lock().unwrap_or_else(|e| e.into_inner());
    st.logs.clear();
    json!({ "ok": true })
}

#[cfg(test)]
mod tests {
    use super::*;

    static TEST_LOCK: Mutex<()> = Mutex::new(());

    fn sample_info() -> Value {
        json!({
            "dev_name": "tun0",
            "running": true,
            "my_node_info": {
                "peer_id": 1,
                "hostname": "phone",
                "version": "2.7.1",
                "virtual_ipv4": { "address": { "addr": u32::from_be_bytes([10,126,126,2]) }, "network_length": 24 },
                "ips": {
                    "public_ipv4": { "addr": u32::from_be_bytes([203,0,113,7]) },
                    "listeners": [ { "url": "tcp://0.0.0.0:11010" } ]
                },
                "stun_info": { "udp_nat_type": 3, "public_ip": ["203.0.113.7"] },
                "listeners": [ { "url": "tcp://0.0.0.0:11010" } ]
            },
            "events": ["[2026-12-21] hello", "[2026-12-21] hello"],
            "routes": [{
                "peer_id": 2,
                "ipv4_addr": { "address": { "addr": u32::from_be_bytes([10,126,126,1]) }, "network_length": 24 },
                "next_hop_peer_id": 2,
                "cost": 1,
                "path_latency": 1,
                "hostname": "nas",
                "version": "2.7.1",
                "proxy_cidrs": ["192.168.10.0/24"]
            }],
            "peers": [{
                "peer_id": 2,
                "conns": [{
                    "conn_id": "c1",
                    "tunnel": { "tunnel_type": "tcp", "local_addr": { "url": "tcp://10.0.0.2:11010" }, "remote_addr": { "url": "tcp://203.0.113.8:11010" } },
                    "stats": { "rx_bytes": 1000, "tx_bytes": 2000, "latency_us": 23500 },
                    "loss_rate": 0.01
                }],
                "directly_connected_conns": ["c1"]
            }],
            "peer_route_pairs": [{
                "route": {
                    "peer_id": 2,
                    "ipv4_addr": { "address": { "addr": u32::from_be_bytes([10,126,126,1]) }, "network_length": 24 },
                    "next_hop_peer_id": 2, "cost": 1, "path_latency": 1, "hostname": "nas", "version": "2.7.1",
                    "proxy_cidrs": ["192.168.10.0/24"]
                },
                "peer": {
                    "peer_id": 2,
                    "conns": [{
                        "conn_id": "c1",
                        "tunnel": { "tunnel_type": "tcp", "local_addr": { "url": "tcp://10.0.0.2:11010" }, "remote_addr": { "url": "tcp://203.0.113.8:11010" } },
                        "stats": { "rx_bytes": 1000, "tx_bytes": 2000, "latency_us": 23500 },
                        "loss_rate": 0.01
                    }],
                    "directly_connected_conns": ["c1"]
                }
            }],
            "foreign_network_summary": { "info_map": { "2": { "peer_id": 2, "network_count": 1, "peer_count": 3 } } }
        })
    }

    #[test]
    fn summarize_extracts_peers_routes_and_rates() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        reset_state(Some("test-inst"));
        let raw = json!({ "map": { "test-inst": sample_info() } });
        let first = summarize(&json!({ "raw": raw, "instanceName": "test-inst" }), Some(1_000));
        assert_eq!(first["peerId"], 1);
        assert_eq!(first["virtualIpv4"], "10.126.126.2");
        assert_eq!(first["virtualIpv4Inet"], "10.126.126.2/24");
        assert_eq!(first["publicIpv4"], "203.0.113.7");
        assert_eq!(first["natType"], "全锥型 NAT");
        assert_eq!(first["listeners"][0], "tcp://0.0.0.0:11010");
        assert_eq!(first["peers"][0]["hostname"], "nas");
        assert_eq!(first["peers"][0]["virtualIpv4"], "10.126.126.1");
        assert_eq!(first["peers"][0]["relation"], "direct");
        assert_eq!(first["peers"][0]["latencyMs"], 23.5);
        assert_eq!(first["advertisedRoutes"][0], "192.168.10.0/24");
        assert_eq!(first["foreignNetworks"][0]["networkCount"], 1);
        assert_eq!(first["events"].as_array().unwrap().len(), 1);

        // 第二次采集：流量 +1000/+2000 bytes，间隔 2 秒
        let mut info2 = sample_info();
        info2["peer_route_pairs"][0]["peer"]["conns"][0]["stats"]["rx_bytes"] = json!(2000);
        info2["peer_route_pairs"][0]["peer"]["conns"][0]["stats"]["tx_bytes"] = json!(6000);
        let second = summarize(&json!({ "raw": { "map": { "test-inst": info2 } }, "instanceName": "test-inst" }), Some(3_000));
        assert_eq!(second["traffic"]["rxBps"], 500.0);
        assert_eq!(second["traffic"]["txBps"], 2000.0);
        assert_eq!(second["traffic"]["history"].as_array().unwrap().len(), 1);
        assert!(second["events"].as_array().unwrap().is_empty());
    }

    #[test]
    fn summarize_includes_peer_only_in_peers_list() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        reset_state(Some("test-inst"));
        let mut info = sample_info();
        // 模拟路由表暂未收敛：peer_route_pairs 只有中继服务器，但 peers 里已经出现 node-3。
        info["peers"].as_array_mut().unwrap().push(json!({
            "peer_id": 3,
            "conns": [{
                "conn_id": "c2",
                "tunnel": { "tunnel_type": "relay", "remote_addr": { "url": "tcp://203.0.113.9:11010" } },
                "stats": { "rx_bytes": 10, "tx_bytes": 20, "latency_us": 0 },
                "loss_rate": 0.0
            }],
            "directly_connected_conns": []
        }));
        let out = summarize(&json!({ "raw": { "map": { "test-inst": info } }, "instanceName": "test-inst" }), Some(1_000));
        let peers = out["peers"].as_array().unwrap();
        assert_eq!(peers.len(), 2);
        assert!(peers.iter().any(|p| p["peerId"] == 3 && p["relation"] == "relay"));
        assert!(peers.iter().any(|p| p["hostname"] == "nas"));
    }

    #[test]
    fn summarize_keeps_recently_seen_peer_when_snapshot_temporarily_omits_it() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        reset_state(Some("test-inst"));
        let mut with_ug23 = sample_info();
        with_ug23["peers"].as_array_mut().unwrap().push(json!({ "peer_id": 3, "conns": [] }));
        with_ug23["routes"].as_array_mut().unwrap().push(json!({
            "peer_id": 3, "hostname": "node-3", "version": "2.7.1",
            "ipv4_addr": { "address": { "addr": u32::from_be_bytes([10,126,126,3]) }, "network_length": 24 },
            "next_hop_peer_id": 3, "cost": 1
        }));
        let seen = summarize(&json!({ "raw": { "map": { "test-inst": with_ug23 } }, "instanceName": "test-inst" }), Some(1_000));
        assert_eq!(seen["peers"].as_array().unwrap().len(), 2);

        // 2 秒后的快照只剩中继服务器：仍在 8 秒窗口内，node-3 不应从界面消失。
        let only_relay = sample_info();
        let sticky = summarize(&json!({ "raw": { "map": { "test-inst": only_relay } }, "instanceName": "test-inst" }), Some(3_000));
        assert_eq!(sticky["peers"].as_array().unwrap().len(), 2);
        assert!(sticky["peers"].as_array().unwrap().iter().any(|p| p["hostname"] == "node-3"));

        // 超过 8 秒仍未再出现，才认为节点确实离线。
        let expired = summarize(&json!({ "raw": { "map": { "test-inst": sample_info() } }, "instanceName": "test-inst" }), Some(9_500));
        assert_eq!(expired["peers"].as_array().unwrap().len(), 1);
        assert_eq!(expired["peers"][0]["hostname"], "nas");
    }

    #[test]
    fn handles_missing_raw() {
        let _guard = TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        reset_state(Some("x"));
        let v = summarize(&json!({ "raw": null, "instanceName": "x" }), Some(10));
        assert_eq!(v["connected"], false);
        assert_eq!(v["peers"].as_array().unwrap().len(), 0);
    }

    #[test]
    fn logs_buffer_roundtrip() {
        clear_logs();
        append_log(&json!({"message": "hello", "level": "warn"}));
        let logs = list_logs(&json!({"limit": 10}));
        assert_eq!(logs["logs"].as_array().unwrap().last().unwrap()["message"], "hello");
        assert_eq!(logs["logs"].as_array().unwrap().last().unwrap()["level"], "warn");
    }
}