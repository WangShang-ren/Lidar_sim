#!/usr/bin/env python3
"""Small LIO parameter tuner for FAST-LIO and Point-LIO.

It edits the YAML used by the running LIO, restarts only the LIO node,
and waits for the node to come back.  It does not restart the lidar
driver, Gazebo, or Nav2.
"""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

import yaml

HOME = Path.home()


def _find_root():
    env = os.environ.get("RM_SIM_ROOT")
    candidates = []
    if env:
        candidates.append(Path(env).expanduser().resolve())
    here = Path(__file__).resolve()
    candidates.extend(here.parents)
    candidates.append(Path("/home/shaun/static/Mtools/rm_sim"))
    for candidate in candidates:
        if (candidate / "envs").is_dir() and (candidate / "scripts").is_dir():
            return candidate
    return here.parent


ROOT = _find_root()
STATE_DIR = Path(os.environ.get("LIO_TUNE_STATE_DIR", ROOT / "tools" / "lio_tune" / "state"))
STATE_FILE = STATE_DIR / "last_state.json"
LOG_DIR = Path(os.environ.get("LIO_TUNE_LOG_DIR", ROOT / "tools" / "lio_tune" / "logs"))

FAST_SOURCE = ROOT / "envs" / "fastlio" / "src" / "fast_lio" / "config" / "mid360.yaml"
FAST_ACTIVE = ROOT / "envs" / "fastlio" / "install" / "fast_lio" / "share" / "fast_lio" / "config" / "mid360.yaml"
POINT_SOURCE = ROOT / "envs" / "pointlio" / "src" / "small_point_lio" / "config" / "mid360.yaml"
POINT_ACTIVE = ROOT / "envs" / "pointlio" / "install" / "small_point_lio" / "share" / "small_point_lio" / "config" / "mid360.yaml"
POINT_SIM = ROOT / "envs" / "sim_tools" / "pointlio_sim" / "config" / "mid360_sim.yaml"

LIDAR_IP = "192.168.1.137"
HOST_IP = "192.168.1.50"

REGISTRY = {
    "fastlio": {
        "label": "FAST-LIO",
        "node": "fastlio_mapping",
        "ros_node": "fastlio_mapping",
        "workspace": ROOT / "envs" / "fastlio",
        "package": "fast_lio",
        "executable": "fastlio_mapping",
        "configs": [FAST_ACTIVE, FAST_SOURCE],
        "active": FAST_ACTIVE,
    },
    "pointlio": {
        "label": "Point-LIO",
        "node": "small_point_lio_node",
        "ros_node": "small_point_lio",
        "workspace": ROOT / "envs" / "pointlio",
        "package": "small_point_lio",
        "executable": "small_point_lio_node",
        "configs": [POINT_ACTIVE, POINT_SOURCE],
        "active": POINT_ACTIVE,
    },
    "pointlio_sim": {
        "label": "Point-LIO (sim)",
        "node": "small_point_lio_node",
        "ros_node": "small_point_lio",
        "workspace": ROOT / "envs" / "pointlio",
        "package": "small_point_lio",
        "executable": "small_point_lio_node",
        "configs": [POINT_SIM, POINT_SOURCE],
        "active": POINT_SIM,
    },
}

SIM_ONLY = {"pointlio_sim"}
PARAM_MINIMUMS = {
    "point_filter_num": 1,
    "filter_size_surf": 1e-4,
    "filter_size_map": 1e-4,
    "space_downsample_leaf_size": 1e-4,
    "map_resolution": 1e-4,
}


