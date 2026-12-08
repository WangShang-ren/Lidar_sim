#!/usr/bin/env bash
# One-shot: record CustomMsg and derived PointCloud2 from the same MID-360S stream.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="dual"
OUT=""
DURATION=""
START_DRIVER=1
RVIZ=0
NOTE=""
EXTRA_TOPICS=()

usage() {
  cat <<'USAGE'
用法:
  scripts/record_mid360s_dual.sh [选项]

一次采集，同时得到:
  1. CustomMsg bag      给 FAST-LIO / Point-LIO
  2. PointCloud2 bag    给 KISS-ICP / GLIM

原理:
  驱动使用 CustomMsg 模式；
  livox_bridge 把 CustomMsg 实时转成 PointCloud2；
  两个 ros2 bag record 同时启动。

选项:
  --out BASE             输出前缀，默认 bags/mid360s_dual_时间戳
  --duration SEC         录制秒数，默认 Ctrl+C 停止
  --start-driver         自动启动 Livox 驱动（默认）
  --no-start-driver      不自动启动 Livox 驱动
  --rviz                 录制时打开 RViz 预览 /livox/lidar_pointcloud2
  --note TEXT            采集说明
  --extra-topic TOPIC    额外话题，两个 bag 都录，可重复
  -h, --help             显示帮助

示例:
  scripts/record_mid360s_dual.sh --start-driver --note "field loop"
  scripts/record_mid360s_dual.sh --duration 120 --out bags/field_loop_01

输出:
  <BASE>_custom/
  <BASE>_pointcloud2/
  <BASE>_custom.record_info.txt
  <BASE>_pointcloud2.record_info.txt
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --duration) DURATION="$2"; shift 2 ;;
    --start-driver) START_DRIVER=1; shift ;;
    --no-start-driver) START_DRIVER=0; shift ;;
    --rviz) RVIZ=1; shift ;;
    --note) NOTE="$2"; shift 2 ;;
    --extra-topic) EXTRA_TOPICS+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1"; usage; exit 1 ;;
  esac
done

STAMP="$(date +%Y%m%d_%H%M%S)"
if [[ -z "$OUT" ]]; then
  OUT="$ROOT/bags/mid360s_dual_${STAMP}"
fi
CUSTOM_BAG="${OUT}_custom"
PC2_BAG="${OUT}_pointcloud2"

if [[ -e "$CUSTOM_BAG" || -e "$PC2_BAG" ]]; then
  echo "错误: 输出已存在: $CUSTOM_BAG 或 $PC2_BAG"
  exit 1
fi
mkdir -p "$(dirname "$OUT")"

CUSTOM_LOG="$OUT.custom_driver.log"
BRIDGE_LOG="$OUT.custom_to_pc2.log"
RVIZ_LOG="$OUT.rviz.log"
TF_LOG="$OUT.static_tf.log"
REC_CUSTOM_PID=""
REC_PC2_PID=""
DRIVER_PID=""
BRIDGE_PID=""
RVIZ_PID=""
TF_PID=""

cleanup() {
  status=$?
  trap - INT TERM EXIT
  for pid in "$REC_CUSTOM_PID" "$REC_PC2_PID"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      kill -INT "$pid" 2>/dev/null || true
    fi
  done
  for pid in "$REC_CUSTOM_PID" "$REC_PC2_PID"; do
    if [[ -n "$pid" ]]; then wait "$pid" 2>/dev/null || true; fi
  done
  if [[ -n "$TF_PID" ]] && kill -0 "$TF_PID" 2>/dev/null; then
    kill -TERM "$TF_PID" 2>/dev/null || true
    wait "$TF_PID" 2>/dev/null || true
  fi
  if [[ -n "$RVIZ_PID" ]] && kill -0 "$RVIZ_PID" 2>/dev/null; then
    kill -TERM "$RVIZ_PID" 2>/dev/null || true
    sleep 1
    kill -KILL "$RVIZ_PID" 2>/dev/null || true
    wait "$RVIZ_PID" 2>/dev/null || true
  fi
  if [[ -n "$BRIDGE_PID" ]] && kill -0 "$BRIDGE_PID" 2>/dev/null; then
    kill -TERM "$BRIDGE_PID" 2>/dev/null || true
    sleep 1
    kill -KILL "$BRIDGE_PID" 2>/dev/null || true
    wait "$BRIDGE_PID" 2>/dev/null || true
  fi
  if [[ -n "$DRIVER_PID" ]] && kill -0 "$DRIVER_PID" 2>/dev/null; then
    kill -TERM "$DRIVER_PID" 2>/dev/null || true
    sleep 1
    kill -KILL "$DRIVER_PID" 2>/dev/null || true
    wait "$DRIVER_PID" 2>/dev/null || true
  fi
  exit "$status"
}
trap cleanup INT TERM EXIT

set +u
source /opt/ros/humble/setup.bash
source "$ROOT/envs/livox_mid360s/install/setup.bash"
set -u

if ! ros2 pkg prefix livox_bridge >/dev/null 2>&1; then
  echo "错误: livox_bridge 未编译。"
  echo "在 envs/livox_mid360s 下执行:"
  echo "  colcon build --symlink-install --packages-select livox_bridge"
  exit 1
