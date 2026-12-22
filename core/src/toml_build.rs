use crate::model::{
    AclChain, DnsZone, FlagsConfig, KERNEL_ABI, Profile, ProxyNetwork, U64_UNLIMITED,
};
use serde_json::{Value, json};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::str::FromStr;

pub const PEER_SCHEMES: &[&str] = &["tcp", "udp", "ws", "wss", "quic", "wg", "faketcp", "derp"];
pub const LISTENER_SCHEMES: &[&str] = &["tcp", "udp", "ws", "wss", "quic", "wg", "faketcp"];
const DNS_TYPES: &[&str] = &[
    "A", "AAAA", "NS", "CNAME", "SOA", "PTR", "HINFO", "MX", "TXT", "SRV", "NAPTR", "CERT",
    "SSHFP", "TLSA", "CSYNC", "SVCB", "HTTPS", "OPENPGPKEY", "CAA", "ANAME",
];

fn esc(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04X}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn arr(items: &[String]) -> String {
    let mut out = String::from("[");
    for (i, item) in items.iter().enumerate() {
        if i > 0 { out.push_str(", "); }
        out.push_str(&esc(item));
    }
    out.push(']');
    out
}

fn push_str_line(out: &mut String, key: &str, value: &str) {
    out.push_str(&format!("{key} = {}\n", esc(value)));
}

fn push_arr_line(out: &mut String, key: &str, value: &[String]) {
    out.push_str(&format!("{key} = {}\n", arr(value)));
}

fn push_opt_arr(out: &mut String, key: &str, value: &[String]) {
    if !value.is_empty() { push_arr_line(out, key, value); }
}

fn is_valid_port(port: u16, allow_zero: bool) -> bool {
    if allow_zero { true } else { port != 0 }
}

pub fn validate_net_uri(uri: &str, allow_empty_host: bool, allow_zero_port: bool) -> Result<(), String> {
    let uri = uri.trim();
    let (scheme, rest) = uri.split_once("://").ok_or_else(|| format!("地址缺少协议前缀: {uri}"))?;
    let scheme = scheme.to_ascii_lowercase();
    if !PEER_SCHEMES.contains(&scheme.as_str()) {
        return Err(format!("不支持的协议 “{scheme}”（可用：tcp/udp/ws/wss/quic/wg/faketcp/derp）"));
    }
    if rest.is_empty() { return Err(format!("地址缺少主机: {uri}")); }
    if scheme == "derp" {
        if rest.contains('/') || rest.contains(' ') { return Err(format!("derp 地址格式无效: {uri}")); }
        return Ok(());
    }
    if rest.contains('?') || rest.contains('#') || rest.contains(' ') || rest.contains('\t') {
        return Err(format!("地址格式无效: {uri}"));
    }
    // WebSocket 类地址允许带路径（例如 wss://example.com:443/ws）；其他协议不允许路径。
    let authority = if let Some((auth, _path)) = rest.split_once('/') {
        if scheme != "ws" && scheme != "wss" {
            return Err(format!("{scheme} 地址不支持路径，请只填 host:port: {uri}"));
        }
        auth
    } else {
        rest
    };
    if authority.is_empty() { return Err(format!("地址缺少主机: {uri}")); }
    let (host, port_str) = if let Some(after) = authority.strip_prefix('[') {
        let end = after.find(']').ok_or_else(|| format!("IPv6 地址缺少 ]: {uri}"))?;
        let host = &after[..end];
        let tail = &after[end + 1..];
        let port_str = tail.strip_prefix(':').ok_or_else(|| format!("地址缺少端口: {uri}"))?;
        (host.to_string(), port_str)
    } else {
        let (host, port_str) = authority.rsplit_once(':').ok_or_else(|| format!("地址缺少端口: {uri}"))?;
        (host.to_string(), port_str)
    };
    if host.is_empty() && !allow_empty_host {
        return Err(format!("地址缺少主机: {uri}"));
    }
    if host.contains(':') && !authority.starts_with('[') {
        return Err(format!("IPv6 地址需要用方括号包裹: {uri}"));
    }
    let port: u32 = port_str.parse().map_err(|_| format!("端口无效: {uri}"))?;
    if port > 65535 || !is_valid_port(port as u16, allow_zero_port) {
        return Err(format!("端口需在 {}1–65535 之间: {uri}", if allow_zero_port { "0–65535（0 表示随机）" } else { "" }));
    }
    Ok(())
}

fn validate_listener(uri: &str, kind: &str) -> Result<(), String> {
    let trimmed = uri.trim();
    let scheme = trimmed.split_once("://").map(|(s, _)| s.to_ascii_lowercase()).unwrap_or_default();
    if !LISTENER_SCHEMES.contains(&scheme.as_str()) {
        return Err(format!("{kind} “{uri}” 协议无效（可用：tcp/udp/ws/wss/quic/wg/faketcp）"));
    }
    validate_net_uri(trimmed, true, true).map_err(|e| format!("{kind}无效：{e}"))
}

pub fn parse_cidr4(s: &str, allow_any: bool) -> Result<(Ipv4Addr, u8), String> {
    let (ip_s, prefix_s) = s.trim().split_once('/').ok_or_else(|| format!("CIDR 缺少前缀长度: {s}"))?;
    let ip = Ipv4Addr::from_str(ip_s).map_err(|_| format!("IPv4 地址无效: {s}"))?;
    let prefix: u8 = prefix_s.parse().map_err(|_| format!("CIDR 前缀无效: {s}"))?;
    if prefix > 32 || (!allow_any && prefix == 0) {
        return Err(format!("CIDR 前缀需在 1–32 之间: {s}"));
    }
    Ok((ip, prefix))
}

pub fn parse_cidr6(s: &str) -> Result<(Ipv6Addr, u8), String> {
    let (ip_s, prefix_s) = s.trim().split_once('/').ok_or_else(|| format!("IPv6 CIDR 缺少前缀长度: {s}"))?;
    let ip = Ipv6Addr::from_str(ip_s).map_err(|_| format!("IPv6 地址无效: {s}"))?;
    let prefix: u8 = prefix_s.parse().map_err(|_| format!("IPv6 前缀无效: {s}"))?;
    if prefix > 128 { return Err(format!("IPv6 前缀需在 0–128 之间: {s}")); }
    Ok((ip, prefix))
}

fn validate_socket(s: &str, label: &str) -> Result<(), String> {
    SocketAddr::from_str(s.trim()).map(|_| ()).map_err(|_| format!("{label}需为  IP:端口（IPv6 用 [地址]:端口），当前为 “{s}”"))
}

fn validate_prefix_list(items: &[String], label: &str, errors: &mut Vec<String>) {
    for item in items {
        if let Err(e) = parse_cidr4(item, false) {
            errors.push(format!("{label}: {e}"));
        }
    }
}

