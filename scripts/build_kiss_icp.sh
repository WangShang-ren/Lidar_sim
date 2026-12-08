#!/usr/bin/env bash
# Build the KISS-ICP ROS 2 wrapper in envs/kiss_icp.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WS="$ROOT/envs/kiss_icp"
SRC="$WS/src/kiss-icp"

mkdir -p "$WS/src"
if [[ ! -d "$SRC/.git" ]]; then
  git clone --depth 1 https://github.com/PRBonn/kiss-icp.git "$SRC"
fi

cd "$WS"
set +u
unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX
source /opt/ros/humble/setup.bash
set -u

# KISS-ICP v1.3 fetches Sophus 1.24.6, whose CMakeLists asks for CMake 3.24.
# Ubuntu 22.04 ships CMake 3.22; relax only the fetch copy if needed.
if [[ -f build/kiss_icp/_deps/sophus-src/CMakeLists.txt ]]; then
  sed -i 's/cmake_minimum_required(VERSION 3.24)/cmake_minimum_required(VERSION 3.22)/' \
    build/kiss_icp/_deps/sophus-src/CMakeLists.txt || true
fi

colcon build --symlink-install --event-handlers console_direct+

set +u
source install/setup.bash
ros2 pkg prefix kiss_icp
