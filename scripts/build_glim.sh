#!/usr/bin/env bash
# Build GLIM ROS 2 with a local GTSAM / gtsam_points installation.
# No sudo is required; everything is installed under third_party/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TP="$ROOT/third_party"
GTSAM_SRC="$TP/gtsam"
GTSAM_PREFIX="$TP/gtsam_install"
GP_SRC="$TP/gtsam_points"
GP_PREFIX="$TP/gtsam_points_install"
WS="$ROOT/envs/glim"
JOBS="$(nproc)"

mkdir -p "$TP"

if [[ ! -f "$GTSAM_SRC/CMakeLists.txt" ]]; then
  rm -rf "$GTSAM_SRC"
  mkdir -p "$GTSAM_SRC"
  curl -L --retry 3 --max-time 300 -o /tmp/rm_sim_gtsam.tar.gz \
    https://codeload.github.com/borglab/gtsam/tar.gz/refs/tags/4.3a1
  tar -xzf /tmp/rm_sim_gtsam.tar.gz -C "$GTSAM_SRC" --strip-components=1
fi
if [[ ! -f "$GTSAM_PREFIX/lib/cmake/GTSAM/GTSAMConfig.cmake" ]]; then
  cmake -S "$GTSAM_SRC" -B "$GTSAM_SRC/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$GTSAM_PREFIX" \
    -DGTSAM_BUILD_EXAMPLES_ALWAYS=OFF \
    -DGTSAM_BUILD_TESTS=OFF \
    -DGTSAM_BUILD_UNSTABLE=ON \
    -DGTSAM_WITH_TBB=OFF \
    -DGTSAM_BUILD_WITH_MARCH_NATIVE=OFF
  cmake --build "$GTSAM_SRC/build" -j"$JOBS"
  cmake --install "$GTSAM_SRC/build"
fi

if [[ ! -f "$GP_SRC/CMakeLists.txt" ]]; then
  rm -rf "$GP_SRC"
  mkdir -p "$GP_SRC"
  curl -L --retry 3 --max-time 300 -o /tmp/rm_sim_gtsam_points.tar.gz \
    https://codeload.github.com/koide3/gtsam_points/tar.gz/refs/heads/master
  tar -xzf /tmp/rm_sim_gtsam_points.tar.gz -C "$GP_SRC" --strip-components=1
fi
if [[ ! -f "$GP_PREFIX/lib/cmake/gtsam_points/gtsam_points-config.cmake" ]]; then
  cmake -S "$GP_SRC" -B "$GP_SRC/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$GP_PREFIX" \
    -DCMAKE_PREFIX_PATH="$GTSAM_PREFIX" \
    -DBUILD_WITH_CUDA=OFF \
    -DBUILD_WITH_TBB=OFF \
    -DBUILD_DEMO=OFF \
    -DBUILD_TESTS=OFF \
    -DBUILD_TOOLS=OFF
  cmake --build "$GP_SRC/build" -j"$JOBS"
  cmake --install "$GP_SRC/build"
fi

mkdir -p "$WS/src"
if [[ ! -f "$WS/src/glim/CMakeLists.txt" ]]; then
  rm -rf "$WS/src/glim"
  mkdir -p "$WS/src/glim"
  curl -L --retry 3 --max-time 300 -o /tmp/rm_sim_glim.tar.gz \
    https://codeload.github.com/koide3/glim/tar.gz/refs/heads/master
  tar -xzf /tmp/rm_sim_glim.tar.gz -C "$WS/src/glim" --strip-components=1
fi
if [[ ! -f "$WS/src/glim_ros2/CMakeLists.txt" ]]; then
  rm -rf "$WS/src/glim_ros2"
  mkdir -p "$WS/src/glim_ros2"
  curl -L --retry 3 --max-time 300 -o /tmp/rm_sim_glim_ros2.tar.gz \
    https://codeload.github.com/koide3/glim_ros2/tar.gz/refs/heads/master
  tar -xzf /tmp/rm_sim_glim_ros2.tar.gz -C "$WS/src/glim_ros2" --strip-components=1
fi

# Create a MID-360S PointCloud2 config if this is a fresh checkout.
if [[ ! -f "$WS/config_mid360/config.json" ]]; then
  rm -rf "$WS/config_mid360"
  cp -a "$WS/src/glim/config" "$WS/config_mid360"
  sed -i 's/config_odometry_gpu.json/config_odometry_cpu.json/' "$WS/config_mid360/config.json" || true
  sed -i 's/config_sub_mapping_gpu.json/config_sub_mapping_cpu.json/' "$WS/config_mid360/config.json" || true
  sed -i 's/config_global_mapping_gpu.json/config_global_mapping_cpu.json/' "$WS/config_mid360/config.json" || true
  sed -i 's|"/os_cloud_node/imu"|"/livox/imu"|' "$WS/config_mid360/config_ros.json" || true
  sed -i 's|"/os_cloud_node/points"|"/livox/lidar"|' "$WS/config_mid360/config_ros.json" || true
  sed -i 's/"acc_scale": 0.0, \/\/ Auto-detect if zero/"acc_scale": 9.80665,/' "$WS/config_mid360/config_ros.json" || true
  sed -i 's/"imu_frame_id": "", \/\/ Auto-detect if blank/"imu_frame_id": "livox_frame",/' "$WS/config_mid360/config_ros.json" || true
  sed -i 's/"lidar_frame_id": "", \/\/ Auto-detect if blank/"lidar_frame_id": "livox_frame",/' "$WS/config_mid360/config_ros.json" || true
  sed -i 's/"base_frame_id": "", \/\/ If blank, IMU frame ID is used/"base_frame_id": "livox_frame",/' "$WS/config_mid360/config_ros.json" || true
  sed -i 's/"publish_imu2lidar": true/"publish_imu2lidar": false/' "$WS/config_mid360/config_ros.json" || true
  sed -i '/"libmemory_monitor.so",/d' "$WS/config_mid360/config_ros.json" || true
  sed -i '/"libstandard_viewer.so",/d' "$WS/config_mid360/config_ros.json" || true
fi

cd "$WS"
set +u
unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX
source /opt/ros/humble/setup.bash
set -u

export CMAKE_PREFIX_PATH="$GTSAM_PREFIX;$GP_PREFIX${CMAKE_PREFIX_PATH:+;$CMAKE_PREFIX_PATH}"
export LD_LIBRARY_PATH="$GTSAM_PREFIX/lib:$GP_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

colcon build --symlink-install --event-handlers console_direct+ \
  --cmake-args \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_WITH_CUDA=OFF \
  -DBUILD_WITH_VIEWER=OFF \
  -DBUILD_WITH_TBB=OFF \
  -DCMAKE_PREFIX_PATH="$CMAKE_PREFIX_PATH"

set +u
source install/setup.bash
ros2 pkg prefix glim_ros
