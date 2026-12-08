#!/usr/bin/env bash
# Run FAST-LIO on a recorded MID-360S CustomMsg bag.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BAG="${1:-}"
RVIZ="${2:-false}"
if [[ -z "$BAG" || ! -e "$BAG" ]]; then
  echo "用法: $0 <bag目录> [rviz:true|false]"
  echo "需要 custom 模式录制的 CustomMsg bag。"
  exit 1
fi

set +u
source /opt/ros/humble/setup.bash
source "$ROOT/envs/livox_mid360s/install/setup.bash"
source "$ROOT/envs/fastlio/install/setup.bash"
set -u

echo "FAST-LIO bag: $BAG"
ros2 launch fast_lio mapping.launch.py \
  config_file:=mid360.yaml \
  use_sim_time:=false \
  rviz:="$RVIZ" &
NODE_PID=$!
trap 'kill -INT "$NODE_PID" 2>/dev/null || true; wait "$NODE_PID" 2>/dev/null || true' INT TERM EXIT
sleep 3
ros2 bag play "$BAG" --clock
sleep 2
kill -INT "$NODE_PID" 2>/dev/null || true
wait "$NODE_PID" 2>/dev/null || true
trap - INT TERM EXIT
echo "FAST-LIO 处理结束。"
