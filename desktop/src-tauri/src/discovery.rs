use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};
use std::sync::Arc;
use std::time::Duration;

use socket2::{Domain, Protocol, Socket, Type};
use tokio::net::UdpSocket;

use crate::model::*;
use crate::state::AppState;
use crate::util;

pub const MULTICAST: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 167);
pub const DISCOVERY_PORT: u16 = 53317;

fn build_socket() -> std::io::Result<UdpSocket> {
    let mut last_err = None;
    for port in DISCOVERY_PORT..DISCOVERY_PORT + 3 {
        let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
        socket.set_reuse_address(true)?;
        if let Err(e) = socket.bind(&SocketAddr::from(([0, 0, 0, 0], port)).into()) {
            last_err = Some(e);
            continue;
        }
        let _ = socket.set_multicast_loop_v4(true);
        let _ = socket.join_multicast_v4(&MULTICAST, &Ipv4Addr::UNSPECIFIED);
        for ip in util::local_ips() {
            if let Ok(v4) = ip.parse::<Ipv4Addr>() {
                let _ = socket.join_multicast_v4(&MULTICAST, &v4);
            }
        }
        socket.set_nonblocking(true)?;
        let std_sock: std::net::UdpSocket = socket.into();
        return UdpSocket::from_std(std_sock);
    }
    Err(last_err.unwrap_or_else(|| std::io::Error::new(std::io::ErrorKind::AddrInUse, "udp port busy")))
}

/// 把一段广播报文从**每一张网卡**各发一次。
///
/// Windows 只按默认路由选出口：多网卡（WLAN + 以太网 + VMnet）时广播往往只从
/// 一张网卡发出，手机和电脑不在那张网卡的网段里就永远收不到，表现为「扫描不到设备」。
/// 这里对每个本地地址单独建 socket 并 `IP_MULTICAST_IF`，保证每张网卡都发一份。
pub fn send_multicast_all_interfaces(payload: &[u8]) {
    let target: SocketAddr = SocketAddr::from((MULTICAST, DISCOVERY_PORT));
    for ip in util::local_ips() {
        let Ok(v4) = ip.parse::<Ipv4Addr>() else { continue };
        let Ok(sock) = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP)) else {
            continue;
        };
        let _ = sock.set_reuse_address(true);
        if sock
            .bind(&SocketAddr::from(([0u8, 0, 0, 0], 0)).into())
            .is_err()
        {
            continue;
        }
        let _ = sock.set_multicast_if_v4(&v4);
        let _ = sock.set_multicast_ttl_v4(2);
        let _ = sock.set_multicast_loop_v4(true);
        let _ = sock.send_to(payload, &target.into());
    }
}

pub async fn run(state: Arc<AppState>) {
    let sock = match build_socket() {
        Ok(s) => Arc::new(s),
        Err(e) => {
            eprintln!("[discovery] 组播端口不可用: {e}");
            return;
        }
    };
    let recv_state = state.clone();
    let recv_sock = sock.clone();
    tokio::spawn(async move { recv_loop(recv_state, recv_sock).await });

    let ann_state = state.clone();
    let ann_sock = sock.clone();
    tokio::spawn(async move { announce_loop(ann_state, ann_sock).await });

    tokio::spawn(async move {
        let mut ticks = 0u32;
        let (expired, bytes) = crate::api::cleanup_stale_partials(&state, Duration::from_secs(7 * 24 * 3600)).await;
        if expired > 0 {
            crate::debug_log(&format!("partial gc startup removed={expired} bytes={bytes}"));
        }
        loop {
            tokio::time::sleep(Duration::from_secs(4)).await;
            state.mark_offline(12_000).await;
            ticks = ticks.wrapping_add(1);
            if ticks % 15 == 0 {
                crate::api::cleanup_expired_sessions(&state, Duration::from_secs(30 * 60)).await;
            }
            if ticks % 900 == 0 {
                let (expired, bytes) = crate::api::cleanup_stale_partials(&state, Duration::from_secs(7 * 24 * 3600)).await;
                if expired > 0 {
                    crate::debug_log(&format!("partial gc hourly removed={expired} bytes={bytes}"));
                }
            }
        }
    });
}

async fn recv_loop(state: Arc<AppState>, sock: Arc<UdpSocket>) {
    let mut buf = vec![0u8; 65535];
    loop {
        match sock.recv_from(&mut buf).await {
            Ok((n, src)) => {
                let Ok(mut info) = serde_json::from_slice::<Info>(&buf[..n]) else {
                    continue;
                };
                if info.fingerprint.is_empty() {
                    continue;
                }
                let me = state.info_snapshot().await;
                if info.fingerprint == me.fingerprint {
                    continue;
                }
                if info.port == 0 {
                    info.port = DISCOVERY_PORT;
                }
                let ip = src.ip().to_string();
                let known = { state.devices.read().await.contains_key(&info.fingerprint) };
                let dev = state.upsert_device(&info, &ip, false).await;
                if !known {
                    // Tell the peer about us as well (helps when multicast is one-way).
                    let me2 = me.clone();
                    let dev_reg = dev.clone();
                    tokio::spawn(async move {
                        let _ = crate::client::register(&dev_reg, &me2).await;
                    });
                }
                if !dev.proto_pinned {
                    // 广播里的 protocol 不一定可信（闪电藤写 http、实际只开 HTTPS），
                    // 实探一次 info 把真实协议钉住，避免后面所有请求都连不上
                    let st2 = state.clone();
                    let dev_probe = dev.clone();
                    tokio::spawn(async move {
                        if let Ok((info2, proto)) =
                            crate::client::probe_with_pin(&dev_probe.ip, dev_probe.port, Some(&dev_probe.id)).await
                        {
                            if info2.fingerprint == dev_probe.id {
                                st2.pin_device_protocol(&dev_probe.id, &proto).await;
                            }
                        }
                    });
                }
            }
            Err(_) => tokio::time::sleep(Duration::from_millis(120)).await,
        }
    }
}

async fn announce_loop(state: Arc<AppState>, sock: Arc<UdpSocket>) {
    loop {
        let mut info = state.info_snapshot().await;
        info.announce = Some(true);
        if let Ok(payload) = serde_json::to_vec(&info) {
            let _ = sock
                .send_to(&payload, SocketAddrV4::new(MULTICAST, DISCOVERY_PORT))
                .await;
            // 多网卡兜底：默认出口之外的网卡也发一份
            send_multicast_all_interfaces(&payload);
            for d in state.device_list().await {
                if let Ok(addr) = format!("{}:{}", d.ip, DISCOVERY_PORT).parse::<SocketAddr>() {
                    let _ = sock.send_to(&payload, addr).await;
                }
            }
        }
        tokio::time::sleep(Duration::from_secs(3)).await;
    }
}
