#!/usr/bin/env bash
# Record a MID-360S raw dataset for LIO / SLAM comparison.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="custom"
OUT=""
DURATION=""
START_DRIVER=0
NOTE=""
EXTRA_TOPICS=()

usage() {
  cat <<'USAGE'
用法:
  scripts/record_mid360s.sh [选项]

选项:
  --mode custom|pointcloud2   录制模式，默认 custom
  --out DIR                   指定输出目录
  --duration SEC              录制秒数，默认手动 Ctrl+C 停止
  --start-driver              自动启动 Livox 驱动
  --note TEXT                 写入采集说明
  --extra-topic TOPIC         额外录制话题，可重复
  -h, --help                  显示帮助

说明:
  custom       livox_ros_driver2/msg/CustomMsg，用于 FAST-LIO / Point-LIO
  pointcloud2  sensor_msgs/msg/PointCloud2，用于 KISS-ICP / GLIM / 通用算法

示例:
  scripts/record_mid360s.sh --mode custom --start-driver
  scripts/record_mid360s.sh --mode pointcloud2 --start-driver --duration 90
  scripts/record_mid360s.sh --mode custom --out bags/field_loop_01

注意:
  真实雷达网络必须是 192.168.1.50/24，雷达地址是 192.168.1.137。
  custom 和 pointcloud2 不能同时由同一个驱动发布。
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --duration) DURATION="$2"; shift 2 ;;
    --start-driver) START_DRIVER=1; shift ;;
    --note) NOTE="$2"; shift 2 ;;
    --extra-topic) EXTRA_TOPICS+=("$2"); shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1"; usage; exit 1 ;;
  esac
done

case "$MODE" in
  custom|pointcloud2) ;;
  *) echo "错误: --mode 只能是 custom 或 pointcloud2"; exit 1 ;;
esac

STAMP="$(date +%Y%m%d_%H%M%S)"
if [[ -z "$OUT" ]]; then
  OUT="$ROOT/bags/mid360s_${MODE}_${STAMP}"
fi

if [[ -e "$OUT" ]]; then
  echo "错误: 输出已存在: $OUT"
  exit 1
fi

mkdir -p "$(dirname "$OUT")"
DRIVER_LOG="$OUT.driver.log"
REC_PID=""
DRIVER_PID=""

cleanup() {
  status=$?
  trap - INT TERM EXIT
  if [[ -n "$REC_PID" ]] && kill -0 "$REC_PID" 2>/dev/null; then
    echo
    echo "停止 ros2 bag record..."
    kill -INT "$REC_PID" 2>/dev/null || true
    wait "$REC_PID" 2>/dev/null || true
  fi
  if [[ -n "$DRIVER_PID" ]] && kill -0 "$DRIVER_PID" 2>/dev/null; then
    echo "停止 Livox 驱动..."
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

if [[ "$START_DRIVER" -eq 1 ]]; then
  if ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then
    echo "警告: /livox/lidar 已经存在，可能已有驱动在运行。"
    echo "不再自动启动第二个驱动；请先停止旧驱动，或去掉 --start-driver。"
  else
    if [[ "$MODE" == "custom" ]]; then
      DRIVER_LAUNCH=(ros2 launch livox_ros_driver2 msg_MID360s_launch.py)
    else
      DRIVER_LAUNCH=(ros2 launch livox_ros_driver2 rviz_MID360s_launch.py)
    fi
    echo "启动 Livox 驱动: ${DRIVER_LAUNCH[*]}"
    "${DRIVER_LAUNCH[@]}" >"$DRIVER_LOG" 2>&1 &
    DRIVER_PID=$!
    for _ in $(seq 1 30); do
      if ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then
        break
      fi
      sleep 1
    done
  fi
fi

if ! ros2 topic list 2>/dev/null | grep -qx '/livox/lidar'; then
  echo "错误: 没有 /livox/lidar。"
  echo "请先连接雷达并启动驱动，或加 --start-driver。"
  if [[ -f "$DRIVER_LOG" ]]; then tail -40 "$DRIVER_LOG"; fi
  exit 1
fi

TOPIC_TYPE="$(ros2 topic type /livox/lidar 2>/dev/null || true)"
echo "当前 /livox/lidar 类型: ${TOPIC_TYPE:-unknown}"
EXPECTED=""
if [[ "$MODE" == "custom" ]]; then
  EXPECTED="livox_ros_driver2/msg/CustomMsg"
else
  EXPECTED="sensor_msgs/msg/PointCloud2"
fi
if [[ -n "$TOPIC_TYPE" && "$TOPIC_TYPE" != "$EXPECTED" ]]; then
  echo "警告: 当前类型不是 $EXPECTED。"
  echo "请确认驱动模式与 --mode 一致，否则录出来的 bag 不能用于目标算法。"
fi

TOPICS=(/livox/lidar /livox/imu /tf /tf_static)
for t in "${EXTRA_TOPICS[@]}"; do
  TOPICS+=("$t")
done

echo "输出: $OUT"
echo "模式: $MODE"
echo "话题: ${TOPICS[*]}"
echo "按 Ctrl+C 停止录制。"

ros2 bag record -o "$OUT" "${TOPICS[@]}" &
REC_PID=$!

{
  echo "dataset: $(basename "$OUT")"
  echo "created: $(date -Is)"
  echo "mode: $MODE"
  echo "expected_lidar_type: $EXPECTED"
  echo "actual_lidar_type: ${TOPIC_TYPE:-unknown}"
  echo "topics: ${TOPICS[*]}"
  echo "note: $NOTE"
} > "$OUT.record_info.txt"

if [[ -n "$DURATION" ]]; then
  sleep "$DURATION"
  kill -INT "$REC_PID" 2>/dev/null || true
fi

wait "$REC_PID" || true
REC_PID=""

echo
echo "录制完成: $OUT"
echo "信息文件: $OUT.record_info.txt"
ros2 bag info "$OUT" 2>/dev/null || true
