#!/usr/bin/env bash
# Run GLIM ROS 2 with the MID-360S PointCloud2 config.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BAG="${1:-}"
CONFIG="${2:-$ROOT/envs/glim/config_mid360}"
POINTS_TOPIC="${3:-/livox/lidar}"
RVIZ="${4:-0}"
GTSAM="$ROOT/third_party/gtsam_install"
GP="$ROOT/third_party/gtsam_points_install"

set +u
source /opt/ros/humble/setup.bash
source "$ROOT/envs/glim/install/setup.bash"
set -u

if ! ros2 pkg prefix glim_ros >/dev/null 2>&1; then
  echo "错误: GLIM 尚未编译，先执行:"
  echo "  scripts/build_glim.sh"
  exit 1
fi

export LD_LIBRARY_PATH="$GTSAM/lib:$GP/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export CMAKE_PREFIX_PATH="$GTSAM;$GP${CMAKE_PREFIX_PATH:+;$CMAKE_PREFIX_PATH}"

CMD=(ros2 run glim_ros glim_rosnode --ros-args -p config_path:="$CONFIG")

# If the bag uses the dual-record topic, use a temporary config copy.
if [[ "$POINTS_TOPIC" != "/livox/lidar" ]]; then
  if [[ ! -d "$CONFIG" ]]; then
    echo "错误: GLIM config 不存在: $CONFIG"
    exit 1
  fi
  TMP_CONFIG="$(mktemp -d /tmp/glim_config_XXXXXX)"
  cp -a "$CONFIG"/. "$TMP_CONFIG"/
  sed -i "s|\"/livox/lidar\"|\"$POINTS_TOPIC\"|" "$TMP_CONFIG/config_ros.json"
  CONFIG="$TMP_CONFIG"
fi

start_rviz() {
  if [[ "$RVIZ" -ne 1 ]]; then
    RVIZ_PID=""
    return
  fi
  local cfg="$ROOT/envs/glim/src/glim_ros2/rviz/glim_ros.rviz"
  if [[ ! -f "$cfg" ]]; then
    echo "警告: GLIM RViz 配置不存在: $cfg"
    RVIZ_PID=""
    return
  fi
  rviz2 -d "$cfg" >/tmp/glim_rviz.log 2>&1 &
  RVIZ_PID=$!
}

stop_all() {
  if [[ -n "${NODE_PID:-}" ]]; then
    kill -INT "$NODE_PID" 2>/dev/null || true
  fi
  if [[ -n "${RVIZ_PID:-}" ]]; then
    kill -TERM "$RVIZ_PID" 2>/dev/null || true
  fi
  if [[ -n "${NODE_PID:-}" ]]; then
    wait "$NODE_PID" 2>/dev/null || true
  fi
  if [[ -n "${RVIZ_PID:-}" ]]; then
    wait "$RVIZ_PID" 2>/dev/null || true
  fi
}

if [[ -z "$BAG" || "$BAG" == "-" ]]; then
  TOPIC_TYPE="$(ros2 topic type "$POINTS_TOPIC" 2>/dev/null || true)"
  if [[ "$TOPIC_TYPE" != "sensor_msgs/msg/PointCloud2" ]]; then
    echo "错误: 实时话题 $POINTS_TOPIC 不是 sensor_msgs/msg/PointCloud2"
    echo "当前类型: ${TOPIC_TYPE:-不存在}"
    echo "请先启动 scripts/run_lidar.sh，或把点云话题改成 /livox/lidar"
    exit 1
  fi
  echo "GLIM: live mode"
  echo "  points: $POINTS_TOPIC (PointCloud2)"
  echo "  imu:    /livox/imu"
  echo "  config: $CONFIG"
  start_rviz
  trap stop_all INT TERM EXIT
  "${CMD[@]}" &
  NODE_PID=$!
  wait "$NODE_PID" || true
  stop_all
  trap - INT TERM EXIT
  exit 0
fi

if [[ ! -e "$BAG" ]]; then
  echo "错误: bag 不存在: $BAG"
  exit 1
fi

echo "GLIM: bag mode"
echo "  bag:    $BAG"
echo "  config: $CONFIG"
echo "提醒: GLIM 需要 sensor_msgs/PointCloud2，不能用 CustomMsg 原始包。"
echo "启动 GLIM，3 秒后播放 bag..."

start_rviz
trap stop_all INT TERM EXIT
"${CMD[@]}" &
NODE_PID=$!
sleep 3
ros2 bag play "$BAG" --clock
sleep 2
stop_all
trap - INT TERM EXIT
echo "GLIM 已停止。地图和日志请查看 GLIM 输出目录。"
