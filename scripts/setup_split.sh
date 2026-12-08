#!/usr/bin/env bash
# Source the split meta-workspace environments in dependency order.
set +u
unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX
source /opt/ros/humble/setup.bash
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/envs/livox_mid360s/install/setup.bash"
source "$ROOT/envs/fastlio/install/setup.bash"
source "$ROOT/envs/pointlio/install/setup.bash"
source "$ROOT/envs/sim_tools/install/setup.bash"
source "$ROOT/envs/nav_2026/install/setup.bash"
source "$ROOT/envs/rqt_ui/install/setup.bash"

# Optional algorithm workspaces added later.
if [[ -f "$ROOT/envs/kiss_icp/install/setup.bash" ]]; then
  source "$ROOT/envs/kiss_icp/install/setup.bash"
fi
if [[ -f "$ROOT/envs/dlio/install/setup.bash" ]]; then
  source "$ROOT/envs/dlio/install/setup.bash"
fi
if [[ -f "$ROOT/envs/glim/install/setup.bash" ]]; then
  if [[ -f "$ROOT/third_party/gtsam_install/lib/libgtsam.so" ]]; then
    export LD_LIBRARY_PATH="$ROOT/third_party/gtsam_install/lib:$ROOT/third_party/gtsam_points_install/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
  source "$ROOT/envs/glim/install/setup.bash"
fi
