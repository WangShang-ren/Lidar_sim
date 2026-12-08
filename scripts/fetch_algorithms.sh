#!/usr/bin/env bash
# Fetch optional source-only algorithm workspaces into third_party/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TP="$ROOT/third_party"
TARGETS=("$@")
if [[ ${#TARGETS[@]} -eq 0 ]]; then
  TARGETS=(lio_sam hba fast_livo2 pin_slam)
fi

fetch_tar() {
  local name="$1" url="$2" dest="$3"
  if [[ -f "$dest/README.md" || -f "$dest/CMakeLists.txt" || -f "$dest/package.xml" || -f "$dest/README.rst" || -d "$dest/.git" ]]; then
    echo "[skip] $name 已存在: $dest"
    return
  fi
  echo "[fetch] $name"
  rm -rf "$dest"
  mkdir -p "$dest"
  local tmp="/tmp/rm_sim_${name}.tar.gz"
  curl -L --retry 3 --retry-delay 2 --max-time 300 -o "$tmp" "$url"
  tar -xzf "$tmp" -C "$dest" --strip-components=1
  echo "[ok] $name -> $dest"
}

for name in "${TARGETS[@]}"; do
  case "$name" in
    lio_sam)
      fetch_tar lio_sam \
        https://codeload.github.com/TixiaoShan/LIO-SAM/tar.gz/refs/heads/ros2 \
        "$TP/lio_sam"
      ;;
    hba)
      fetch_tar hba \
        https://codeload.github.com/hku-mars/HBA/tar.gz/refs/heads/main \
        "$TP/hba"
      ;;
    fast_livo2)
      fetch_tar fast_livo2 \
        https://codeload.github.com/hku-mars/FAST-LIVO2/tar.gz/refs/heads/main \
        "$TP/fast_livo2"
      ;;
    pin_slam)
      fetch_tar pin_slam \
        https://codeload.github.com/PRBonn/PIN_SLAM/tar.gz/refs/heads/main \
        "$TP/pin_slam"
      ;;
    r3live)
      fetch_tar r3live \
        https://codeload.github.com/hku-mars/r3live/tar.gz/refs/heads/master \
        "$TP/r3live"
      ;;
    *)
      echo "未知算法: $name"
      echo "可选: lio_sam hba fast_livo2 pin_slam r3live"
      exit 1
      ;;
  esac
done

echo "完成。注意: 这些是源码集成，编译和运行条件见 docs/13_TUTORIAL_ALGORITHMS.md"
