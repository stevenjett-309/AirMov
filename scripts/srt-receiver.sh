#!/bin/bash
#
# 在 Mac 上接收手机推来的 SRT 流（Larix Screencaster 等）。
#
# 用法：
#   bash scripts/srt-receiver.sh [端口]                  # 默认 9000，重传缓冲 300ms
#   SRT_LATENCY=600 bash scripts/srt-receiver.sh 9000    # 卡顿时加大缓冲
#
# 手机端（Larix Screencaster）：
#   协议 SRT (Caller)，地址 srt://<这台 Mac 的 IP>:9000，码率 8-12 Mbps
#
# 说明：SRT 的 latency 是接收端的重传缓冲，越大越平滑、延迟越高。
#       手游直播里主播看的是手机屏幕，所以延迟可以放心加大。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${1:-9000}"
LATENCY_MS="${SRT_LATENCY:-300}"
MAC_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo 127.0.0.1)"

export GST_PLUGIN_SYSTEM_PATH_1_0="$ROOT/build/gst-plugins"
export GST_PLUGIN_PATH=""
export GST_REGISTRY="$ROOT/build/gst-registry-srt.bin"
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

echo "SRT 接收器"
echo "  手机端填: srt://${MAC_IP}:${PORT}"
echo "  重传缓冲: ${LATENCY_MS} ms（卡顿时用 SRT_LATENCY=600 再试）"
echo "  Ctrl+C 结束"
echo

exec gst-launch-1.0 -e \
  srtsrc uri="srt://0.0.0.0:${PORT}?mode=listener&latency=${LATENCY_MS}000&rcvbuf=20000000" ! \
  tsdemux name=d \
  d. ! queue ! h264parse ! vtdec ! glimagesink sync=true \
  d. ! queue ! aacparse ! avdec_aac ! audioconvert ! osxaudiosink sync=true
