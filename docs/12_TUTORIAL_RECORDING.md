# 录制 MID-360S 数据集

目标：用同一套命令录制可复现的 MID-360S 数据，供 FAST-LIO、Point-LIO、KISS-ICP、GLIM 等算法对比。

## 1. 两种录制模式

MID-360S 驱动同一时间只能输出一种点云格式：

| 模式 | 点云类型 | 适用算法 |
|---|---|---|
| custom | livox_ros_driver2/msg/CustomMsg | FAST-LIO、Point-LIO |
| pointcloud2 | sensor_msgs/msg/PointCloud2 | KISS-ICP、GLIM、通用 PointCloud2 算法 |

custom 包含逐点时间戳，适合 Livox LIO。  
pointcloud2 兼容性更好，适合通用算法。  
不要用同一个驱动同时发布两种格式。

## 2. 前置

确认雷达：

```bash
ip -br addr
# 应看到 192.168.1.50/24

ping -c 3 192.168.1.137
```

加载环境：

```bash
cd /home/shaun/static/Mtools/rm_sim
source scripts/setup_split.sh
```

如果驱动已经在运行，直接录制即可。  
如果没有驱动，使用 `--start-driver` 自动启动。

## 3. 录制 FAST-LIO / Point-LIO 数据

```bash
scripts/record_mid360s.sh --mode custom --start-driver
```

默认录到：

```text
bags/mid360s_custom_YYYYMMDD_HHMMSS/
```

停止：

```text
Ctrl+C
```

指定名称：

```bash
scripts/record_mid360s.sh \
  --mode custom \
  --start-driver \
  --out bags/field_loop_custom \
  --note "RMUL 2026 field, clockwise loop"
```

定时录制：

```bash
scripts/record_mid360s.sh --mode custom --start-driver --duration 90
```

## 4. 录制 KISS-ICP / GLIM 数据

```bash
scripts/record_mid360s.sh --mode pointcloud2 --start-driver
```

或者：

```bash
scripts/record_mid360s.sh \
  --mode pointcloud2 \
  --start-driver \
  --duration 90 \
  --out bags/field_loop_pc2
```

注意：GLIM 需要 PointCloud2；KISS-ICP 也需要 PointCloud2。  
CustomMsg 包不能直接喂给 KISS-ICP 或 GLIM。


## 4.1 一键双录：同一次采集同时得到两类数据

推荐优先使用双录脚本：

```bash
scripts/record_mid360s_dual.sh --note "RMUL 2026 field loop"
```

如果要在录制时用 RViz 看实时点云：

```bash
scripts/record_mid360s_dual.sh --rviz --note "RMUL 2026 field loop"
```

RViz 预览的是 bridge 输出的 `/livox/lidar_pointcloud2`。

默认行为：

```text
1. 自动启动 MID-360S CustomMsg 驱动
2. 启动 livox_bridge
3. CustomMsg -> PointCloud2 实时转换
4. 同时启动两个 ros2 bag record
```

输出：

```text
bags/mid360s_dual_YYYYMMDD_HHMMSS_custom/
bags/mid360s_dual_YYYYMMDD_HHMMSS_pointcloud2/
```

两个 bag 使用同一段传感器数据：

```text
CustomMsg bag:
  /livox/lidar
  /livox/imu
  /tf
  /tf_static

PointCloud2 bag:
  /livox/lidar_pointcloud2
  /livox/imu
  /tf
  /tf_static
```

回放时注意 PointCloud2 的话题名是 `/livox/lidar_pointcloud2`，不是 `/livox/lidar`：

```bash
scripts/run_kiss_icp.sh bags/xxx_pointcloud2 /livox/lidar_pointcloud2
scripts/run_glim.sh bags/xxx_pointcloud2 "" /livox/lidar_pointcloud2
```

GLIM 脚本会自动根据第三个参数生成临时 config，不需要手动改 config_ros.json。

原理：

```text
Livox 驱动只运行一次，输出 CustomMsg
livox_bridge 订阅 /livox/lidar
转换后发布 /livox/lidar_pointcloud2
两个 bag recorder 同时录制
```

这样不会出现两个驱动抢 UDP 端口的问题，也保证两类数据来自同一时间段。

停止：

```text
Ctrl+C
```

定时：

```bash
scripts/record_mid360s_dual.sh --duration 120
```

指定前缀：

```bash
scripts/record_mid360s_dual.sh   --out bags/field_loop_01   --note "field loop with dynamic robots"
```

如果驱动已经在运行，且是 CustomMsg 模式：

```bash
scripts/record_mid360s_dual.sh --no-start-driver
```

如果 `/livox/lidar` 是 PointCloud2 模式，双录脚本会报错。  
必须先停止 PointCloud2 驱动，再重新启动 CustomMsg 驱动。

## 5. 录制话题

默认录制：

```text
/livox/lidar
/livox/imu
/tf
/tf_static
```

额外录制：

```bash
scripts/record_mid360s.sh \
  --mode pointcloud2 \
  --start-driver \
  --extra-topic /Odometry \
  --extra-topic /tf
```

建议对比算法时只录原始传感器数据：

```text
/livox/lidar
/livox/imu
/tf
/tf_static
```

不要录某个算法自己的 `/Odometry`，否则容易把算法输出当成输入。

## 6. 采集建议

每次采集尽量满足：

```text
1. 开始前静止 5–10 秒
2. 绕场地完整一圈，回到起点附近
3. 包含一次慢速和一次快速转向
4. 不要快速甩动雷达
5. 记录场景照片和大致尺寸
6. 备注场地、路线、操作人、时间
```

推荐三段数据：

```text
1. small_loop：小房间回环
2. long_corridor：长走廊往返
3. dynamic：有人和机器人走动的动态场景
```

## 7. 检查 bag

```bash
ros2 bag info bags/mid360s_custom_YYYYMMDD_HHMMSS
```

重点确认：

```text
/livox/lidar 类型
/livox/imu 类型
时长
消息数量
```

查看类型：

```bash
ros2 bag info bags/mid360s_custom_YYYYMMDD_HHMMSS | grep -A2 livox
```

## 8. 回放

```bash
ros2 bag play bags/mid360s_custom_YYYYMMDD_HHMMSS --clock
```

回放 PointCloud2 数据给 KISS-ICP：

```bash
scripts/run_algorithm.sh kiss bags/mid360s_pointcloud2_YYYYMMDD_HHMMSS /livox/lidar
```

回放 PointCloud2 数据给 GLIM：

```bash
scripts/run_algorithm.sh glim bags/mid360s_pointcloud2_YYYYMMDD_HHMMSS
```

## 9. 输出文件

```text
bags/mid360s_<mode>_<timestamp>/
bags/mid360s_<mode>_<timestamp>.record_info.txt
bags/mid360s_<mode>_<timestamp>.driver.log
```

`bags/` 已加入 .gitignore，不会提交到 Git。