fn validate_bps_limit(value: &str, label: &str, errors: &mut Vec<String>, warnings: &mut Vec<String>) {
    match value.trim().parse::<u64>() {
        Ok(0) => errors.push(format!("{label}不能为 0（不限请选择“不限”）")),
        Ok(_) => {}
        Err(_) => errors.push(format!("{label}必须是非负整数（单位 bit/s）或选择“不限”")),
    }
    if value.trim() == U64_UNLIMITED {
        warnings.push(format!("{label}当前为不限速"));
    }
}

/// 校验 STUN 端点格式（与内核 client.rs 一致：支持 `txt:域名`、`host[:port]`、`[v6][:port]`，端口缺省 3478）。
fn validate_stun_entry(raw: &str) -> Result<(), String> {
    let s = raw.trim();
    if s.is_empty() || s.chars().any(char::is_whitespace) || s.contains('/') || s.contains('@') {
        return Err("请填写 host:port（或 txt:域名），不要带 tcp:// 等协议前缀".into());
    }
    if let Some(domain) = s.strip_prefix("txt:") {
        if domain.is_empty() || domain.contains(':') { return Err("txt: 后应填写有效域名".into()); }
        return Ok(());
    }
    if s.contains("://") {
        return Err("请只填写 host:port，不要带 tcp:// 等协议前缀".into());
    }
    if let Some(rest) = s.strip_prefix('[') {
        let Some(close) = rest.find(']') else { return Err("IPv6 地址缺少 ]".into()); };
        let host = &rest[..close];
        if host.parse::<Ipv6Addr>().is_err() { return Err("IPv6 地址无效".into()); }
        let after = &rest[close + 1..];
        if after.is_empty() { return Ok(()); }
        let Some(port_str) = after.strip_prefix(':') else { return Err("端口格式无效".into()); };
        let port = port_str.parse::<u16>().map_err(|_| "端口需为 1–65535".to_string())?;
        if port == 0 { return Err("端口需为 1–65535".into()); }
        return Ok(());
    }
    if let Some((host, port_str)) = s.rsplit_once(':') {
        if host.is_empty() || host.contains(':') { return Err("IPv6 地址请用 [地址]:端口 格式".into()); }
        let port = port_str.parse::<u16>().map_err(|_| "端口需为 1–65535".to_string())?;
        if port == 0 { return Err("端口需为 1–65535".into()); }
        return Ok(());
    }
    Ok(())
}

