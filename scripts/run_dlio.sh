#!/usr/bin/env bash
# Run DLIO on live PointCloud2 or a PointCloud2 bag.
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
source "$ROOT/envs/dlio/install/setup.bash"
set -u

if ! ros2 pkg prefix direct_lidar_inertial_odometry >/dev/null 2>&1; then
  echo "错误: DLIO 尚未编译，先执行:"
  echo "  scripts/build_dlio.sh"
  exit 1
fi

if [[ -z "$BAG" || "$BAG" == "-" ]]; then
  TOPIC_TYPE="$(ros2 topic type "$TOPIC" 2>/dev/null || true)"
  if [[ "$TOPIC_TYPE" != "sensor_msgs/msg/PointCloud2" ]]; then
    echo "错误: 实时话题 $TOPIC 不是 sensor_msgs/msg/PointCloud2"
    echo "当前类型: ${TOPIC_TYPE:-不存在}"
    echo "请先启动 scripts/run_lidar.sh，并确认点云话题为 /livox/lidar"
    exit 1
  fi
  echo "DLIO: live topic=$TOPIC imu=/livox/imu rviz=$RVIZ"
  exec ros2 launch direct_lidar_inertial_odometry dlio.launch.py \
    pointcloud_topic:="$TOPIC" imu_topic:=/livox/imu rviz:="$RVIZ"
fi

echo "DLIO: bag=$BAG topic=$TOPIC"
ros2 launch direct_lidar_inertial_odometry dlio.launch.py \
  pointcloud_topic:="$TOPIC" imu_topic:=/livox/imu rviz:="$RVIZ" &
NODE_PID=$!
trap 'kill -INT "$NODE_PID" 2>/dev/null || true; wait "$NODE_PID" 2>/dev/null || true' INT TERM EXIT
sleep 3
ros2 bag play "$BAG" --clock
sleep 2
kill -INT "$NODE_PID" 2>/dev/null || true
wait "$NODE_PID" 2>/dev/null || true
trap - INT TERM EXIT
echo "DLIO bag 处理结束。"
