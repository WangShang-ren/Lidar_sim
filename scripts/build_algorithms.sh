#!/usr/bin/env bash
# Build the optional comparison algorithms that are currently supported on ROS 2 Humble.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== KISS-ICP ==="
"$ROOT/scripts/build_kiss_icp.sh"

echo
echo "=== DLIO ==="
"$ROOT/scripts/build_dlio.sh"

echo
echo "=== GLIM ==="
"$ROOT/scripts/build_glim.sh"

echo
echo "算法构建完成。检查:"
echo "  scripts/check_algorithms.sh"