pub fn validate_profile(p: &Profile) -> (Vec<String>, Vec<String>) {
    let mut errors = Vec::new();
    let mut warnings = Vec::new();

    if p.name.trim().is_empty() { errors.push("配置名称不能为空".into()); }
    let nn_len = p.network_name.trim().chars().count();
    if nn_len == 0 {
        errors.push("请填写网络名称（3–64 个字符）".into());
    } else if !(3..=64).contains(&nn_len) {
        errors.push("网络名称长度需为 3–64 个字符".into());
    }
    if p.network_name.chars().any(|c| c.is_whitespace()) {
        errors.push("网络名称不能包含空白字符".into());
    }
    match p.auth_mode.as_str() {
        "credential" => {
            if !p.secure_mode {
                errors.push("凭证认证模式必须开启安全模式".into());
            }
        }
        _ => {
            if p.network_secret.trim().is_empty() {
                errors.push("请填写网络密钥（PSK 模式必填）".into());
            } else if p.network_secret.chars().count() < 8 {
                warnings.push("网络密钥少于 8 位，建议使用 16 位以上的强密钥".into());
            }
        }
    }

    match p.networking_method.as_str() {
        "public" => {
            let servers: Vec<_> = p.public_server_urls.iter().map(|x| x.trim()).filter(|x| !x.is_empty()).collect();
            if servers.is_empty() {
                errors.push("公共节点模式至少需要添加一个公共服务器地址（数量不限）".into());
            }
            for (i, uri) in servers.iter().enumerate() {
                if let Err(e) = validate_net_uri(uri, false, false) {
                    errors.push(format!("公共服务器 {} 地址无效：{e}", i + 1));
                }
            }
        }
        "manual" => {
            let peers: Vec<_> = p.peers.iter().filter(|x| !x.uri.trim().is_empty()).collect();
            if peers.is_empty() { errors.push("手动节点模式至少需要一个节点地址".into()); }
            for (i, peer) in peers.iter().enumerate() {
                if let Err(e) = validate_net_uri(&peer.uri, false, false) {
                    errors.push(format!("节点 {} 地址无效：{e}", i + 1));
                }
            }
        }
        "standalone" => {
            warnings.push("独立模式不会主动连接其他节点，仅监听并等待对端接入".into());
        }
        other => errors.push(format!("未知组网方式: {other}")),
    }

    // DERP 校验需与 EasyTier 内核 validate_derp_config / validate_derp_settings 完全一致，
    // 同时覆盖手动 peers 与 publicServerUrls（内核解析前就会失败，不能放进运行时才发现）。
    let active_peer_uris: Vec<&str> = match p.networking_method.as_str() {
        "public" => p.public_server_urls.iter().map(|s| s.trim()).filter(|s| !s.is_empty()).collect(),
        "manual" => p.peers.iter().map(|e| e.uri.trim()).filter(|s| !s.is_empty()).collect(),
        _ => Vec::new(),
    };
    let has_derp = active_peer_uris.iter().any(|u| u.to_ascii_lowercase().starts_with("derp://"));
    if has_derp {
        if !p.secure_mode {
            errors.push("使用 DERP 节点必须开启安全模式".into());
        }
        if p.auth_mode == "credential" {
            errors.push("DERP 节点不支持凭证认证模式，请改用预共享密钥（PSK）".into());
        } else {
            let secret = p.network_secret.trim();
            if secret.len() < 16 {
                errors.push("使用 DERP 节点要求网络密钥至少为 16 个字符（UTF-8 字节）".into());
            } else {
                let mut classes = 0u8;
                for ch in secret.chars() {
                    if ch.is_lowercase() { classes |= 1; }
                    else if ch.is_uppercase() { classes |= 2; }
                    else if ch.is_numeric() { classes |= 4; }
                    else { classes |= 8; }
                }
                if classes.count_ones() < 2 {
                    errors.push("使用 DERP 节点时网络密钥需至少包含小写字母、大写字母、数字、其他字符中的两类".into());
                }
            }
            let lower_name = p.network_name.trim().to_ascii_lowercase();
            if matches!(lower_name.as_str(), "default" | "easytier" | "mesh" | "network" | "test" | "vpn") {
                errors.push("使用 DERP 节点时网络名称不能使用 default / easytier / mesh / network / test / vpn 等通用名称".into());
            }
        }
    }

    for (label, list) in [("STUN 服务器", &p.stun_servers), ("TCP STUN 服务器", &p.tcp_stun_servers), ("IPv6 STUN 服务器", &p.stun_servers_v6)] {
        for s in list {
            if s.trim().is_empty() { continue; }
            if let Err(e) = validate_stun_entry(s) {
                errors.push(format!("{label} “{s}” 无效：{e}"));
            }
        }
    }

    if p.dhcp {
        if !p.dhcp_cidr.trim().is_empty() {
            match parse_cidr4(&p.dhcp_cidr, true) {
                Ok((_, prefix)) if prefix <= 30 => {}
                Ok(_) => errors.push("DHCP 网段前缀需 ≤ 30（至少保留可用主机地址）".into()),
                Err(e) => errors.push(format!("DHCP 网段无效：{e}")),
            }
        }
    } else {
        if p.ipv4.trim().is_empty() {
            errors.push("关闭 DHCP 后必须填写虚拟 IPv4 地址".into());
        } else if Ipv4Addr::from_str(p.ipv4.trim()).is_err() {
            errors.push(format!("虚拟 IPv4 地址无效: {}", p.ipv4));
        }
        if !(1..=32).contains(&p.prefix_len) {
            errors.push("虚拟 IPv4 子网前缀需在 1–32 之间".into());
        }
        if p.ipv4.trim().starts_with("0.") {
            errors.push("虚拟 IPv4 不能以 0 开头".into());
        }
    }
    if p.dhcpv6 && !p.dhcpv6_cidr.trim().is_empty() {
        match parse_cidr6(&p.dhcpv6_cidr) {
            Ok((_, prefix)) if prefix <= 126 => {}
            Ok(_) => errors.push("DHCPv6 网段前缀需 ≤ 126".into()),
            Err(e) => errors.push(format!("DHCPv6 网段无效：{e}")),
        }
    }
    if !p.ipv6_cidr.trim().is_empty() {
        if let Err(e) = parse_cidr6(&p.ipv6_cidr) {
            errors.push(format!("静态 IPv6 地址无效：{e}"));
        }
        if !p.flags.enable_ipv6 {
            warnings.push("已填写 IPv6 地址，但“启用 IPv6”开关处于关闭状态".into());
        }
    }

    for (i, listener) in p.listeners.iter().enumerate() {
        if let Err(e) = validate_listener(listener, "监听器") {
            errors.push(format!("监听器 {}：{e}", i + 1));
        } else if let Some(port) = listener_port(listener) {
            if port > 0 && port < 1024 {
                warnings.push(format!("监听器端口 {port} 低于 1024，Android 普通应用通常无权绑定"));
            }
        }
    }
    if p.listeners.is_empty() {
        warnings.push("未配置监听器，其他节点将无法主动连接本机（仍可主动出站）".into());
    }
    for listener in &p.mapped_listeners {
        if let Err(e) = validate_listener(listener, "公网映射监听器") {
            errors.push(e);
        }
    }

    for node in &p.exit_nodes {
        if IpAddr::from_str(node.trim()).is_err() {
            errors.push(format!("出口节点需填写单个 IP 地址（不含端口）: {node}"));
        }
    }

    for (i, proxy) in p.proxy_networks.iter().enumerate() {
        if proxy.cidr.trim().is_empty() {
            errors.push(format!("代理网络 {} 缺少 CIDR", i + 1));
        } else if let Err(e) = parse_cidr4(&proxy.cidr, false) {
            errors.push(format!("代理网络 {}: {e}", i + 1));
        }
        if !proxy.mapped_cidr.trim().is_empty() {
            if let Err(e) = parse_cidr4(&proxy.mapped_cidr, false) {
                errors.push(format!("代理网络 {} 映射地址: {e}", i + 1));
            }
        }
        for allow in &proxy.allow {
            if !matches!(allow.as_str(), "tcp" | "udp" | "icmp") {
                errors.push(format!("代理网络 {} 的协议需为 tcp/udp/icmp: {allow}", i + 1));
            }
        }
    }

    if p.enable_manual_routes {
        if p.manual_routes.is_empty() {
            warnings.push("已开启手动路由，但路由列表为空".into());
        }
        validate_prefix_list(&p.manual_routes, "手动路由", &mut errors);
        for r in &p.manual_routes {
            if r.trim() == "0.0.0.0/0" && p.exit_nodes.is_empty() {
                warnings.push("手动路由包含 0.0.0.0/0，需要网络中存在出口节点才能访问外网".into());
            }
        }
    }

    if p.socks5_enabled && p.socks5_port < 1024 {
        warnings.push("SOCKS5 端口低于 1024，Android 上可能无法绑定".into());
    }
    for (i, pf) in p.port_forwards.iter().enumerate() {
        if let Err(e) = validate_socket(&pf.bind_addr, "监听地址") {
            errors.push(format!("端口转发 {}: {e}", i + 1));
        }
        if let Err(e) = validate_socket(&pf.dst_addr, "目标地址") {
            errors.push(format!("端口转发 {}: {e}", i + 1));
        }
        if !matches!(pf.proto.as_str(), "tcp" | "udp") {
            errors.push(format!("端口转发 {} 的协议需为 tcp 或 udp", i + 1));
        }
        if let Ok(addr) = SocketAddr::from_str(&pf.bind_addr) {
            if addr.port() < 1024 { warnings.push(format!("端口转发 {} 的监听端口低于 1024，可能无权绑定", i + 1)); }
        }
    }

    if p.vpn_portal_enabled {
        if let Err(e) = validate_socket(&p.vpn_portal_listen, "WireGuard 监听地址") {
            errors.push(format!("VPN 门户: {e}"));
        }
        if p.vpn_portal_clients.is_empty() {
            warnings.push("VPN 门户已开启，但尚未添加 WireGuard 客户端".into());
        }
        let mut names = std::collections::HashSet::new();
        for (i, c) in p.vpn_portal_clients.iter().enumerate() {
            if c.name.trim().is_empty() { errors.push(format!("WireGuard 客户端 {} 缺少名称", i + 1)); }
            if !names.insert(c.name.trim().to_string()) { errors.push(format!("WireGuard 客户端名称重复: {}", c.name)); }
            match parse_cidr4(&c.virtual_ip, false) {
                Ok((_, prefix)) if prefix <= 32 => {}
                Ok(_) => errors.push(format!("WireGuard 客户端 {} 的虚拟地址前缀无效", i + 1)),
                Err(e) => errors.push(format!("WireGuard 客户端 {} 虚拟地址无效：{e}", i + 1)),
            }
        }
    }

    if p.enable_magic_dns {
        if !p.dns_domain.trim().is_empty() && !p.dns_domain.contains('.') {
            warnings.push("Magic DNS 域名建议使用完整域名（如 mesh.test.）".into());
        }
        let mut origins = std::collections::HashSet::new();
        for (i, zone) in p.dns_zones.iter().enumerate() {
            if zone.origin.trim().is_empty() {
                errors.push(format!("DNS 区域 {} 缺少 origin", i + 1));
            } else if !zone.origin.trim().ends_with('.') {
                warnings.push(format!("DNS 区域 origin “{}” 建议以 . 结尾", zone.origin));
            } else if !origins.insert(zone.origin.trim().to_ascii_lowercase()) {
                errors.push(format!("DNS 区域 origin 重复: {}", zone.origin));
            }
            for (j, r) in zone.records.iter().enumerate() {
                if r.name.trim().is_empty() { errors.push(format!("DNS 区域 {} 记录 {} 缺少名称", i + 1, j + 1)); }
                if r.value.trim().is_empty() { errors.push(format!("DNS 区域 {} 记录 {} 缺少值", i + 1, j + 1)); }
                let ty = r.record_type.trim().to_ascii_uppercase();
                if ty.is_empty() || !DNS_TYPES.contains(&ty.as_str()) {
                    errors.push(format!("DNS 区域 {} 记录 {} 类型无效: {}", i + 1, j + 1, r.record_type));
                } else {
                    let val = r.value.trim();
                    if ty == "A" && !val.is_empty() && Ipv4Addr::from_str(val).is_err() {
                        errors.push(format!("DNS 区域 {} 记录 {}（A）的值必须是合法 IPv4 地址: {}", i + 1, j + 1, val));
                    }
                    if ty == "AAAA" && !val.is_empty() && Ipv6Addr::from_str(val).is_err() {
                        errors.push(format!("DNS 区域 {} 记录 {}（AAAA）的值必须是合法 IPv6 地址: {}", i + 1, j + 1, val));
                    }
                    if matches!(ty.as_str(), "CNAME" | "NS" | "ANAME" | "PTR") && val.chars().any(char::is_whitespace) {
                        errors.push(format!("DNS 区域 {} 记录 {}（{ty}）的目标域名不能包含空白字符", i + 1, j + 1));
                    }
                }
            }
        }
    }

    for (i, c) in p.managed_credentials.iter().enumerate() {
        if c.credential_id.trim().is_empty() || c.credential_secret.trim().is_empty() {
            errors.push(format!("凭证 {} 需要同时填写 ID 与密钥", i + 1));
        }
        for cidr in &c.allowed_proxy_cidrs {
            if let Err(e) = parse_cidr4(cidr, false) {
                errors.push(format!("凭证 {} 的允许代理网段无效：{e}", i + 1));
            }
        }
    }

    if p.acl_enabled {
        if p.acl_chains.is_empty() && p.acl_group_declares.is_empty() && p.acl_group_members.is_empty() {
            warnings.push("ACL 已开启但没有任何链或分组规则".into());
        }
        for (i, chain) in p.acl_chains.iter().enumerate() {
            if chain.name.trim().is_empty() { errors.push(format!("ACL 链 {} 缺少名称", i + 1)); }
            if !(1..=3).contains(&chain.chain_type) {
                errors.push(format!("ACL 链 {} 类型需为 Inbound/Outbound/Forward", i + 1));
            }
            if ![0, 1, 2].contains(&chain.default_action) {
                errors.push(format!("ACL 链 {} 默认动作无效", i + 1));
            }
            for (j, rule) in chain.rules.iter().enumerate() {
                if rule.name.trim().is_empty() { errors.push(format!("ACL 链 {} 规则 {} 缺少名称", i + 1, j + 1)); }
                if !(1..=5).contains(&rule.protocol) {
                    errors.push(format!("ACL 链 {} 规则 {} 协议无效（1 TCP / 2 UDP / 3 ICMP / 4 ICMPv6 / 5 Any）", i + 1, j + 1));
                }
                if ![0, 1, 2].contains(&rule.action) {
                    errors.push(format!("ACL 链 {} 规则 {} 动作无效", i + 1, j + 1));
                }
                for port in rule.ports.iter().chain(rule.source_ports.iter()) {
                    let p = port.trim();
                    let ok = p.contains(':') && p.split_once(':').map(|(a, b)| {
                        a.parse::<u16>().is_ok() && b.parse::<u16>().is_ok()
                    }).unwrap_or(false) || p.parse::<u16>().is_ok();
                    if !ok { errors.push(format!("ACL 规则“{}”端口格式无效: {port}（使用 80 或 8000:9000）", rule.name)); }
                }
                for cidr in rule.source_ips.iter().chain(rule.destination_ips.iter()) {
                    if let Err(e) = parse_cidr4(cidr, true) {
                        if parse_cidr6(cidr).is_err() {
                            errors.push(format!("ACL 规则“{}”IP/CIDR 无效: {e}", rule.name));
                        }
                    }
                }
            }
        }
    }

    let f = &p.flags;
    if !matches!(f.default_protocol.as_str(), "tcp" | "udp" | "ws" | "wss" | "quic" | "wg" | "faketcp") {
        errors.push("默认传输协议无效（tcp/udp/ws/wss/quic/wg/faketcp）".into());
    }
    if f.mtu < 576 || f.mtu > 9000 {
        errors.push("MTU 需在 576–9000 之间".into());
    } else if f.mtu < 1200 && !f.no_tun {
        warnings.push("MTU 低于 1200 可能导致部分网络不可用".into());
    }
    if f.dev_name.chars().any(|c| c.is_whitespace() || c == '/') || f.dev_name.len() > 15 {
        errors.push("虚拟网卡名称需为不超过 15 个字符的字母数字（可留空）".into());
    }
    if !(1..=64).contains(&f.multi_thread_count) {
        errors.push("工作线程数需在 1–64 之间".into());
    }
    if !matches!(f.encryption_algorithm.as_str(), "xor" | "aes-gcm" | "aes-256-gcm" | "chacha20") {
        errors.push("加密算法需为 xor / aes-gcm / aes-256-gcm / chacha20".into());
    }
    if !matches!(f.data_compress_algo.as_str(), "None" | "Zstd" | "Lzo") {
        errors.push("压缩算法需为 None / Zstd / Lzo".into());
    }
    validate_bps_limit(&f.foreign_relay_bps_limit, "外部网络中继限速", &mut errors, &mut warnings);
    validate_bps_limit(&f.instance_recv_bps_limit, "实例接收限速", &mut errors, &mut warnings);
    if f.relay_network_whitelist.trim().is_empty() {
        errors.push("中继网络白名单不能为空（全部允许请填 *）".into());
    }
    if f.enable_exit_node && p.exit_nodes.iter().any(|n| n == "0.0.0.0") {
        warnings.push("本机同时作为出口节点并指向出口节点，可能形成回环".into());
    }
    if f.no_tun && !p.socks5_enabled {
        warnings.push("已开启“禁用 TUN”，本机将不会通过系统 VPN 转发流量".into());
    }

    (errors, warnings)
}

