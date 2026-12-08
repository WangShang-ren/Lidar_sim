#!/usr/bin/env bash
# Show which algorithm workspaces are available in this checkout.
set +e

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
set +u
source /opt/ros/humble/setup.bash
source "$ROOT/scripts/setup_split.sh" 2>/dev/null

ok() { printf '[ OK ] %s\n' "$*"; }
no() { printf '[ -- ] %s\n' "$*"; }

echo "=== built-in / already integrated ==="
for pkg in fast_lio small_point_lio livox_ros_driver2 nav_bringup cod_bringup; do
  if ros2 pkg prefix "$pkg" >/dev/null 2>&1; then ok "$pkg"; else no "$pkg"; fi
done

echo
echo "=== new algorithm workspaces ==="
source "$ROOT/envs/kiss_icp/install/setup.bash" 2>/dev/null
if ros2 pkg prefix kiss_icp >/dev/null 2>&1; then ok "kiss_icp"; else no "kiss_icp (run scripts/build_kiss_icp.sh)"; fi

source "$ROOT/envs/glim/install/setup.bash" 2>/dev/null
if ros2 pkg prefix direct_lidar_inertial_odometry >/dev/null 2>&1; then ok "direct_lidar_inertial_odometry (DLIO)"; else no "DLIO (run scripts/build_dlio.sh)"; fi
if ros2 pkg prefix glim_ros >/dev/null 2>&1; then ok "glim_ros"; else no "glim_ros (run scripts/build_glim.sh)"; fi
if [[ -f "$ROOT/third_party/gtsam_install/lib/libgtsam.so" && -f "$ROOT/third_party/gtsam_points_install/lib/libgtsam_points.so" ]]; then
  ok "local GTSAM + gtsam_points"
else
  no "local GTSAM/gtsam_points"
fi

echo
echo "=== optional source-only algorithms ==="
for name in lio_sam hba fast_livo2 pin_slam r3live; do
  if [[ -e "$ROOT/third_party/$name" || -e "$ROOT/envs/$name" ]]; then
    ok "$name source present"
  else
    no "$name source not fetched"
  fi
done

echo
echo "运行入口:"
echo "  scripts/run_kiss_icp.sh <bag> /livox/lidar"
echo "  scripts/run_glim.sh <bag>"
echo "  scripts/run_dlio.sh <bag> /livox/lidar"
