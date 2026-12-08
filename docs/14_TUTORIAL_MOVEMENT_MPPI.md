# 移动层：COD RM2026 MPPI 方案

参考文章：

```text
https://bbs.robomaster.com/article/1882897?source=4
```

文章标题：

```text
【RM2026-哨兵机器人导航、决策、自瞄、下位机控制全开源】辽宁科技大学-COD战队
```

文章的移动控制部分可以概括为：

```text
Nav2
  + MPPI Controller
  + GoalApproachController wrapper
  + PositionGoalChecker
  + Spatio-Temporal Voxel Layer
  + NavigateThroughPoses
  + waypoint_editor CSV
```

其中 MPPI 负责高速避障和路径跟踪，wrapper 负责解决接近目标点时的绕圈问题。

## 1. 为什么采用这套方案

原来的纯 MPPI 配置存在两个典型问题：

```text
1. 接近目标点时容易绕圈，速度降不下来
2. 高速运动时局部代价地图清除不干净，容易反复避障、左右摇摆
```

文章的处理方式：

```text
MPPI 继续负责中远距离跟踪
距离目标 2.5 m 内限制合速度
距离目标 2.0 m 内绕过 MPPI，直接朝目标点做纯 P 控制
只检查 xy 是否到达，不强制最终 yaw
用 STVL 依靠时间衰减清地图，而不是只靠射线清除
```

## 2. 当前项目里的对应实现

`nav_2026` 中已经有：

```text
envs/nav_2026/src/goal_approach_controller/
```

插件：

```text
goal_approach_controller::GoalApproachController
```

它内部包装：

```text
nav2_mppi_controller::MPPIController
```

关键参数：

```yaml
FollowPath:
  plugin: goal_approach_controller::GoalApproachController
  inner_plugin: nav2_mppi_controller::MPPIController
  approach_distance: 2.5
  approach_velocity: 0.2
  direct_approach_distance: 2.0
  direct_approach_kp: 3.0
```

控制逻辑：

```text
距离 > 2.5 m        MPPI 正常输出
2.0 ~ 2.5 m         MPPI 输出，但合速度限制到 0.2 m/s
< 2.0 m             不使用 MPPI 轨迹，直接朝目标点走
                    速度 = min(0.2, 距离 * 3.0)
                    角速度 = 0
```

目标检查：

```yaml
general_goal_checker:
  plugin: nav2_controller::PositionGoalChecker
  xy_goal_tolerance: 0.2
  path_length_tolerance: 0.5
```

只看 xy，不看最终 yaw，适合哨兵移动中随时转向。

## 3. 感知层：STVL

文章使用：

```text
spatio_temporal_voxel_layer/SpatioTemporalVoxelLayer
```

而不是：

```text
nav2_costmap_2d::VoxelLayer
```

当前 FAST-LIO 仿真已经切换到：

```text
static_layer
stvl_voxel_layer
inflation_layer
```

STVL 参数重点：

```yaml
voxel_decay: 0.5
voxel_size: 0.05
observation_persistence: 0.0
obstacle_range: 8.0
raytrace_range: 9.0
```

作用：

```text
点云障碍物按时间衰减
减少高速运动时残留噪点
降低来回摇摆和误避障
```

## 4. MPPI 参数原则

文章建议：

```text
不要只调 std
优先调 temperature 和 gamma
PathFollowCritic / PathAlignCritic 权重不宜超过 10
PathFollowCritic / PathAlignCritic 的 threshold_to_consider 不宜超过 1.0
提高 GoalCritic 的权重和 threshold_to_consider 可以提速
```

当前配置：

```yaml
temperature: 0.25
gamma: 0.015
GoalCritic:
  cost_weight: 25.0
  threshold_to_consider: 4.0
PathFollowCritic:
  cost_weight: 10.0
  threshold_to_consider: 1.0
PathAlignCritic:
  cost_weight: 10.0
  threshold_to_consider: 0.8
```

注意：

```text
上位机速度调高前，必须先确认下位机能把 cmd_vel 正确转换成轮速
否则会出现 LIO 速度正常，但实际底盘速度不跟随
```

## 5. 仿真配置

FAST-LIO 2026 仿真新增：

```text
envs/sim_tools/sim2026/params/sim_nav2_params_2026_article.yaml
```

默认启动脚本已经使用该文件：

```text
envs/sim_tools/sim2026/run_sim_2026.sh
```

启动：

```bash
scripts/run_fastlio_2026.sh
```

如果需要回退旧配置：

```bash
SIM_NAV2_PARAMS=/home/shaun/static/Mtools/rm_sim/envs/sim_tools/sim2026/params/sim_nav2_params_2026.yaml \
  scripts/run_fastlio_2026.sh
```

Point-LIO 2026 仿真配置：

```text
envs/sim_tools/pointlio_sim/config/sim_singlenav2_params.yaml
```

已经使用：

```text
GoalApproachController
MPPI
PositionGoalChecker
STVL
```

## 6. 验证结果