fn listener_port(uri: &str) -> Option<u16> {
    let rest = uri.split_once("://").map(|(_, r)| r)?;
    let port = if let Some(after) = rest.strip_prefix('[') {
        let end = after.find(']')?;
        after.get(end + 2..)?
    } else {
        rest.rsplit_once(':')?.1
    };
    port.parse().ok()
}

fn normalize_fqdn(s: &str) -> String {
    let t = s.trim();
    if t.is_empty() || t.ends_with('.') { t.to_string() } else { format!("{t}.") }
}

fn acl_chain_needs_rules(chain: &AclChain) -> bool { !chain.rules.is_empty() }

fn write_flags(out: &mut String, f: &FlagsConfig, accept_dns: bool) {
    out.push_str("\n[flags]\n");
    push_str_line(out, "default_protocol", &f.default_protocol);
    if !f.dev_name.is_empty() { push_str_line(out, "dev_name", &f.dev_name); }
    out.push_str(&format!("enable_encryption = {}\n", f.enable_encryption));
    out.push_str(&format!("enable_ipv6 = {}\n", f.enable_ipv6));
    out.push_str(&format!("mtu = {}\n", f.mtu));
    out.push_str(&format!("latency_first = {}\n", f.latency_first));
    out.push_str(&format!("enable_exit_node = {}\n", f.enable_exit_node));
    out.push_str(&format!("no_tun = {}\n", f.no_tun));
    out.push_str(&format!("use_smoltcp = {}\n", f.use_smoltcp));
    push_str_line(out, "relay_network_whitelist", &f.relay_network_whitelist);
    out.push_str(&format!("disable_p2p = {}\n", f.disable_p2p));
    out.push_str(&format!("relay_all_peer_rpc = {}\n", f.relay_all_peer_rpc));
    out.push_str(&format!("disable_udp_hole_punching = {}\n", f.disable_udp_hole_punching));
    out.push_str(&format!("multi_thread = {}\n", f.multi_thread));
    push_str_line(out, "data_compress_algo", &f.data_compress_algo);
    out.push_str(&format!("bind_device = {}\n", f.bind_device));
    out.push_str(&format!("enable_kcp_proxy = {}\n", f.enable_kcp_proxy));
    out.push_str(&format!("disable_kcp_input = {}\n", f.disable_kcp_input));
    out.push_str(&format!("disable_relay_kcp = {}\n", f.disable_relay_kcp));
    out.push_str(&format!("proxy_forward_by_system = {}\n", f.proxy_forward_by_system));
    out.push_str(&format!("accept_dns = {}\n", accept_dns));
    out.push_str(&format!("private_mode = {}\n", f.private_mode));
    out.push_str(&format!("enable_quic_proxy = {}\n", f.enable_quic_proxy));
    out.push_str(&format!("disable_quic_input = {}\n", f.disable_quic_input));
    out.push_str(&format!("disable_relay_quic = {}\n", f.disable_relay_quic));
    push_str_line(out, "foreign_relay_bps_limit", &f.foreign_relay_bps_limit);
    out.push_str(&format!("multi_thread_count = {}\n", f.multi_thread_count));
    out.push_str(&format!("enable_relay_foreign_network_kcp = {}\n", f.enable_relay_foreign_network_kcp));
    out.push_str(&format!("enable_relay_foreign_network_quic = {}\n", f.enable_relay_foreign_network_quic));
    push_str_line(out, "encryption_algorithm", &f.encryption_algorithm);
    out.push_str(&format!("disable_sym_hole_punching = {}\n", f.disable_sym_hole_punching));
    out.push_str(&format!("p2p_only = {}\n", f.p2p_only));
    out.push_str(&format!("disable_tcp_hole_punching = {}\n", f.disable_tcp_hole_punching));
    out.push_str(&format!("lazy_p2p = {}\n", f.lazy_p2p));
    out.push_str(&format!("need_p2p = {}\n", f.need_p2p));
    push_str_line(out, "instance_recv_bps_limit", &f.instance_recv_bps_limit);
    out.push_str(&format!("disable_upnp = {}\n", f.disable_upnp));
    out.push_str(&format!("disable_relay_data = {}\n", f.disable_relay_data));
    out.push_str(&format!("enable_udp_broadcast_relay = {}\n", f.enable_udp_broadcast_relay));
    if let Some(mark) = f.socket_mark {
        out.push_str(&format!("socket_mark = {mark}\n"));
    }
    out.push_str(&format!("prefer_peer_relay = {}\n", f.prefer_peer_relay));
    out.push_str(&format!("enable_udp_fec = {}\n", f.enable_udp_fec));
    out.push_str(&format!("enable_udp_fec_kcp = {}\n", f.enable_udp_fec_kcp));
    out.push_str(&format!("enable_udp_fec_quic = {}\n", f.enable_udp_fec_quic));
}