fi

if [[ "$START_DRIVER" -eq 1 ]]; then
  if ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then
    echo "检测到 /livox/lidar，复用现有驱动。"
  else
    echo "启动 Livox 驱动 (CustomMsg)..."
    ros2 launch livox_ros_driver2 msg_MID360s_launch.py >"$CUSTOM_LOG" 2>&1 &
    DRIVER_PID=$!
    for _ in $(seq 1 30); do
      if ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then break; fi
      sleep 1
    done
  fi
fi

if ! ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then
  echo "错误: 没有 /livox/lidar。请连接雷达或去掉 --no-start-driver 后重试。"
  exit 1
fi

LIDAR_TYPE="$(ros2 topic type /livox/lidar 2>/dev/null || true)"
if [[ "$LIDAR_TYPE" != "livox_ros_driver2/msg/CustomMsg" ]]; then
  echo "错误: 当前 /livox/lidar 类型是: ${LIDAR_TYPE:-unknown}"
  echo "双录模式要求驱动使用 CustomMsg。"
  echo "请先停止现有 PointCloud2 驱动，再重新运行本脚本。"
  exit 1
fi

if pgrep -f 'livox_custom_to_pc2' >/dev/null 2>&1; then
  echo "检测到已有 livox_custom_to_pc2，复用现有 bridge。"
else
  echo "启动 CustomMsg -> PointCloud2 bridge..."
  ros2 run livox_bridge livox_custom_to_pc2 \
    --ros-args \
    -p input_topic:=/livox/lidar \
    -p output_topic:=/livox/lidar_pointcloud2 \
    >"$BRIDGE_LOG" 2>&1 &
  BRIDGE_PID=$!
fi

for _ in $(seq 1 20); do
  if ros2 topic list 2>/dev/null | grep -qx '/livox/lidar_pointcloud2'; then break; fi
  sleep 0.5
done
if ! ros2 topic list 2>/dev/null | grep -qx '/livox/lidar_pointcloud2'; then
  echo "错误: bridge 没有发布 /livox/lidar_pointcloud2"
  tail -40 "$BRIDGE_LOG" || true
  exit 1
fi

BASE_TOPICS=(/livox/imu /tf /tf_static)
CUSTOM_TOPICS=(/livox/lidar "${BASE_TOPICS[@]}" "${EXTRA_TOPICS[@]}")
PC2_TOPICS=(/livox/lidar_pointcloud2 "${BASE_TOPICS[@]}" "${EXTRA_TOPICS[@]}")

echo "发布 world -> livox_frame 静态 TF..."
ros2 run tf2_ros static_transform_publisher \
  --x 0 --y 0 --z 0 --roll 0 --pitch 0 --yaw 0 \
  --frame-id world --child-frame-id livox_frame \
  >"$TF_LOG" 2>&1 &
TF_PID=$!

if [[ "$RVIZ" -eq 1 ]]; then
  echo "启动 RViz 预览 /livox/lidar_pointcloud2 ..."
  rviz2 -d "$ROOT/envs/livox_mid360s/livox_pointcloud2.rviz" >"$RVIZ_LOG" 2>&1 &
  RVIZ_PID=$!
fi

echo
echo "一次采集，同时写两个 bag:"
echo "  CustomMsg:   $CUSTOM_BAG"
echo "  PointCloud2: $PC2_BAG"
echo "  PointCloud2 来源: /livox/lidar -> livox_bridge -> /livox/lidar_pointcloud2"
echo "按 Ctrl+C 停止。"

ros2 bag record -o "$CUSTOM_BAG" "${CUSTOM_TOPICS[@]}" &
REC_CUSTOM_PID=$!
ros2 bag record -o "$PC2_BAG" "${PC2_TOPICS[@]}" &
REC_PC2_PID=$!

{
  echo "dataset: $(basename "$CUSTOM_BAG")"
  echo "created: $(date -Is)"
  echo "kind: custom"
  echo "source: real MID-360S"
  echo "topics: ${CUSTOM_TOPICS[*]}"
  echo "note: $NOTE"
} > "$CUSTOM_BAG.record_info.txt"
{
  echo "dataset: $(basename "$PC2_BAG")"
  echo "created: $(date -Is)"
  echo "kind: pointcloud2"
  echo "source: derived from /livox/lidar via livox_bridge"
  echo "topics: ${PC2_TOPICS[*]}"
  echo "note: $NOTE"
} > "$PC2_BAG.record_info.txt"

if [[ -n "$DURATION" ]]; then
  sleep "$DURATION"
  kill -INT "$REC_CUSTOM_PID" "$REC_PC2_PID" 2>/dev/null || true
fi

wait "$REC_CUSTOM_PID" 2>/dev/null || true
wait "$REC_PC2_PID" 2>/dev/null || true
REC_CUSTOM_PID=""
REC_PC2_PID=""

echo
echo "录制完成。"
echo "  CustomMsg:   $CUSTOM_BAG"
echo "  PointCloud2: $PC2_BAG"
echo
ros2 bag info "$CUSTOM_BAG" 2>/dev/null || true
echo
ros2 bag info "$PC2_BAG" 2>/dev/null || true
