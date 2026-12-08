#!/usr/bin/env bash
# Build DLIO (Direct LiDAR-Inertial Odometry) in envs/dlio.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WS="$ROOT/envs/dlio"
if [[ ! -f "$WS/src/dlio/CMakeLists.txt" ]]; then
  mkdir -p "$WS/src/dlio"
  curl -L --retry 3 --max-time 300 -o /tmp/rm_sim_dlio.tgz \
    https://codeload.github.com/vectr-ucla/direct_lidar_inertial_odometry/tar.gz/refs/heads/feature/ros2
  tar -xzf /tmp/rm_sim_dlio.tgz -C "$WS/src/dlio" --strip-components=1
fi
cd "$WS"
set +u
unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX
source /opt/ros/humble/setup.bash
set -u
colcon build --symlink-install --event-handlers console_direct+
set +u
source install/setup.bash
ros2 pkg prefix direct_lidar_inertial_odometry