fn write_dns_zone(out: &mut String, zone: &DnsZone) {
    out.push_str("\n[[dns.zone]]\n");
    push_str_line(out, "origin", &normalize_fqdn(&zone.origin));
    if zone.ttl > 0 { out.push_str(&format!("ttl = {}\n", zone.ttl)); }
    if !zone.records.is_empty() {
        out.push_str("records = [");
        for (i, r) in zone.records.iter().enumerate() {
            if i > 0 { out.push_str(", "); }
            out.push_str(&format!(
                "{{ name = {}, type = {}, value = {}",
                esc(r.name.trim()),
                esc(&r.record_type.trim().to_ascii_uppercase()),
                esc(r.value.trim())
            ));
            if r.ttl > 0 { out.push_str(&format!(", ttl = {}", r.ttl)); }
            out.push_str(" }");
        }
        out.push_str("]\n");
    }
}

fn write_proxy_network(out: &mut String, p: &ProxyNetwork) {
    out.push_str("\n[[proxy_network]]\n");
    push_str_line(out, "cidr", p.cidr.trim());
    if !p.mapped_cidr.trim().is_empty() { push_str_line(out, "mapped_cidr", p.mapped_cidr.trim()); }
    if !p.allow.is_empty() { push_arr_line(out, "allow", &p.allow); }
}

