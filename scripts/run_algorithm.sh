#!/usr/bin/env bash
# Dispatch a recorded PointCloud2 bag to an integrated SLAM/LIO algorithm.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALGO="${1:-}"
BAG="${2:-}"
TOPIC="${3:-/livox/lidar}"

usage() {
  cat <<'USAGE'
用法:
  scripts/run_algorithm.sh <算法> <bag目录> [点云话题]

已集成:
  fastlio       FAST-LIO，CustomMsg
  pointlio      Point-LIO，CustomMsg bag
  kiss          KISS-ICP，PointCloud2，可用 - 实时
  glim          GLIM，PointCloud2，可用 - 实时
  dlio          DLIO，PointCloud2，可用 - 实时
  lio_sam       LIO-SAM，源码集成
  hba           HBA，离线地图优化
  fast_livo2    FAST-LIVO2，源码集成
  pin_slam      PIN-SLAM，源码集成
  r3live        R3LIVE，源码集成

说明:
  fastlio / pointlio 需要 custom 模式录制的 CustomMsg bag。
  kiss / glim / dlio 使用 pointcloud2 bag；写 - 或留空时使用实时雷达。
  实时模式下先启动“启动雷达+RViz”，再选 KISS/GLIM 运行。
USAGE
}

case "$ALGO" in
  fastlio)
    [[ -n "$BAG" ]] || { usage; exit 1; }
    exec "$ROOT/scripts/run_fastlio_bag.sh" "$BAG" false
    ;;
  pointlio)
    [[ -n "$BAG" ]] || { usage; exit 1; }
    exec "$ROOT/scripts/run_pointlio_bag.sh" "$BAG"
    ;;
  kiss)
    exec "$ROOT/scripts/run_kiss_icp.sh" "${BAG:--}" "$TOPIC" true
    ;;
  glim)
    exec "$ROOT/scripts/run_glim.sh" "${BAG:--}" "" "$TOPIC" 1
    ;;
  dlio)
    exec "$ROOT/scripts/run_dlio.sh" "${BAG:--}" "$TOPIC" true
    ;;
  lio_sam)
    echo "LIO-SAM 是源码集成，尚未在当前 ROS 2 Humble 环境编译。"
    echo "源码: $ROOT/third_party/lio_sam"
    echo "拉取: scripts/fetch_algorithms.sh lio_sam"
    echo "说明: MID-360S 内置 IMU 通常按 6 轴处理，需使用 6 轴分支或额外 IMU。"
    ;;
  hba)
    echo "HBA 是离线地图优化工具，源码: $ROOT/third_party/hba"
    echo "拉取: scripts/fetch_algorithms.sh hba"
    echo "用途: FAST-LIO/Point-LIO 输出 PCD 后做全局优化。"
    ;;
  fast_livo2)
    echo "FAST-LIVO2 需要相机、相机-雷达外参和硬件同步，官方主要为 ROS 1。"
    echo "源码: $ROOT/third_party/fast_livo2"
    echo "拉取: scripts/fetch_algorithms.sh fast_livo2"
    ;;
  pin_slam)
    echo "PIN-SLAM 需要 Python/PyTorch，建议独立 conda 环境和 GPU。"
    echo "源码: $ROOT/third_party/pin_slam"
    echo "拉取: scripts/fetch_algorithms.sh pin_slam"
    ;;
  r3live)
    echo "R3LIVE 需要相机和 ROS 1，源码: $ROOT/third_party/r3live"
    echo "拉取: scripts/fetch_algorithms.sh r3live"
    ;;
  -h|--help|"") usage ;;
  *) echo "未知算法: $ALGO"; usage; exit 1 ;;
esac