FAST-LIO 2026 仿真：

```text
controller: goal_approach_controller::GoalApproachController
inner: nav2_mppi_controller::MPPIController
goal checker: nav2_controller::PositionGoalChecker
local costmap: stvl_voxel_layer
目标 (4.6, -5.5): SUCCEEDED
```

Point-LIO 2026 仿真：

```text
同上
目标 (4.6, -5.5): SUCCEEDED
```

注意：

```text
Point-LIO 这次测试出现 recoveries=30
说明 MPPI 权重、地图偏差或局部代价地图仍需继续调
FAST-LIO 这次测试 recoveries=0
```

## 7. 多点路径 NavigateThroughPoses

文章使用多点连续路径，不在中间点停留。

Nav2 动作：

```text
/navigate_through_poses
```

示例：

```bash
source scripts/setup_split.sh

ros2 action send_goal /navigate_through_poses \
  nav2_msgs/action/NavigateThroughPoses \
  "{poses: [
    {header: {frame_id: map}, pose: {position: {x: 0.0, y: -2.6, z: 0.0}, orientation: {x: 0.0, y: 0.0, z: 0.0, w: 1.0}}},
    {header: {frame_id: map}, pose: {position: {x: 0.0, y: -5.5, z: 0.0}, orientation: {x: 0.0, y: 0.0, z: 0.0, w: 1.0}}},
    {header: {frame_id: map}, pose: {position: {x: 4.6, y: -5.5, z: 0.0}, orientation: {x: 0.0, y: 0.0, z: 0.7071, w: 0.7071}}}
  ]}" --feedback
```

航点 CSV：

```text
envs/nav_2026/src/cod_bringup/wps/
```

已有：

```text
go_gain.csv
go_home.csv
patrol_center.csv
patrol_front.csv
patrol_behind.csv
preload_patrol.csv
```

## 8. 常见问题

### 机器人接近目标时绕圈

检查是否加载了 wrapper：

```bash
ros2 param get /controller_server FollowPath.plugin
```

应为：

```text
goal_approach_controller::GoalApproachController
```

如果还是直接 MPPI：

```text
nav2_mppi_controller::MPPIController
```

说明 wrapper 没有生效。

### 高速时左右摇摆

优先检查：

```text
STVL 是否使用
voxel_decay 是否过小或过大
PathFollow/PathAlign 权重
temperature / gamma
```

### 目标到了但一直不结束

检查：

```text
PositionGoalChecker
xy_goal_tolerance
path_length_tolerance
```

文章方案不要求最终 yaw，因此不建议使用强制 yaw 的 goal checker。

### 速度指令和实际底盘不一致

先在真机确认：

```text
/cmd_vel -> 下位机轮速
```

再提高 `vx_max` / `vy_max`，不要只改上位机。

## 9. 已定位的仿真卡住问题

现象：

```text
Nav2 有目标
controller_server 有 /cmd_vel
/cmd_vel_sim 有速度
但 Gazebo 小车位置不变
bt_navigator 反复 recovery
```

现场数据：

```text
Gazebo 实际位置:
  x ≈ -3.66, y ≈ -2.37

TF map -> base_link_fake:
  x ≈ 0.95, y ≈ -4.92

/cmd_vel_sim:
  linear.x ≈ 0.5 ~ 1.0

Gazebo 位置连续多次采样几乎不变
```

结论：

```text
MPPI 和 Nav2 控制链路在工作
但 Gazebo 中的机器人被物理卡住
```

进一步验证：

```text
在出生点附近直接发布 /cmd_vel_sim
机器人能移动

把机器人推到卡住点后再发布 /cmd_vel_sim
机器人几乎不动
```

说明不是单纯的 MPPI 参数问题，而是：

```text
地图认为可通行
Gazebo 世界模型在该位置存在实际障碍/台阶/斜坡
机器人被物理卡住
```

对应关系：

```text
卡住点 map 坐标约 (0.95, -4.94)
Gazebo 世界坐标约 (-3.66, -2.37)
地图该位置是 free
但 Gazebo field STL 在附近有几何体
```

处理方向：

```text
1. 用与 Gazebo 同一份 STL 重新生成 map
2. 或修正 world 与 map 的局部偏差
3. 或暂时避开这块区域选点
4. 不要把 recovery 次数当成 MPPI 参数问题
```

调试命令：

```bash
# Gazebo 实际位置
gz model -m sentry --pose

# 地图坐标
ros2 run tf2_ros tf2_echo map base_link_fake

# 控制指令
ros2 topic echo /cmd_vel --once
ros2 topic echo /cmd_vel_sim --once

# 硬件接触
gz topic -e /gazebo/rmul2026/physics/contacts
```

如果 `/cmd_vel_sim` 有速度但 `gz model -m sentry --pose` 不变，优先检查：

```text
地图和 world 是否一致
机器人是否卡在 STL 台阶/斜坡/墙体
轮子是否接触地面
planar move 插件是否真的在驱动模型
```