fn write_acl(out: &mut String, p: &Profile) {
    out.push_str("\n[acl]\n");
    if p.acl_chains.is_empty() && p.acl_group_declares.is_empty() && p.acl_group_members.is_empty() {
        out.push_str("[acl.acl_v1]\n");
        return;
    }
    for chain in &p.acl_chains {
        out.push_str("\n[[acl.acl_v1.chains]]\n");
        push_str_line(out, "name", chain.name.trim());
        out.push_str(&format!("chain_type = {}\n", chain.chain_type));
        if !chain.description.trim().is_empty() { push_str_line(out, "description", chain.description.trim()); }
        out.push_str(&format!("enabled = {}\n", chain.enabled));
        out.push_str(&format!("default_action = {}\n", chain.default_action));
        if acl_chain_needs_rules(chain) {
            for rule in &chain.rules {
                out.push_str("\n[[acl.acl_v1.chains.rules]]\n");
                push_str_line(out, "name", rule.name.trim());
                if !rule.description.trim().is_empty() { push_str_line(out, "description", rule.description.trim()); }
                out.push_str(&format!("priority = {}\n", rule.priority));
                out.push_str(&format!("enabled = {}\n", rule.enabled));
                out.push_str(&format!("protocol = {}\n", rule.protocol));
                push_opt_arr(out, "ports", &rule.ports);
                push_opt_arr(out, "source_ips", &rule.source_ips);
                push_opt_arr(out, "destination_ips", &rule.destination_ips);
                push_opt_arr(out, "source_ports", &rule.source_ports);
                out.push_str(&format!("action = {}\n", rule.action));
                if rule.rate_limit > 0 { out.push_str(&format!("rate_limit = {}\n", rule.rate_limit)); }
                if rule.burst_limit > 0 { out.push_str(&format!("burst_limit = {}\n", rule.burst_limit)); }
                if rule.stateful { out.push_str("stateful = true\n"); }
                push_opt_arr(out, "source_groups", &rule.source_groups);
                push_opt_arr(out, "destination_groups", &rule.destination_groups);
            }
        }
    }
    if !p.acl_group_declares.is_empty() || !p.acl_group_members.is_empty() {
        out.push_str("\n[acl.acl_v1.group]\n");
        if !p.acl_group_members.is_empty() { push_arr_line(out, "members", &p.acl_group_members); }
        for d in &p.acl_group_declares {
            out.push_str("\n[[acl.acl_v1.group.declares]]\n");
            push_str_line(out, "group_name", d.group_name.trim());
            push_str_line(out, "group_secret", &d.group_secret);
        }
    }
}

pub fn build_toml(profile: &Profile) -> Result<String, Vec<String>> {
    let (errors, _) = validate_profile(profile);
    if !errors.is_empty() {
        return Err(errors);
    }
    let mut out = String::new();
    push_str_line(&mut out, "instance_name", &profile.instance_name);
    push_str_line(&mut out, "instance_id", &profile.id);
    push_str_line(&mut out, "hostname", &profile.hostname);

    if profile.dhcp {
        if profile.dhcp_cidr.trim().is_empty() {
            out.push_str("dhcp = true\n");
        } else {
            push_str_line(&mut out, "dhcp", profile.dhcp_cidr.trim());
        }
    } else {
        out.push_str("dhcp = false\n");
        push_str_line(&mut out, "ipv4", &format!("{}/{}", profile.ipv4.trim(), profile.prefix_len));
    }
    if profile.dhcpv6 {
        if profile.dhcpv6_cidr.trim().is_empty() {
            out.push_str("dhcpv6 = true\n");
        } else {
            push_str_line(&mut out, "dhcpv6", profile.dhcpv6_cidr.trim());
        }
    } else {
        out.push_str("dhcpv6 = false\n");
    }
    if !profile.ipv6_cidr.trim().is_empty() {
        push_str_line(&mut out, "ipv6", profile.ipv6_cidr.trim());
    }
    push_opt_arr(&mut out, "listeners", &profile.listeners);
    push_opt_arr(&mut out, "mapped_listeners", &profile.mapped_listeners);
    push_opt_arr(&mut out, "exit_nodes", &profile.exit_nodes);
    if profile.enable_manual_routes {
        push_opt_arr(&mut out, "routes", &profile.manual_routes);
    }
    if profile.socks5_enabled {
        push_str_line(&mut out, "socks5_proxy", &format!("socks5://127.0.0.1:{}", profile.socks5_port));
    }
    push_opt_arr(&mut out, "tcp_whitelist", &profile.tcp_whitelist);
    push_opt_arr(&mut out, "udp_whitelist", &profile.udp_whitelist);
    push_opt_arr(&mut out, "stun_servers", &profile.stun_servers);
    push_opt_arr(&mut out, "tcp_stun_servers", &profile.tcp_stun_servers);
    push_opt_arr(&mut out, "stun_servers_v6", &profile.stun_servers_v6);

    out.push_str("\n[network_identity]\n");
    push_str_line(&mut out, "network_name", &profile.network_name);
    if profile.auth_mode != "credential" {
        push_str_line(&mut out, "network_secret", &profile.network_secret);
    }

    // 对端节点
    match profile.networking_method.as_str() {
        "public" => {
            // 公共服务器本质上是用于节点发现的对端，可填写任意数量，逐个输出 [[peer]]。
            for uri in profile.public_server_urls.iter().map(|x| x.trim()).filter(|x| !x.is_empty()) {
                out.push_str("\n[[peer]]\n");
                push_str_line(&mut out, "uri", uri);
            }
        }
        "manual" => {
            for peer in profile.peers.iter().filter(|x| !x.uri.trim().is_empty()) {
                out.push_str("\n[[peer]]\n");
                push_str_line(&mut out, "uri", peer.uri.trim());
                if !peer.public_key.trim().is_empty() {
                    push_str_line(&mut out, "peer_public_key", peer.public_key.trim());
                }
            }
        }
        _ => {}
    }

    for proxy in &profile.proxy_networks {
        write_proxy_network(&mut out, proxy);
    }

    write_flags(&mut out, &profile.flags, profile.enable_magic_dns);

    if profile.secure_mode {
        out.push_str("\n[secure_mode]\n");
        out.push_str("enabled = true\n");
        push_str_line(&mut out, "local_private_key", &profile.secure_private_key);
        push_str_line(&mut out, "local_public_key", &profile.secure_public_key);
    }

    if profile.vpn_portal_enabled {
        out.push_str("\n[vpn_portal_config]\n");
        out.push_str("enabled = true\n");
        push_str_line(&mut out, "wireguard_listen", &profile.vpn_portal_listen);
        if !profile.vpn_portal_private_key.trim().is_empty() {
            push_str_line(&mut out, "wireguard_private_key", &profile.vpn_portal_private_key);
        }
        for client in &profile.vpn_portal_clients {
            out.push_str("\n[[vpn_portal_config.clients]]\n");
            push_str_line(&mut out, "name", client.name.trim());
            push_str_line(&mut out, "virtual_ip", client.virtual_ip.trim());
            push_opt_arr(&mut out, "groups", &client.groups);
        }
    }

    for pf in &profile.port_forwards {
        out.push_str("\n[[port_forward]]\n");
        push_str_line(&mut out, "bind_addr", &pf.bind_addr);
        push_str_line(&mut out, "dst_addr", &pf.dst_addr);
        push_str_line(&mut out, "proto", &pf.proto);
        if !pf.comment.trim().is_empty() { push_str_line(&mut out, "comment", pf.comment.trim()); }
    }

    if profile.enable_magic_dns && (!profile.dns_domain.trim().is_empty() || !profile.dns_zones.is_empty()) {
        out.push_str("\n[dns]\n");
        if !profile.dns_domain.trim().is_empty() {
            push_str_line(&mut out, "domain", &normalize_fqdn(&profile.dns_domain));
        }
        for zone in &profile.dns_zones {
            write_dns_zone(&mut out, zone);
        }
    }

    for cred in &profile.managed_credentials {
        out.push_str("\n[[managed_credentials]]\n");
        push_str_line(&mut out, "credential_id", cred.credential_id.trim());
        push_str_line(&mut out, "credential_secret", &cred.credential_secret);
        push_opt_arr(&mut out, "groups", &cred.groups);
        out.push_str(&format!("allow_relay = {}\n", cred.allow_relay));
        push_opt_arr(&mut out, "allowed_proxy_cidrs", &cred.allowed_proxy_cidrs);
        out.push_str(&format!("expiry_unix = {}\n", cred.expiry_unix));
        out.push_str(&format!("reusable = {}\n", cred.reusable));
    }

    if profile.acl_enabled {
        write_acl(&mut out, profile);
    }

    Ok(out)
}

