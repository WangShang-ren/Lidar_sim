# 算法集成与对比

目标：在同一个 MID-360S 数据集上比较已有算法，而不是只比较官方截图。

## 1. 当前集成状态

| 算法 | 状态 | 输入 | 运行方式 |
|---|---|---|---|
| FAST-LIO | 已集成、可运行 | CustomMsg + IMU | scripts/run_fastlio_2026.sh / run_fastlio_bag.sh |
| Point-LIO | 已集成、可运行 | PointCloud2 / CustomMsg + IMU | scripts/run_pointlio_2026.sh / run_pointlio_bag.sh |
| KISS-ICP | 已集成、可运行 | PointCloud2 | scripts/run_kiss_icp.sh |
| DLIO | 已集成、可运行 | PointCloud2 + IMU | scripts/run_dlio.sh |
| GLIM | 已集成、可运行（CPU） | PointCloud2 + IMU | scripts/run_glim.sh |
| LIO-SAM | 源码已集成，未编译 | PointCloud2 + IMU | third_party/lio_sam |
| HBA | 源码已集成，未编译 | PCD + 轨迹 | third_party/hba |
| FAST-LIVO2 | 源码已集成，未编译 | LiDAR + IMU + Camera | third_party/fast_livo2 |
| PIN-SLAM | 源码已集成，未编译 | PointCloud2 | third_party/pin_slam |
| R3LIVE | 源码已集成，未编译 | LiDAR + IMU + Camera | third_party/r3live |

说明：

```text
FAST-LIO / Point-LIO 是原有算法
KISS-ICP / GLIM 已经在当前机器编译
LIO-SAM / HBA / FAST-LIVO2 / PIN-SLAM 是源码和入口集成
它们受 ROS1、GTSAM、CUDA、相机或 Python 环境限制
```

## 2. 已编译算法

### DLIO

DLIO 是 Lightweight LiDAR-Inertial Odometry，支持 Livox 的 PointCloud2，适合连续运动和高动态场景。

编译：

```bash
scripts/build_dlio.sh
```

实时运行：

```text
启动雷达+RViz
对比算法 = DLIO
bag = -
点云话题 = /livox/lidar
运行/实时
```

命令行：

```bash
scripts/run_algorithm.sh dlio - /livox/lidar
```

回放 PointCloud2 bag：

```bash
scripts/run_algorithm.sh dlio bags/pointcloud2_bag /livox/lidar_pointcloud2
```

DLIO 会打开：

```text
dlio.rviz
```

说明：

```text
需要 /livox/lidar 为 sensor_msgs/PointCloud2
需要 /livox/imu，启动后先静止几秒做 IMU 初始化
默认启动 dlio_odom_node + dlio_map_node
```

### KISS-ICP

编译：

```bash
scripts/build_kiss_icp.sh
```

运行：

```bash
scripts/run_kiss_icp.sh bags/field_loop_pc2 /livox/lidar
```

或：

```bash
scripts/run_algorithm.sh kiss bags/field_loop_pc2 /livox/lidar
```

特点：

```text
CPU
无 IMU
无回环
适合 baseline
```

### GLIM

编译：

```bash
scripts/build_glim.sh
```

会自动构建本地：

```text
third_party/gtsam_install
third_party/gtsam_points_install
envs/glim
```

运行：

```bash
scripts/run_glim.sh bags/field_loop_pc2
```

或：

```bash
scripts/run_algorithm.sh glim bags/field_loop_pc2
```

配置：

```text
envs/glim/config_mid360/config.json
envs/glim/config_mid360/config_ros.json
envs/glim/config_mid360/config_sensors.json
```

当前配置：

```text
使用 CPU 模块
关闭 GLIM viewer
加载 librviz_viewer.so
点云: /livox/lidar (PointCloud2)
IMU: /livox/imu
```

注意：

```text
当前机器没有 NVIDIA GPU
GLIM 使用 CPU 模式，能跑但速度低于官方 GPU 演示
```

## 3. 源码集成算法

### LIO-SAM

拉取：

```bash
scripts/fetch_algorithms.sh lio_sam
```

源码：

```text
third_party/lio_sam
```

当前不自动编译，原因：

```text
需要 GTSAM
原版偏 9 轴 IMU
MID-360S 内置 IMU 通常按 6 轴处理
需要 6 轴分支或额外 IMU
```

适合在确认 6 轴支持后再接入。

### HBA

拉取：

```bash
scripts/fetch_algorithms.sh hba
```

源码：

```text
third_party/hba
```

用途：

```text
FAST-LIO / Point-LIO 输出轨迹和 PCD 后
做离线全局地图 Bundle Adjustment
```