def run_shell(cmd, timeout=10):
    return subprocess.run(
        ["bash", "-lc", cmd],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def _ros_shell(inner, timeout=10):
    cmd = (
        "set +u; "
        "unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX; "
        "source /opt/ros/humble/setup.bash; "
        f"source {ROOT}/scripts/setup_split.sh >/dev/null 2>&1; "
        f"{inner}"
    )
    return run_shell(cmd, timeout=timeout)


def detect_environment():
    """Check network, lidar reachability, driver topics and lower-board serial."""
    lines = []
    ok = True

    def good(text):
        lines.append(f"[ OK ] {text}")

    def bad(text):
        nonlocal ok
        ok = False
        lines.append(f"[FAIL] {text}")

    def warn(text):
        lines.append(f"[WARN] {text}")

    lines.append("=== 网络 ===")
    ip_result = run_shell("ip -br addr", timeout=5)
    ip_text = (ip_result.stdout or "") + (ip_result.stderr or "")
    host_lines = [line for line in ip_text.splitlines() if HOST_IP in line]
    usb_lines = [line for line in ip_text.splitlines() if "enx" in line]
    if host_lines:
        good(f"主机地址存在: {host_lines[0].strip()}")
    else:
        bad(f"没有主机地址 {HOST_IP}/24")
    if usb_lines:
        good(f"USB 网卡存在: {usb_lines[0].strip()}")
    else:
        warn("没有看到 enx 开头的 USB 网卡")

    lines.append("")
    lines.append("=== 雷达连通性 ===")
    ping_result = run_shell(f"ping -c 3 -W 1 {LIDAR_IP}", timeout=8)
    ping_text = (ping_result.stdout or "") + (ping_result.stderr or "")
    if ping_result.returncode == 0:
        good(f"ping {LIDAR_IP} 成功")
    else:
        bad(f"ping {LIDAR_IP} 失败")
        tail = " | ".join(line.strip() for line in ping_text.splitlines()[-2:] if line.strip())
        if tail:
            lines.append(f"       {tail}")

    neigh_result = run_shell(f"ip neigh show {LIDAR_IP}", timeout=3)
    neigh_text = (neigh_result.stdout or "").strip()
    if neigh_text:
        lines.append(f"[INFO] ARP: {neigh_text}")

    lines.append("")
    lines.append("=== ROS 驱动和点云 ===")
    topic_result = _ros_shell("ros2 topic list", timeout=12)
    topics = set(topic_result.stdout.split()) if topic_result.stdout else set()
    if "/livox/lidar" in topics:
        good("/livox/lidar 存在")
    else:
        bad("/livox/lidar 不存在（驱动未启动或环境未加载）")
    if "/livox/imu" in topics:
        good("/livox/imu 存在")
    else:
        warn("/livox/imu 不存在")

    if "/livox/lidar" in topics:
        type_result = _ros_shell("ros2 topic type /livox/lidar", timeout=5)
        lidar_type = (type_result.stdout or "").strip()
        if lidar_type:
            lines.append(f"[INFO] /livox/lidar 类型: {lidar_type}")
        data_result = _ros_shell(
            "timeout 4 ros2 topic echo /livox/lidar --once >/dev/null 2>&1", timeout=6
        )
        if data_result.returncode == 0:
            good("/livox/lidar 有实际消息")
        else:
            bad("/livox/lidar 存在但没有收到消息")

    proc_result = run_shell("pgrep -af '[/]livox_ros_drive'", timeout=3)
    proc_text = (proc_result.stdout or "").strip()
    if proc_text:
        good(f"Livox 驱动进程: {proc_text.splitlines()[0]}")
    else:
        warn("没有看到 Livox 驱动进程")

    lines.append("")
    lines.append("=== 串口 / 下位机 ===")
    if Path("/dev/ttyACM0").exists():
        good("/dev/ttyACM0 存在")
    else:
        warn("/dev/ttyACM0 不存在（仅真机下位机需要）")

    lines.append("")
    lines.append("=== 结论 ===")
    if ok:
        lines.append("[ OK ] 雷达网络、驱动和点云链路基本正常")
    else:
        lines.append("[FAIL] 至少有一项关键检查失败，请按上面的 FAIL 排查")
    return lines


def environment_report():
    for line in detect_environment():
        print(line)
    return ""


def ros_env(workspace, inner):
    return (
        "set +u; "
        "unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX; "
        "source /opt/ros/humble/setup.bash; "
        f"source {workspace}/install/setup.bash; "
        f"{inner}"
    )


def load_yaml(path):
    with open(path, "r") as f:
        return yaml.safe_load(f)


def save_yaml(path, data):
    with open(path, "w") as f:
        yaml.safe_dump(
            data,
            f,
            sort_keys=False,
            allow_unicode=True,
            default_flow_style=False,
        )


def root_key(data):
    for key, value in data.items():
        if isinstance(value, dict) and isinstance(value.get("ros__parameters"), dict):
            return key
    if isinstance(data.get("ros__parameters"), dict):
        return None
    raise ValueError("找不到 ros__parameters")


def params_of(data):
    key = root_key(data)
    if key is None:
        return data["ros__parameters"]
    return data[key]["ros__parameters"]


def iter_params(params, prefix=""):
    for key, value in params.items():
        path = f"{prefix}.{key}" if prefix else key
        if isinstance(value, dict):
            yield from iter_params(value, path)
        else:
            yield path, value


def find_param(params, dotted):
    node = params
    parts = dotted.split(".")
    for part in parts[:-1]:
        if not isinstance(node, dict) or part not in node:
            raise KeyError(dotted)
        node = node[part]
    if not isinstance(node, dict) or parts[-1] not in node:
        raise KeyError(dotted)
    return node, parts[-1]


def convert_value(old, text):
    if isinstance(old, bool):
        return text.strip().lower() in ("1", "true", "yes", "on")
    if isinstance(old, int) and not isinstance(old, bool):
        return int(text)
    if isinstance(old, float):
        return float(text)
    return text


def validate(key, value):
    if key in PARAM_MINIMUMS and value < PARAM_MINIMUMS[key]:
        raise ValueError(f"{key} 必须 >= {PARAM_MINIMUMS[key]}")


def processes_for(algo):
    node = REGISTRY[algo]["node"]
    out = subprocess.check_output(["ps", "-eo", "pid=,args="], text=True)
    found = []
    for line in out.splitlines():
        line = line.strip()
        if not line:
            continue
        pid, _, args = line.partition(" ")
        if node in args and "lio_tune.py" not in args and "ps -eo" not in args:
            found.append((int(pid), args))
    return found


def kill_processes(algo):
    procs = processes_for(algo)
    for pid, _ in procs:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
    deadline = time.time() + 3
    while time.time() < deadline:
        if not processes_for(algo):
            return
        time.sleep(0.2)
    for pid, _ in processes_for(algo):
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    time.sleep(0.3)


def node_running(algo):
    return bool(processes_for(algo))


def detect_algo():
    running = [a for a in REGISTRY if node_running(a)]
    if len(running) == 1:
        return running[0]
    return None


def topic_exists(workspace, topic):
    result = run_shell(
        ros_env(workspace, f"timeout 3 ros2 topic list 2>/dev/null"),
        timeout=6,
    )
    return topic in result.stdout.split()


def choose_algo(algo=None):
    if algo:
        return algo
    detected = detect_algo()
    if detected:
        return detected
    print("当前没有检测到 LIO 节点。可选：")
    for name, item in REGISTRY.items():
        print(f"  {name:12s} {item['label']}")
    return input("选择算法: ").strip()


def backup_configs(algo):
    REGISTRY[algo]["configs"]
    stamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")
    backups = {}
    for path in REGISTRY[algo]["configs"]:
        if not path.exists():
            continue
        bak = path.with_name(path.name + f".bak.{stamp}")
        shutil.copy2(path, bak)
        backups[str(path)] = str(bak)
    return backups


def restore_backups(backups):
    for original, backup in backups.items():
        if Path(backup).exists():
            shutil.copy2(backup, original)


def write_param(algo, key, text):
    active = REGISTRY[algo]["active"]
    if not active.exists():
        raise FileNotFoundError(active)

    first = load_yaml(active)
    params = params_of(first)
    holder, leaf = find_param(params, key)
    old = holder[leaf]
    value = convert_value(old, text)
    validate(key, value)

    backups = backup_configs(algo)
    for path in REGISTRY[algo]["configs"]:
        if not path.exists():
            continue
        data = load_yaml(path)
        p = params_of(data)
        h, l = find_param(p, key)
        h[l] = value
        save_yaml(path, data)

    state = {
        "algo": algo,
        "key": key,
        "old": old,
        "new": value,
        "backups": backups,
        "time": datetime.now().isoformat(),
    }
    STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    STATE_FILE.write_text(json.dumps(state, indent=2))
    return old, value, backups


def start_lio(algo, sim, dry_run=False):
    item = REGISTRY[algo]
    active = item["active"]
    sim = True if algo in SIM_ONLY else sim
    inner = (
        "exec ros2 run "
        f"{item['package']} {item['executable']} "
        "--ros-args "
        f"--params-file {active} "
        f"-p use_sim_time:={'true' if sim else 'false'}"
    )
    cmd = ros_env(item["workspace"], inner)
    log_path = LOG_DIR / f"{algo}_{datetime.now().strftime('%Y%m%d_%H%M%S')}.log"
    LOG_DIR.mkdir(parents=True, exist_ok=True)

    if dry_run:
        print("将执行:")
        print(cmd)
        print(f"日志: {log_path}")
        return True, log_path

    with open(log_path, "w") as log:
        subprocess.Popen(
            ["bash", "-lc", cmd],
            stdout=log,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            cwd=str(item["workspace"]),
        )

    deadline = time.time() + 15
    while time.time() < deadline:
        result = run_shell(
            ros_env(item["workspace"], "timeout 3 ros2 node list 2>/dev/null"),
            timeout=5,
        )
        if item["ros_node"] in result.stdout:
            odom = run_shell(
                ros_env(
                    item["workspace"],
                    "timeout 3 ros2 topic echo /Odometry --once >/dev/null 2>&1 && echo YES || echo NO",
                ),
                timeout=6,
            )
            if odom.stdout.strip() == "YES":
                print("节点已启动，/Odometry 正常")
            else:
                print("节点已启动，但暂未看到 /Odometry；请检查 TF 和雷达话题")
            return True, log_path
        time.sleep(0.5)
    return False, log_path


def restart(algo, sim=None, dry_run=False):
    item = REGISTRY[algo]
    if sim is None:
        sim = algo in SIM_ONLY or topic_exists(item["workspace"], "/clock")
    if not dry_run:
        print(f"停止 {item['label']} ...")
        kill_processes(algo)
        time.sleep(0.5)
    print(f"启动 {item['label']} (use_sim_time={str(sim).lower()}) ...")
    ok, log_path = start_lio(algo, sim, dry_run=dry_run)
    print(f"日志: {log_path}")
    print("启动成功" if ok else "启动失败，查看日志")
    return ok


def show_params(algo):
    item = REGISTRY[algo]
    active = item["active"]
    if not active.exists():
        raise FileNotFoundError(active)
    data = load_yaml(active)
    print(f"算法: {item['label']}")
    print(f"配置: {active}")
    print(f"节点: {item['node']}")
    print()
    for key, value in iter_params(params_of(data)):
        print(f"{key:38s} = {value}")


def list_algos():
    for name, item in REGISTRY.items():
        pids = [str(pid) for pid, _ in processes_for(name)]
        running = ",".join(pids) if pids else "未运行"
        print(f"{name:12s} {item['label']:16s} active={item['active']}")
        print(f"{'':12s} node={item['node']} pid={running}")


def interactive():
    algo = choose_algo()
    while True:
        item = REGISTRY[algo]
        print()
        print(f"=== LIO Tuner [{algo}] {item['label']} ===")
        print("1. 查看参数")
        print("2. 修改参数")
        print("3. 重启 LIO")
        print("4. 回滚上次修改")
        print("5. 切换算法")
        print("0. 退出")
        choice = input("选择: ").strip()
        try:
            if choice == "1":
                show_params(algo)
            elif choice == "2":
                key = input("参数名: ").strip()
                value = input("新值: ").strip()
                old, new, _ = write_param(algo, key, value)
                print(f"{key}: {old} -> {new}")
                if input("现在重启 LIO? [y/N]: ").strip().lower() == "y":
                    ok = restart(algo)
                    print("重启成功" if ok else "重启失败，查看日志")
            elif choice == "3":
                ok = restart(algo)
                print("重启成功" if ok else "重启失败，查看日志")
            elif choice == "4":
                rollback()
            elif choice == "5":
                algo = choose_algo()
            elif choice == "0":
                return
        except Exception as exc:
            print(f"错误: {exc}")


def rollback():
    if not STATE_FILE.exists():
        print("没有可回滚的修改")
        return
    state = json.loads(STATE_FILE.read_text())
    algo = state["algo"]
    restore_backups(state.get("backups", {}))
    print(f"已恢复配置: {state.get('key')} = {state.get('old')}")
    print("重启 LIO ...")
    ok = restart(algo)
    print("重启成功" if ok else "重启失败，查看日志")


def main():
    parser = argparse.ArgumentParser(description="LIO 调参并重启")
    sub = parser.add_subparsers(dest="cmd")

    sub.add_parser("list")

    p_show = sub.add_parser("show")
    p_show.add_argument("algo", choices=REGISTRY.keys())

    p_set = sub.add_parser("set")
    p_set.add_argument("algo", choices=REGISTRY.keys())
    p_set.add_argument("key")
    p_set.add_argument("value")
    p_set.add_argument("--restart", action="store_true")
    p_set.add_argument("--dry-run", action="store_true")
    p_set.add_argument("--sim", action="store_true", help="强制 use_sim_time=true")
    p_set.add_argument("--real", action="store_true", help="强制 use_sim_time=false")

    p_restart = sub.add_parser("restart")
    p_restart.add_argument("algo", choices=REGISTRY.keys())
    p_restart.add_argument("--dry-run", action="store_true")
    p_restart.add_argument("--sim", action="store_true", help="强制 use_sim_time=true")
    p_restart.add_argument("--real", action="store_true", help="强制 use_sim_time=false")

    sub.add_parser("rollback")

    p_record = sub.add_parser("record", help="录制 MID-360S 数据")
    p_record.add_argument("--mode", choices=["dual", "custom", "pointcloud2"], default="dual")
    p_record.add_argument("--duration")
    p_record.add_argument("--note", default="")
    p_record.add_argument("--out")
    p_record.add_argument("--start-driver", action="store_true", help="自动启动驱动（默认）")
    p_record.add_argument("--no-start-driver", action="store_true")

    p_algo = sub.add_parser("algorithm", help="用 bag 运行对比算法")
    p_algo.add_argument("algo", choices=["fastlio", "pointlio", "kiss", "glim"])
    p_algo.add_argument("bag")
    p_algo.add_argument("topic", nargs="?", default="/livox/lidar_pointcloud2")

    sub.add_parser("algorithms", help="检查算法集成状态")
    sub.add_parser("env", help="检查雷达 IP、驱动、点云和串口")

    args = parser.parse_args()
    if args.cmd is None:
        interactive()
        return

    if args.cmd == "record":
        if args.mode == "dual":
            cmd = [str(ROOT / "scripts" / "record_mid360s_dual.sh")]
            if args.no_start_driver:
                cmd.append("--no-start-driver")
            else:
                cmd.append("--start-driver")
        else:
            cmd = [str(ROOT / "scripts" / "record_mid360s.sh"),
                   "--mode", args.mode,
                   "--no-start-driver" if args.no_start_driver else "--start-driver"]
        if args.duration:
            cmd += ["--duration", args.duration]
        if args.note:
            cmd += ["--note", args.note]
        if args.out:
            cmd += ["--out", args.out]
        sys.exit(subprocess.run(cmd).returncode)

    if args.cmd == "algorithm":
        cmd = [str(ROOT / "scripts" / "run_algorithm.sh"), args.algo, args.bag]
        if args.algo in ("kiss", "glim"):
            cmd.append(args.topic)
        sys.exit(subprocess.run(cmd).returncode)

    if args.cmd == "algorithms":
        sys.exit(subprocess.run([str(ROOT / "scripts" / "check_algorithms.sh")]).returncode)

    if args.cmd == "env":
        environment_report()
        return

    if args.cmd == "list":
        list_algos()
        return

    algo = getattr(args, "algo", None)
    if args.cmd == "show":
        algo = algo or getattr(args, "algo", None) or choose_algo()
        show_params(algo)
        return

    if args.cmd == "set":
        algo = algo or choose_algo()
        if args.dry_run:
            old = find_param(params_of(load_yaml(REGISTRY[algo]["active"])), args.key)[0][args.key]
            new = convert_value(old, args.value)
            validate(args.key, new)
            print(f"{args.key}: {old} -> {new} (dry-run)")
            return
        old, new, backups = write_param(algo, args.key, args.value)
        print(f"{args.key}: {old} -> {new}")
        print(f"已写入: {', '.join(backups)}")
        if args.restart:
            ok = restart(algo, sim=True if args.sim else False if args.real else None)
            if not ok:
                restore_backups(backups)
                print("启动失败，已回滚配置")
                sys.exit(1)
            print("修改已生效")
        return

    if args.cmd == "restart":
        algo = algo or choose_algo()
        sim = True if args.sim else False if args.real else None
        ok = restart(algo, sim=sim, dry_run=args.dry_run)
        sys.exit(0 if ok else 1)

    if args.cmd == "rollback":
        rollback()


if __name__ == "__main__":
    main()
