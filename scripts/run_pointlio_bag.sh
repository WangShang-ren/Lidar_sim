#!/usr/bin/env bash
# Run Point-LIO on a recorded MID-360S CustomMsg bag.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BAG="${1:-}"
CONFIG="${2:-$ROOT/envs/pointlio/custom_bag.yaml}"
if [[ -z "$BAG" || ! -e "$BAG" ]]; then
  echo "用法: $0 <bag目录> [config.yaml]"
  exit 1
fi

set +u
source /opt/ros/humble/setup.bash
source "$ROOT/envs/livox_mid360s/install/setup.bash"
source "$ROOT/envs/pointlio/install/setup.bash"
set -u

echo "Point-LIO bag: $BAG"
ros2 run small_point_lio small_point_lio_node \
  --ros-args --params-file "$CONFIG" -p use_sim_time:=false &
NODE_PID=$!
trap 'kill -INT "$NODE_PID" 2>/dev/null || true; wait "$NODE_PID" 2>/dev/null || true' INT TERM EXIT
sleep 3
ros2 bag play "$BAG" --clock
sleep 2
kill -INT "$NODE_PID" 2>/dev/null || true
wait "$NODE_PID" 2>/dev/null || true
trap - INT TERM EXIT
echo "Point-LIO 处理结束。"