HBA 不是实时前端，不建议直接替换导航链路。

### FAST-LIVO2

拉取：

```bash
scripts/fetch_algorithms.sh fast_livo2
```

源码：

```text
third_party/fast_livo2
```

条件：

```text
ROS 1
相机
相机-雷达外参
硬件同步
OpenCV / Vikit / Sophus
```

适合做彩色点云和展示型地图，不适合当前 ROS 2 实时导航主链路。

### PIN-SLAM

拉取：

```bash
scripts/fetch_algorithms.sh pin_slam
```

源码：

```text
third_party/pin_slam
```

条件：

```text
Python / PyTorch
GPU 推荐
主要是 ROS 1 接口
```

适合离线高质量地图和网格展示。

### R3LIVE

可选：

```bash
scripts/fetch_algorithms.sh r3live
```

需要相机、外参和 ROS 1 环境。

## 4. 推荐对比流程

### 0. 实时算法 + RViz

先启动 PointCloud2 雷达和 RViz：

```bash
scripts/run_lidar.sh
```

然后在 LIO Tuner 对比算法区：

```text
算法: KISS-ICP / GLIM / DLIO
bag: 留空或填 -
点云话题: /livox/lidar
点击“运行/实时”
```

KISS-ICP 会打开自己的 RViz；GLIM 会打开 `glim_ros.rviz`；DLIO 会打开 `dlio.rviz`。

实时模式会自动把默认话题 `/livox/lidar_pointcloud2` 改成 `/livox/lidar`，并检查类型必须是 `sensor_msgs/msg/PointCloud2`。如果还是黑屏，先检查：

```bash
ros2 topic type /livox/lidar
ros2 topic hz /livox/lidar
```

没有 PointCloud2 数据时，算法不会启动。

注意：

```text
实时 KISS/GLIM/DLIO 需要 PointCloud2
不要使用 CustomMsg 驱动
不要把“启动雷达+RViz”和 CustomMsg 双录同时开
```

### 第一步：录两套 bag

```bash
scripts/record_mid360s_dual.sh --note "FAST-LIO/Point-LIO + KISS/GLIM"

# 或者分开录
scripts/record_mid360s.sh --mode custom --start-driver --note "FAST-LIO/Point-LIO"
scripts/record_mid360s.sh --mode pointcloud2 --start-driver --note "KISS/GLIM"
```

FAST-LIO 直接跑 custom bag：

```bash
scripts/run_fastlio_bag.sh bags/custom_bag false
```

Point-LIO 直接跑 custom bag：

```bash
scripts/run_pointlio_bag.sh bags/custom_bag
```

### 第二步：跑现有算法

```bash
scripts/run_fastlio_2026.sh
scripts/run_pointlio_2026.sh
```

### 第三步：跑新增算法

```bash
scripts/run_kiss_icp.sh bags/pointcloud2_bag /livox/lidar
scripts/run_glim.sh bags/pointcloud2_bag
```

### 第四步：导出地图

建议每个算法输出：

```text
trajectory TUM/CSV
map PCD
run time
CPU/GPU usage
```

### 第五步：统一评价

```text
ATE/RPE
回环误差
墙面厚度
地面连续性
z 漂移
动态物体鬼影
运行时间
内存占用
```

## 5. 重要注意

```text
CustomMsg 不能直接给 KISS-ICP / GLIM / DLIO
KISS-ICP / GLIM 使用 PointCloud2
FAST-LIO / Point-LIO 的 custom 模式使用 CustomMsg
GLIM 当前使用 CPU，不是官方 GPU 效果
LIO-SAM / FAST-LIVO2 / PIN-SLAM 尚未编译
```

## 6. 常用命令

```bash
scripts/check_algorithms.sh
scripts/build_algorithms.sh

scripts/fetch_algorithms.sh
scripts/fetch_algorithms.sh lio_sam hba fast_livo2 pin_slam

scripts/run_algorithm.sh fastlio bags/custom_bag
scripts/run_algorithm.sh pointlio bags/custom_bag
# 双录产生的 PointCloud2 bag 使用 /livox/lidar_pointcloud2
scripts/run_algorithm.sh kiss bags/pc2_bag /livox/lidar_pointcloud2
scripts/run_algorithm.sh glim bags/pc2_bag /livox/lidar_pointcloud2
scripts/run_algorithm.sh dlio bags/pc2_bag /livox/lidar_pointcloud2

# 单录的 PointCloud2 bag 通常使用 /livox/lidar
scripts/run_algorithm.sh kiss bags/pc2_bag /livox/lidar
scripts/run_algorithm.sh glim bags/pc2_bag /livox/lidar
```