pub fn redact_toml(toml: &str) -> String {
    let mut out = Vec::new();
    for line in toml.lines() {
        let trimmed = line.trim_start();
        let key = trimmed.split('=').next().unwrap_or("").trim();
        let sensitive = matches!(
            key,
            "network_secret" | "local_private_key" | "wireguard_private_key" | "credential_secret" | "group_secret" | "peer_public_key"
        );
        if sensitive {
            let indent = &line[..line.len() - trimmed.len()];
            out.push(format!("{indent}{key} = \"••••••••\""));
        } else {
            out.push(line.to_string());
        }
    }
    out.join("\n")
}

pub fn config_validate_result(value: Value) -> Result<Value, String> {
    let profile = crate::model::profile_from_value(value)?;
    let (errors, warnings) = validate_profile(&profile);
    let toml = if errors.is_empty() { build_toml(&profile).ok() } else { None };
    Ok(json!({
        "ok": errors.is_empty(),
        "errors": errors,
        "warnings": warnings,
        "profile": profile,
        "toml": toml,
        "kernelAbi": KERNEL_ABI
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::*;

    #[test]
    fn default_profile_requires_manual_identity() {
        let p = Profile::default();
        assert!(p.network_name.is_empty(), "网络名称默认应为空，等待用户手动填写");
        assert!(p.network_secret.is_empty(), "网络密钥默认应为空，等待用户手动填写");
        let (errors, _) = validate_profile(&p);
        assert!(errors.iter().any(|e| e.contains("请填写网络名称")), "{errors:?}");
        assert!(errors.iter().any(|e| e.contains("请填写网络密钥")), "{errors:?}");
    }

    #[test]
    fn default_profile_builds_valid_toml() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        let (errors, _) = validate_profile(&p);
        assert!(errors.is_empty(), "{errors:?}");
        let toml = build_toml(&p).unwrap();
        assert!(toml.contains("instance_name = \"tierpulse-"));
        assert!(toml.contains("[network_identity]"));
        assert!(toml.contains("network_name = \"demo-mesh\""));
        assert!(toml.contains("[[peer]]"));
        assert!(toml.contains("uri = \"tcp://public.example:11010\""));
        assert!(toml.contains("[flags]"));
        assert!(toml.contains("accept_dns = true"));
        assert!(toml.contains("mtu = 1380"));
        assert!(!toml.contains("[acl]"));
    }

    #[test]
    fn credential_mode_omits_secret_and_includes_secure_mode() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.auth_mode = "credential".into();
        p.network_secret.clear();
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        p.secure_mode = true;
        p = normalize_profile(p);
        assert!(!p.secure_private_key.is_empty());
        let toml = build_toml(&p).unwrap();
        assert!(!toml.contains("network_secret"));
        assert!(toml.contains("[secure_mode]"));
        assert!(toml.contains("local_private_key ="));
        assert!(toml.contains("local_public_key ="));
    }

    #[test]
    fn manual_dhcp_false_emits_ipv4() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        p.dhcp = false;
        p.ipv4 = "10.126.126.8".into();
        p.prefix_len = 24;
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        let toml = build_toml(&p).unwrap();
        assert!(toml.contains("dhcp = false"));
        assert!(toml.contains("ipv4 = \"10.126.126.8/24\""));
    }

    #[test]
    fn rejects_invalid_values() {
        let mut p = Profile::default();
        p.network_name = "ab".into();
        p.public_server_urls = vec!["http://bad".into()];
        p.flags.mtu = 100;
        p.flags.encryption_algorithm = "des".into();
        let (errors, _) = validate_profile(&p);
        assert!(errors.iter().any(|e| e.contains("网络名称")));
        assert!(errors.iter().any(|e| e.contains("公共服务器")));
        assert!(errors.iter().any(|e| e.contains("MTU")));
        assert!(errors.iter().any(|e| e.contains("加密算法")));
    }

    #[test]
    fn advanced_sections_render() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        p.enable_manual_routes = true;
        p.manual_routes = vec!["192.168.10.0/24".into()];
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        p.proxy_networks = vec![ProxyNetwork { cidr: "10.147.223.0/24".into(), mapped_cidr: "10.1.1.0/24".into(), allow: vec!["tcp".into(), "icmp".into()] }];
        p.socks5_enabled = true;
        p.port_forwards = vec![PortForward { bind_addr: "0.0.0.0:8080".into(), dst_addr: "10.126.126.2:80".into(), proto: "tcp".into(), comment: "web".into() }];
        p.vpn_portal_enabled = true;
        p.vpn_portal_clients = vec![VpnPortalClient { name: "alice".into(), virtual_ip: "10.144.144.10/24".into(), groups: vec!["staff".into()] }];
        p.enable_magic_dns = true;
        p.dns_domain = "mesh.test".into();
        p.dns_zones = vec![DnsZone { origin: "example.test".into(), ttl: 60, records: vec![DnsRecord { name: "nas".into(), record_type: "A".into(), value: "10.0.0.8".into(), ttl: 0 }] }];
        p.managed_credentials = vec![ManagedCredential { credential_id: "alice".into(), credential_secret: "sec".into(), groups: vec!["staff".into()], allow_relay: true, allowed_proxy_cidrs: vec!["192.168.0.0/16".into()], expiry_unix: 0, reusable: true }];
        p.acl_enabled = true;
        p.acl_chains = vec![AclChain { name: "inbound".into(), chain_type: 1, description: String::new(), enabled: true, default_action: 2, rules: vec![AclRule { name: "allow-admin".into(), priority: 1000, enabled: true, protocol: 1, ports: vec!["22".into()], source_ips: vec!["10.126.126.2/32".into()], action: 1, ..Default::default() }] }];
        p.acl_group_declares = vec![GroupDeclare { group_name: "admin".into(), group_secret: "pw".into() }];
        let (errors, _) = validate_profile(&p);
        assert!(errors.is_empty(), "{errors:?}");
        let toml = build_toml(&p).unwrap();
        assert!(toml.contains("[[proxy_network]]"));
        assert!(toml.contains("socks5_proxy = \"socks5://127.0.0.1:1080\""));
        assert!(toml.contains("[[port_forward]]"));
        assert!(toml.contains("[[vpn_portal_config.clients]]"));
        assert!(toml.contains("[[dns.zone]]"));
        assert!(toml.contains("records = [{ name = \"nas\", type = \"A\", value = \"10.0.0.8\" }]"));
        assert!(toml.contains("[[managed_credentials]]"));
        assert!(toml.contains("[[acl.acl_v1.chains]]"));
        assert!(toml.contains("[[acl.acl_v1.chains.rules]]"));
        assert!(toml.contains("[[acl.acl_v1.group.declares]]"));
        let red = redact_toml(&toml);
        assert!(!red.contains("credential_secret = \"sec\""));
        assert!(red.contains("credential_secret = \"••••••••\""));
    }

    #[test]
    fn public_mode_supports_unlimited_servers_and_requires_one() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        assert!(p.public_server_urls.is_empty(), "默认配置不应预设官方公共服务器");
        let (errors, _) = validate_profile(&p);
        assert!(errors.iter().any(|e| e.contains("至少需要添加一个公共服务器")), "{errors:?}");

        p.public_server_urls = vec![
            "tcp://a.example:11010".into(),
            "udp://b.example:11010".into(),
            " wss://c.example:443 ".into(),
            "tcp://a.example:11010".into(),
            "".into(),
        ];
        let p = normalize_profile(p);
        assert_eq!(p.public_server_urls, vec![
            "tcp://a.example:11010".to_string(),
            "udp://b.example:11010".to_string(),
            "wss://c.example:443".to_string(),
        ]);
        let (errors, _) = validate_profile(&p);
        assert!(errors.is_empty(), "{errors:?}");
        let toml = build_toml(&p).unwrap();
        assert_eq!(toml.matches("[[peer]]").count(), 3);
        assert!(toml.contains("uri = \"tcp://a.example:11010\""));
        assert!(toml.contains("uri = \"udp://b.example:11010\""));
        assert!(toml.contains("uri = \"wss://c.example:443\""));
    }

    #[test]
    fn legacy_public_server_field_is_dropped_without_preset() {
        let mut old = serde_json::to_value(Profile::default()).unwrap();
        old.as_object_mut().unwrap().remove("publicServerUrls");
        old.as_object_mut().unwrap().insert("publicServerUrl".into(), serde_json::json!("tcp://legacy.example:11010"));
        let p = super::super::model::profile_from_value(old).unwrap();
        assert!(p.public_server_urls.is_empty(), "旧版单地址字段不应迁移为预设服务器");
    }

    #[test]
    fn ws_and_wss_allow_path_but_other_schemes_do_not() {
        assert!(validate_net_uri("wss://example.com:443/ws", false, false).is_ok());
        assert!(validate_net_uri("ws://example.com:80/websocket", false, false).is_ok());
        assert!(validate_net_uri("wss://example.com:443/ws?token=abc", false, false).is_err());
        assert!(validate_net_uri("tcp://example.com:11010/ws", false, false).is_err());
        assert!(validate_net_uri("wss://example.com/ws", false, false).is_err(), "缺少端口应报错");
    }

    #[test]
    fn socks5_binds_loopback_only() {
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        p.socks5_enabled = true;
        p.socks5_port = 1080;
        let toml = build_toml(&p).unwrap();
        assert!(toml.contains("socks5_proxy = \"socks5://127.0.0.1:1080\""), "{toml}");
        assert!(!toml.contains("0.0.0.0:1080"));
    }

    #[test]
    fn derp_rules_match_kernel_across_peers_and_public_servers() {
        // 公共服务器里的 derp 也会被内核识别为 DERP 节点并强制校验密钥与 secure_mode
        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "short123".into();
        p.public_server_urls = vec!["derp://derp.example.com:11010".into()];
        let pn = normalize_profile(p);
        assert!(pn.secure_mode, "公共服务器中的 DERP 也应自动开启 secure_mode");
        let (errors, _) = validate_profile(&pn);
        assert!(errors.iter().any(|e| e.contains("至少为 16 个字符")), "{errors:?}");
        assert!(build_toml(&pn).is_err());

        let mut ok_p = pn.clone();
        ok_p.network_secret = "StrongSecret2026".into();
        let (ok_errors, _) = validate_profile(&ok_p);
        assert!(ok_errors.is_empty(), "{ok_errors:?}");

        // 单一字符类别（纯数字）不满足内核的至少两类字符要求
        let mut single_class = ok_p.clone();
        single_class.network_secret = "1234567890123456".into();
        assert!(!validate_profile(&single_class).0.is_empty());

        // 凭证认证模式与 DERP 不兼容
        let mut cred = Profile::default();
        cred.network_name = "demo-mesh".into();
        cred.networking_method = "manual".into();
        cred.peers = vec![PeerEntry { uri: "derp://derp.example.com:11010".into(), public_key: String::new() }];
        cred.auth_mode = "credential".into();
        cred.secure_mode = true;
        let cred_n = normalize_profile(cred);
        let (cerr, _) = validate_profile(&cred_n);
        assert!(cerr.iter().any(|e| e.contains("凭证认证")), "{cerr:?}");
        assert!(build_toml(&cred_n).is_err());

        // 过于通用的网络名称会被内核拒绝
        let mut common = ok_p.clone();
        common.network_name = "default".into();
        assert!(validate_profile(&common).0.iter().any(|e| e.contains("通用名称")));
    }

    #[test]
    fn stun_and_dns_values_are_validated_before_connect() {
        assert!(validate_stun_entry("stun.example.org:3478").is_ok());
        assert!(validate_stun_entry("stun.example.org").is_ok());
        assert!(validate_stun_entry("[2001:4860::1]:3478").is_ok());
        assert!(validate_stun_entry("txt:stun.example.org").is_ok());
        assert!(validate_stun_entry("tcp://stun.example.org:3478").is_err());
        assert!(validate_stun_entry("stun.example.org:abc").is_err());
        assert!(validate_stun_entry("stun.example.org:0").is_err());

        let mut p = Profile::default();
        p.network_name = "demo-mesh".into();
        p.network_secret = "demo-secret-1234".into();
        p.public_server_urls = vec!["tcp://public.example:11010".into()];
        p.tcp_stun_servers = vec!["tcp://stun.example.org:3478".into()];
        p.enable_magic_dns = true;
        p.dns_domain = "internal.example".into();
        p.dns_zones = vec![DnsZone {
            origin: "internal.example.".into(),
            ttl: 60,
            records: vec![crate::model::DnsRecord { name: "nas".into(), record_type: "A".into(), value: "not-an-ip".into(), ttl: 0 }],
        }];
        let (errors, _) = validate_profile(&p);
        assert!(errors.iter().any(|e| e.contains("TCP STUN")), "{errors:?}");
        assert!(errors.iter().any(|e| e.contains("合法 IPv4")), "{errors:?}");
        assert!(build_toml(&p).is_err());

        p.tcp_stun_servers = vec!["stun.example.org:3478".into()];
        p.dns_zones[0].records[0].value = "10.126.126.10".into();
        assert!(validate_profile(&p).0.is_empty(), "{:?}", validate_profile(&p).0);
    }
}
