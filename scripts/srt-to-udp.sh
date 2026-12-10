#!/bin/bash
#
# 把手机推来的 SRT 流转成本机 UDP 的 MPEG-TS，交给 OBS「媒体源」播放。
#
# 用法：
#   bash scripts/srt-to-udp.sh [SRT端口] [UDP端口]     # 默认 9000 / 5000
#
# OBS 媒体源填：udp://127.0.0.1:5000?fifo_size=1000000&overrun_nonfatal=1
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRT_PORT="${1:-9000}"
UDP_PORT="${2:-5000}"
LATENCY_MS="${SRT_LATENCY:-300}"
MAC_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo 127.0.0.1)"

export GST_PLUGIN_SYSTEM_PATH_1_0="$ROOT/build/gst-plugins"
export GST_PLUGIN_PATH=""
export GST_REGISTRY="$ROOT/build/gst-registry-srt.bin"
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

echo "SRT → UDP 中转"
echo "  手机端推: srt://${MAC_IP}:${SRT_PORT}"
echo "  OBS 媒体源: udp://127.0.0.1:${UDP_PORT}?fifo_size=1000000&overrun_nonfatal=1"
echo "  重传缓冲: ${LATENCY_MS} ms（卡顿时 SRT_LATENCY=600 再试）"
echo "  Ctrl+C 结束"
echo

exec gst-launch-1.0 -e \
  srtsrc uri="srt://0.0.0.0:${SRT_PORT}?mode=listener&latency=${LATENCY_MS}000&rcvbuf=20000000" ! \
  queue ! udpsink host=127.0.0.1 port=${UDP_PORT} sync=false
