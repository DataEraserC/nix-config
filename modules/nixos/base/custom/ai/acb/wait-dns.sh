#!/usr/bin/env bash
# acb-wait-dns —— 桥启动前等宿主 DNS 就绪。
#
# rootless podman 的 pasta 只在创建 rootless netns 时读一次宿主
# /etc/resolv.conf；桥若在 NetworkManager / Tailscale 写入 nameserver 之前启动，
# 容器整个生命周期都没有上游 DNS（2026-12-05：开机 3 秒后起 snowluma，
# pasta 报 "Couldn't get any nameserver address"，aardvark-dns 持续
# "Network is unreachable"，QQ 显示网络断开；删容器重建 netns 才恢复）。
#
# 真正能解析才算就绪；超时放行，不让离线开机卡住整条桥。
set -euo pipefail

timeout=${ACB_WAIT_DNS_SECS:-30}
deadline=$((SECONDS + timeout))

while ((SECONDS < deadline)); do
  if getent ahosts example.com >/dev/null 2>&1; then
    exit 0
  fi
  sleep 1
done

echo "acb-wait-dns: no working resolver after ${timeout}s; starting anyway" >&2
exit 0
