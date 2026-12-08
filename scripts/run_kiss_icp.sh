#!/usr/bin/env bash
# Run KISS-ICP on a PointCloud2 bag or live /livox/lidar.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BAG="${1:-}"
TOPIC="${2:-/livox/lidar}"
RVIZ="${3:-true}"

if [[ -n "$BAG" && "$BAG" != "-" && ! -e "$BAG" ]]; then
  echo "错误: bag 不存在: $BAG"
  exit 1
fi

set +u
source /opt/ros/humble/setup.bash
source "$ROOT/envs/livox_mid360s/install/setup.bash" 2>/dev/null || true
source "$ROOT/envs/kiss_icp/install/setup.bash"
set -u

if [[ -z "$BAG" || "$BAG" == "-" ]]; then
  TOPIC_TYPE="$(ros2 topic type "$TOPIC" 2>/dev/null || true)"
  if [[ "$TOPIC_TYPE" != "sensor_msgs/msg/PointCloud2" ]]; then
    echo "错误: 实时话题 $TOPIC 不是 sensor_msgs/msg/PointCloud2"
    echo "当前类型: ${TOPIC_TYPE:-不存在}"
    echo "请先启动 scripts/run_lidar.sh，或把点云话题改成 /livox/lidar"
    exit 1
  fi
fi

if ! ros2 pkg prefix kiss_icp >/dev/null 2>&1; then
  echo "错误: kiss_icp 尚未编译，先执行:"
  echo "  scripts/build_kiss_icp.sh"
  exit 1
fi

ARGS=(topic:="$TOPIC" visualize:="$RVIZ" base_frame:=livox_frame)
if [[ -n "$BAG" && "$BAG" != "-" ]]; then
  ARGS+=(bagfile:="$BAG")
  echo "KISS-ICP: bag=$BAG topic=$TOPIC"
else
  echo "KISS-ICP: live topic=$TOPIC"
fi

exec ros2 launch kiss_icp odometry.launch.py "${ARGS[@]}"
