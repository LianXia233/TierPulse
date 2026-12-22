use base64::{Engine as _, engine::general_purpose::STANDARD as B64};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use std::time::{SystemTime, UNIX_EPOCH};
use uuid::Uuid;
use x25519_dalek::{PublicKey, StaticSecret};

pub const U64_UNLIMITED: &str = "18446744073709551615";
pub const KERNEL_ABI: &str = "easytier-android-jni-v1";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct PeerEntry {
    pub uri: String,
    pub public_key: String,
}

impl Default for PeerEntry {
    fn default() -> Self {
        Self { uri: String::new(), public_key: String::new() }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct ProxyNetwork {
    pub cidr: String,
    pub mapped_cidr: String,
    pub allow: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct PortForward {
    pub bind_addr: String,
    pub dst_addr: String,
    pub proto: String,
    pub comment: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct VpnPortalClient {
    pub name: String,
    pub virtual_ip: String,
    pub groups: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct DnsRecord {
    pub name: String,
    #[serde(rename = "type")]
    pub record_type: String,
    pub value: String,
    pub ttl: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct DnsZone {
    pub origin: String,
    pub ttl: u32,
    pub records: Vec<DnsRecord>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct ManagedCredential {
    pub credential_id: String,
    pub credential_secret: String,
    pub groups: Vec<String>,
    pub allow_relay: bool,
    pub allowed_proxy_cidrs: Vec<String>,
    pub expiry_unix: i64,
    pub reusable: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct AclRule {
    pub name: String,
    pub description: String,
    pub priority: u32,
    pub enabled: bool,
    /// 1=TCP, 2=UDP, 3=ICMP, 4=ICMPv6, 5=Any
    pub protocol: u32,
    pub ports: Vec<String>,
    pub source_ips: Vec<String>,
    pub destination_ips: Vec<String>,
    pub source_ports: Vec<String>,
    /// 0=Noop, 1=Allow, 2=Drop
    pub action: u32,
    pub rate_limit: u32,
    pub burst_limit: u32,
    pub stateful: bool,
    pub source_groups: Vec<String>,
    pub destination_groups: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct AclChain {
    pub name: String,
    /// 1=Inbound, 2=Outbound, 3=Forward
    pub chain_type: u32,
    pub description: String,
    pub enabled: bool,
    /// 0=Noop, 1=Allow, 2=Drop
    pub default_action: u32,
    pub rules: Vec<AclRule>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
pub struct GroupDeclare {
    pub group_name: String,
    pub group_secret: String,
}

fn default_true() -> bool { true }
fn default_mtu() -> u32 { 1380 }
fn default_multi_thread_count() -> u32 { 2 }
fn default_protocol() -> String { "tcp".into() }
fn default_relay_whitelist() -> String { "*".into() }
fn default_compress() -> String { "None".into() }
fn default_encryption() -> String { "aes-gcm".into() }
fn default_foreign_limit() -> String { U64_UNLIMITED.into() }
fn default_inst_limit() -> String { U64_UNLIMITED.into() }

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct FlagsConfig {
    pub default_protocol: String,
    pub dev_name: String,
    pub enable_encryption: bool,
    pub enable_ipv6: bool,
    pub mtu: u32,
    pub latency_first: bool,
    pub enable_exit_node: bool,
    pub no_tun: bool,
    pub use_smoltcp: bool,
    pub relay_network_whitelist: String,
    pub disable_p2p: bool,
    pub relay_all_peer_rpc: bool,
    pub disable_udp_hole_punching: bool,
    pub multi_thread: bool,
    pub data_compress_algo: String,
    pub bind_device: bool,
    pub enable_kcp_proxy: bool,
    pub disable_kcp_input: bool,
    pub disable_relay_kcp: bool,
    pub proxy_forward_by_system: bool,
    pub accept_dns: bool,
    pub private_mode: bool,
    pub enable_quic_proxy: bool,
    pub disable_quic_input: bool,
    pub disable_relay_quic: bool,
    pub foreign_relay_bps_limit: String,
    pub multi_thread_count: u32,
    pub enable_relay_foreign_network_kcp: bool,
    pub enable_relay_foreign_network_quic: bool,
    pub encryption_algorithm: String,
    pub disable_sym_hole_punching: bool,
    pub p2p_only: bool,
    pub disable_tcp_hole_punching: bool,
    pub lazy_p2p: bool,
    pub need_p2p: bool,
    pub instance_recv_bps_limit: String,
    pub disable_upnp: bool,
    pub disable_relay_data: bool,
    pub enable_udp_broadcast_relay: bool,
    pub socket_mark: Option<u32>,
    pub prefer_peer_relay: bool,
    pub enable_udp_fec: bool,
    pub enable_udp_fec_kcp: bool,
    pub enable_udp_fec_quic: bool,
}

impl Default for FlagsConfig {
    fn default() -> Self {
        Self {
            default_protocol: default_protocol(),
            dev_name: String::new(),
            enable_encryption: true,
            enable_ipv6: true,
            mtu: default_mtu(),
            latency_first: false,
            enable_exit_node: false,
            no_tun: false,
            use_smoltcp: false,
            relay_network_whitelist: default_relay_whitelist(),
            disable_p2p: false,
            relay_all_peer_rpc: false,
            disable_udp_hole_punching: false,
            multi_thread: true,
            data_compress_algo: default_compress(),
            bind_device: true,
            enable_kcp_proxy: false,
            disable_kcp_input: false,
            disable_relay_kcp: false,
            proxy_forward_by_system: false,
            accept_dns: false,
            private_mode: false,
            enable_quic_proxy: false,
            disable_quic_input: false,
            disable_relay_quic: false,
            foreign_relay_bps_limit: default_foreign_limit(),
            multi_thread_count: default_multi_thread_count(),
            enable_relay_foreign_network_kcp: false,
            enable_relay_foreign_network_quic: false,
            encryption_algorithm: default_encryption(),
            disable_sym_hole_punching: false,
            p2p_only: false,
            disable_tcp_hole_punching: false,
            lazy_p2p: false,
            need_p2p: false,
            instance_recv_bps_limit: default_inst_limit(),
            disable_upnp: false,
            disable_relay_data: false,
            enable_udp_broadcast_relay: false,
            socket_mark: None,
            prefer_peer_relay: false,
            enable_udp_fec: false,
            enable_udp_fec_kcp: false,
            enable_udp_fec_quic: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Profile {
    pub id: String,
    pub name: String,
    pub network_name: String,
    pub network_secret: String,
    /// psk | credential
    pub auth_mode: String,
    /// public | manual | standalone
    pub networking_method: String,
    /// 公共服务器地址列表（不限数量，顺序即尝试顺序）。
    pub public_server_urls: Vec<String>,
    pub peers: Vec<PeerEntry>,
    pub hostname: String,
    pub instance_name: String,

    pub dhcp: bool,
    pub dhcp_cidr: String,
    pub dhcpv6: bool,
    pub dhcpv6_cidr: String,
    pub ipv4: String,
    pub prefix_len: u8,
    pub ipv6_cidr: String,

    pub listeners: Vec<String>,
    pub mapped_listeners: Vec<String>,
    pub exit_nodes: Vec<String>,
    pub proxy_networks: Vec<ProxyNetwork>,
    pub manual_routes: Vec<String>,
    pub enable_manual_routes: bool,

    pub socks5_enabled: bool,
    pub socks5_port: u16,
    pub port_forwards: Vec<PortForward>,

    pub vpn_portal_enabled: bool,
    pub vpn_portal_listen: String,
    pub vpn_portal_private_key: String,
    pub vpn_portal_clients: Vec<VpnPortalClient>,

    pub secure_mode: bool,
    pub secure_private_key: String,
    pub secure_public_key: String,

    pub enable_magic_dns: bool,
    pub dns_domain: String,
    pub dns_zones: Vec<DnsZone>,

    pub stun_servers: Vec<String>,
    pub tcp_stun_servers: Vec<String>,
    pub stun_servers_v6: Vec<String>,
    pub tcp_whitelist: Vec<String>,
    pub udp_whitelist: Vec<String>,

    pub managed_credentials: Vec<ManagedCredential>,

    pub acl_enabled: bool,
    pub acl_chains: Vec<AclChain>,
    pub acl_group_declares: Vec<GroupDeclare>,
    pub acl_group_members: Vec<String>,

    pub flags: FlagsConfig,

    /// 仅 App 使用的偏好：本次连接是否使用默认出口路由（由 exitNodes 推导）
    pub auto_connect: bool,
}

impl Default for Profile {
    fn default() -> Self {
        let id = Uuid::new_v4().to_string();
        Self {
            name: "我的第一个网络".into(),
            // 网络名称与网络密钥必须由用户手动填写，默认留空。
            network_name: String::new(),
            network_secret: String::new(),
            id: id.clone(),
            auth_mode: "psk".into(),
            networking_method: "public".into(),
            // 不预设任何官方/第三方公共服务器，由用户自行填写，数量不限。
            public_server_urls: vec![],
            peers: vec![],
            hostname: format!("TierPulse-{}", gen_hex_upper(4)),
            instance_name: format!("tierpulse-{}", id.chars().take(8).collect::<String>()),
            dhcp: true,
            dhcp_cidr: String::new(),
            dhcpv6: false,
            dhcpv6_cidr: String::new(),
            ipv4: "10.126.126.1".into(),
            prefix_len: 24,
            ipv6_cidr: String::new(),
            listeners: vec!["tcp://0.0.0.0:11010".into(), "udp://0.0.0.0:11010".into()],
            mapped_listeners: vec![],
            exit_nodes: vec![],
            proxy_networks: vec![],
            manual_routes: vec![],
            enable_manual_routes: false,
            socks5_enabled: false,
            socks5_port: 1080,
            port_forwards: vec![],
            vpn_portal_enabled: false,
            vpn_portal_listen: "0.0.0.0:51820".into(),
            vpn_portal_private_key: String::new(),
            vpn_portal_clients: vec![],
            secure_mode: false,
            secure_private_key: String::new(),
            secure_public_key: String::new(),
            enable_magic_dns: true,
            dns_domain: String::new(),
            dns_zones: vec![],
            stun_servers: vec![],
            tcp_stun_servers: vec![],
            stun_servers_v6: vec![],
            tcp_whitelist: vec![],
            udp_whitelist: vec![],
            managed_credentials: vec![],
            acl_enabled: false,
            acl_chains: vec![],
            acl_group_declares: vec![],
            acl_group_members: vec![],
            flags: FlagsConfig::default(),
            auto_connect: false,
        }
    }
}

pub fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

pub fn random_bytes(n: usize) -> Vec<u8> {
    let mut buf = vec![0u8; n];
    if getrandom::fill(&mut buf).is_err() {
        // 极端环境回退：用时间与 UUID 哈希填充，避免 panic。
        let mut seed = format!("{}:{}", now_ms(), Uuid::new_v4()).into_bytes();
        while seed.len() < n { seed.extend_from_slice(&seed.clone()); }
        buf.copy_from_slice(&seed[..n]);
    }
    buf
}

fn base62(bytes: &[u8]) -> String {
    const ALPHABET: &[u8] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    bytes.iter().map(|b| ALPHABET[(*b as usize) % ALPHABET.len()] as char).collect()
}

fn gen_hex_upper(len: usize) -> String {
    const HEX: &[u8] = b"0123456789ABCDEF";
    random_bytes(len).iter().map(|b| HEX[(*b as usize) & 0x0f] as char).collect()
}

pub fn gen_network_name() -> String {
    const ALNUM: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    let suffix: String = random_bytes(6).iter().map(|b| ALNUM[(*b as usize) % ALNUM.len()] as char).collect();
    format!("TP-{suffix}")
}

pub fn gen_secret(len: usize) -> String {
    const ALNUM: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%^&*-_";
    random_bytes(len).iter().map(|b| ALNUM[(*b as usize) % ALNUM.len()] as char).collect()
}

pub fn gen_hostname() -> String {
    format!("TierPulse-{}", gen_hex_upper(4))
}

pub fn gen_keypair() -> (String, String) {
    let mut raw = [0u8; 32];
    let bytes = random_bytes(32);
    raw.copy_from_slice(&bytes);
    let secret = StaticSecret::from(raw);
    let public = PublicKey::from(&secret);
    (B64.encode(secret.as_bytes()), B64.encode(public.as_bytes()))
}

pub fn normalize_profile(mut p: Profile) -> Profile {
    let trimmed_id = p.id.trim().to_string();
    if Uuid::parse_str(&trimmed_id).is_err() {
        p.id = Uuid::new_v4().to_string();
    } else {
        p.id = trimmed_id;
    }
    p.name = p.name.trim().to_string();
    p.network_name = p.network_name.trim().to_string();
    p.hostname = p.hostname.trim().to_string();
    if p.hostname.is_empty() {
        p.hostname = gen_hostname();
    }
    let inst_ok = !p.instance_name.is_empty()
        && p.instance_name.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_');
    if !inst_ok {
        p.instance_name = format!("tierpulse-{}", p.id.chars().take(8).collect::<String>());
    }
    if p.auth_mode != "credential" {
        p.auth_mode = "psk".into();
    }
    if !matches!(p.networking_method.as_str(), "public" | "manual" | "standalone") {
        p.networking_method = "public".into();
    }
    // 公共服务器：去空白、去空项、去重，保留用户填写顺序，不限数量。
    {
        let mut cleaned: Vec<String> = Vec::new();
        for u in &p.public_server_urls {
            let t = u.trim();
            if !t.is_empty() && !cleaned.iter().any(|x| x == t) {
                cleaned.push(t.to_string());
            }
        }
        p.public_server_urls = cleaned;
    }
    for peer in &mut p.peers {
        peer.uri = peer.uri.trim().to_string();
        peer.public_key = peer.public_key.trim().to_string();
    }
    for f in &mut p.port_forwards {
        f.bind_addr = f.bind_addr.trim().to_string();
        f.dst_addr = f.dst_addr.trim().to_string();
        if f.proto.trim().is_empty() { f.proto = "tcp".into(); }
        f.proto = f.proto.trim().to_lowercase();
    }
    for c in &mut p.vpn_portal_clients {
        c.name = c.name.trim().to_string();
        c.virtual_ip = c.virtual_ip.trim().to_string();
    }
    // 认证模式与安全模式保持一致
    let needs_secure = p.auth_mode == "credential"
        || p.secure_mode
        || p.peers.iter().any(|peer| peer.uri.trim().to_ascii_lowercase().starts_with("derp://"))
        || p.public_server_urls.iter().any(|u| u.trim().to_ascii_lowercase().starts_with("derp://"));
    if needs_secure {
        p.secure_mode = true;
        if p.secure_private_key.is_empty() || p.secure_public_key.is_empty() {
            let (sk, pk) = gen_keypair();
            p.secure_private_key = sk;
            p.secure_public_key = pk;
        }
    }
    p.flags.accept_dns = p.enable_magic_dns;
    if p.flags.mtu == 0 { p.flags.mtu = default_mtu(); }
    if p.flags.multi_thread_count == 0 { p.flags.multi_thread_count = 2; }
    if p.flags.default_protocol.trim().is_empty() { p.flags.default_protocol = "tcp".into(); }
    if p.flags.encryption_algorithm.trim().is_empty() { p.flags.encryption_algorithm = "aes-gcm".into(); }
    if p.flags.data_compress_algo.trim().is_empty() { p.flags.data_compress_algo = "None".into(); }
    if p.flags.relay_network_whitelist.trim().is_empty() { p.flags.relay_network_whitelist = "*".into(); }
    if p.flags.foreign_relay_bps_limit.trim().is_empty() { p.flags.foreign_relay_bps_limit = U64_UNLIMITED.into(); }
    if p.flags.instance_recv_bps_limit.trim().is_empty() { p.flags.instance_recv_bps_limit = U64_UNLIMITED.into(); }
    p
}

pub fn deep_merge(base: &mut Value, patch: &Value) {
    match (base, patch) {
        (Value::Object(b), Value::Object(p)) => {
            for (k, v) in p {
                match b.get_mut(k) {
                    Some(existing) if existing.is_object() && v.is_object() => deep_merge(existing, v),
                    _ => { b.insert(k.clone(), v.clone()); }
                }
            }
        }
        (b, p) => *b = p.clone(),
    }
}

pub fn preset_list() -> Value {
    json!([
        {
            "id": "home",
            "name": "家庭互联",
            "subtitle": "通过公共服务器互联家中设备",
            "description": "自动分配虚拟地址，通过你填写的公共服务器发现家中设备，适合手机访问 NAS、路由器与电脑。",
            "icon": "home",
            "patch": {
                "networkingMethod": "public",
                "publicServerUrls": [],
                "dhcp": true,
                "enableMagicDns": true,
                "flags": { "mtu": 1380, "enableEncryption": true, "latencyFirst": false }
            }
        },
        {
            "id": "office",
            "name": "远程办公",
            "subtitle": "手动节点 + 固定地址",
            "description": "直接连接公司或自建公网节点，使用固定虚拟 IP 与 Magic DNS，适合访问内网服务。",
            "icon": "work",
            "patch": {
                "networkingMethod": "manual",
                "peers": [],
                "dhcp": false,
                "ipv4": "10.126.126.2",
                "prefixLen": 24,
                "enableMagicDns": true
            }
        },
        {
            "id": "gaming",
            "name": "游戏联机",
            "subtitle": "低延迟与抗丢包优先",
            "description": "开启延迟优先路由、UDP FEC 与 P2P 直连优化，尽量减少中继带来的延迟抖动。",
            "icon": "sports_esports",
            "patch": {
                "networkingMethod": "public",
                "publicServerUrls": [],
                "dhcp": true,
                "flags": {
                    "latencyFirst": true,
                    "enableUdpFec": true,
                    "disableUdpHolePunching": false,
                    "disableTcpHolePunching": false,
                    "lazyP2p": false,
                    "mtu": 1380
                }
            }
        },
        {
            "id": "exit",
            "name": "全局出口",
            "subtitle": "所有流量经出口节点",
            "description": "把默认路由交给网络中的出口节点（需已在出口设备开启“允许作为出口节点”），并填写其虚拟 IP。",
            "icon": "public",
            "patch": {
                "exitNodes": ["10.126.126.1"],
                "enableMagicDns": true,
                "flags": { "enableExitNode": false, "enableIpv6": true }
            }
        },
        {
            "id": "lan",
            "name": "独立直连",
            "subtitle": "不依赖公共节点",
            "description": "仅与手动填写的节点建立连接，适合双方都有公网 IP 或处于同一局域网的场景。",
            "icon": "lan",
            "patch": {
                "networkingMethod": "manual",
                "peers": [],
                "dhcp": true,
                "enableMagicDns": true
            }
        },
        {
            "id": "shared-node",
            "name": "自建共享节点",
            "subtitle": "为其他设备提供汇聚",
            "description": "固定局域网地址并监听 TCP/UDP 11010，可作为家庭或团队的自建公共节点。",
            "icon": "dns",
            "patch": {
                "networkingMethod": "standalone",
                "dhcp": false,
                "ipv4": "10.126.126.1",
                "prefixLen": 24,
                "listeners": ["tcp://0.0.0.0:11010", "udp://0.0.0.0:11010"],
                "enableMagicDns": true
            }
        }
    ])
}

pub fn apply_preset(profile: Value, preset_id: &str) -> Result<Value, String> {
    let presets = preset_list();
    let preset = presets
        .as_array()
        .and_then(|arr| arr.iter().find(|p| p.get("id").and_then(Value::as_str) == Some(preset_id)))
        .ok_or_else(|| format!("未知场景预设: {preset_id}"))?;
    let mut merged = profile.clone();
    if let Some(patch) = preset.get("patch") {
        deep_merge(&mut merged, patch);
    }
    let mut merged = merged;
    migrate_public_servers(&mut merged);
    let parsed: Profile = serde_json::from_value(merged).map_err(|e| format!("配置结构无效: {e}"))?;
    let parsed = normalize_profile(parsed);
    serde_json::to_value(parsed).map_err(|e| e.to_string())
}

pub fn random_value(kind: &str, length: Option<usize>) -> Result<Value, String> {
    match kind {
        "network" => Ok(json!({ "value": gen_network_name() })),
        "secret" => {
            let len = length.unwrap_or(24).clamp(8, 64);
            Ok(json!({ "value": gen_secret(len) }))
        }
        "hostname" => Ok(json!({ "value": gen_hostname() })),
        "ipv4" => {
            let b = random_bytes(2);
            let host = 2 + ((b[0] as u16) % 240) as u8;
            let base = match b[1] % 3 { 0 => "10.126.126", 1 => "10.144.144", _ => "10.10.10" };
            Ok(json!({ "value": format!("{base}.{host}") }))
        }
        "port" => {
            let b = random_bytes(2);
            let port = 20000 + ((u16::from(b[0]) << 8 | u16::from(b[1])) % 30000);
            Ok(json!({ "value": port.to_string() }))
        }
        "keypair" => {
            let (sk, pk) = gen_keypair();
            Ok(json!({ "privateKey": sk, "publicKey": pk }))
        }
        other => Err(format!("不支持的生成类型: {other}")),
    }
}

/// 迁移旧数据：早期版本用单个 `publicServerUrl` 字符串，并会自动预设公共服务器。
/// 为满足“不预设任何服务器节点”，旧字段一律丢弃，公共服务器由用户在新版中自行添加。
fn migrate_public_servers(value: &mut Value) {
    let Some(map) = value.as_object_mut() else { return };
    map.remove("publicServerUrl");
    if !map.contains_key("publicServerUrls") {
        map.insert("publicServerUrls".into(), Value::Array(Vec::new()));
    }
}

pub fn profile_from_value(mut value: Value) -> Result<Profile, String> {
    migrate_public_servers(&mut value);
    let p: Profile = serde_json::from_value(value).map_err(|e| format!("配置结构无效: {e}"))?;
    Ok(normalize_profile(p))
}

pub fn remove_sensitive(profile: &Profile) -> Profile {
    let mut p = profile.clone();
    p.network_secret = String::new();
    p.secure_private_key = String::new();
    p.vpn_portal_private_key = String::new();
    p.managed_credentials.iter_mut().for_each(|c| c.credential_secret.clear());
    p.acl_group_declares.iter_mut().for_each(|d| d.group_secret.clear());
    p
}

pub fn value_without_empty(mut map: Map<String, Value>) -> Value {
    map.retain(|_, v| match v {
        Value::Null => false,
        Value::String(s) => !s.is_empty(),
        Value::Array(a) => !a.is_empty(),
        _ => true,
    });
    Value::Object(map)
}
