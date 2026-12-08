#!/usr/bin/env python3
"""PyQt5 window for LIO tuning + starting the MID-360S driver/RViz."""

import contextlib
import io
import shlex
import sys
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOL_DIR))

from PyQt5.QtCore import QProcess, Qt, QThread, pyqtSignal
from PyQt5.QtWidgets import (
    QApplication,
    QCheckBox,
    QComboBox,
    QFileDialog,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMainWindow,
    QMessageBox,
    QPlainTextEdit,
    QPushButton,
    QTableWidget,
    QTableWidgetItem,
    QVBoxLayout,
    QWidget,
)

import lio_tune as lt

ROOT = lt.ROOT


class Worker(QThread):
    log = pyqtSignal(str)
    done = pyqtSignal(bool, str)

    def __init__(self, fn, *args, **kwargs):
        super().__init__()
        self.fn = fn
        self.args = args
        self.kwargs = kwargs

    def run(self):
        buf = io.StringIO()
        try:
            with contextlib.redirect_stdout(buf):
                result = self.fn(*self.args, **self.kwargs)
        except Exception as exc:
            buf.write(f"\n[错误] {exc}\n")
            self.log.emit(buf.getvalue())
            self.done.emit(False, str(exc))
            return
        self.log.emit(buf.getvalue())
        self.done.emit(True, str(result))


class LioTunerWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("LIO Tuner")
        self.resize(940, 760)

        self.ros_process = None
        self.sim_process = None
        self.record_process = None
        self.algorithm_process = None
        self.check_process = None
        self.worker = None

        self.algo_combo = QComboBox()
        for name, item in lt.REGISTRY.items():
            self.algo_combo.addItem(item["label"], name)

        self.show_btn = QPushButton("查看参数")
        self.start_ros_btn = QPushButton("启动雷达+RViz")
        self.stop_ros_btn = QPushButton("停止雷达+RViz")
        self.start_fastlio_btn = QPushButton("启动 FAST-LIO 仿真")
        self.start_pointlio_btn = QPushButton("启动 Point-LIO 仿真")
        self.stop_all_btn = QPushButton("停止全部")
        self.restart_lio_btn = QPushButton("重启 LIO")
        self.stop_lio_btn = QPushButton("停止 LIO")
        self.rollback_btn = QPushButton("回滚")

        # Data recording controls
        self.record_note = QLineEdit()
        self.record_note.setPlaceholderText("采集备注，例如 field loop / dynamic scene")
        self.record_dual_btn = QPushButton("录制双数据")
        self.record_custom_btn = QPushButton("录制 CustomMsg")
        self.record_pc2_btn = QPushButton("录制 PointCloud2")
        self.stop_record_btn = QPushButton("停止录制")
        self.record_rviz_check = QCheckBox("录制时看 RViz")
        self.record_rviz_check.setChecked(True)
        self.check_environment_btn = QPushButton("检测雷达/环境")

        # Algorithm comparison controls
        self.bag_algo_combo = QComboBox()
        self.bag_algo_combo.addItem("KISS-ICP", "kiss")
        self.bag_algo_combo.addItem("GLIM", "glim")
        self.bag_algo_combo.addItem("DLIO", "dlio")
        self.bag_algo_combo.addItem("FAST-LIO bag", "fastlio")
        self.bag_algo_combo.addItem("Point-LIO bag", "pointlio")
        self.bag_edit = QLineEdit()
        self.bag_edit.setPlaceholderText("bag 目录；输入 - 使用实时雷达")
        self.bag_browse_btn = QPushButton("选择")
        self.topic_edit = QLineEdit("/livox/lidar_pointcloud2")
        self.topic_edit.setToolTip("KISS/GLIM 的点云话题；双录 bag 用 /livox/lidar_pointcloud2")
        self.run_algorithm_btn = QPushButton("运行/实时")
        self.stop_algorithm_btn = QPushButton("停止算法")
        self.check_algorithms_btn = QPushButton("检查算法")

        self.sim_check = QCheckBox("use_sim_time")

        self.table = QTableWidget(0, 2)
        self.table.setHorizontalHeaderLabels(["参数", "当前值"])
        self.table.horizontalHeader().setStretchLastSection(True)
        self.table.setEditTriggers(QTableWidget.NoEditTriggers)
        self.table.setSelectionBehavior(QTableWidget.SelectRows)

        self.value_edit = QLineEdit()
        self.value_edit.setPlaceholderText("选择上方参数后输入新值")

        self.apply_btn = QPushButton("应用")
        self.apply_restart_btn = QPushButton("应用+重启")

        self.log_edit = QPlainTextEdit()
        self.log_edit.setReadOnly(True)
        self.log_edit.setMaximumBlockCount(3000)

        self._build_layout()
        self._connect()

        self.algo_combo.currentIndexChanged.connect(self.refresh_params)
        self.refresh_params()
        self.log("启动完成。选择算法后即可调参。")

    def _build_layout(self):
        central = QWidget()
        self.setCentralWidget(central)

        top = QHBoxLayout()
        top.addWidget(QLabel("LIO 调参:"))
        top.addWidget(self.algo_combo)
        top.addWidget(self.show_btn)
        top.addStretch(1)
        top.addWidget(self.sim_check)

        ros_row = QHBoxLayout()
        ros_row.addWidget(self.start_ros_btn)
        ros_row.addWidget(self.stop_ros_btn)
        ros_row.addWidget(self.check_environment_btn)

        sim_row = QHBoxLayout()
        sim_row.addWidget(self.start_fastlio_btn)
        sim_row.addWidget(self.start_pointlio_btn)
        sim_row.addWidget(self.stop_all_btn)

        lio_row = QHBoxLayout()
        lio_row.addWidget(self.restart_lio_btn)
        lio_row.addWidget(self.stop_lio_btn)
        lio_row.addWidget(self.rollback_btn)

        record_row = QHBoxLayout()
        record_row.addWidget(QLabel("数据录制:"))
        record_row.addWidget(self.record_dual_btn)
        record_row.addWidget(self.record_custom_btn)
        record_row.addWidget(self.record_pc2_btn)
        record_row.addWidget(self.record_rviz_check)
        record_row.addWidget(self.stop_record_btn)

        record_note_row = QHBoxLayout()
        record_note_row.addWidget(QLabel("备注:"))
        record_note_row.addWidget(self.record_note, 1)

        algorithm_row = QHBoxLayout()
        algorithm_row.addWidget(QLabel("对比算法:"))
        algorithm_row.addWidget(self.bag_algo_combo)
        algorithm_row.addWidget(self.bag_edit, 1)
        algorithm_row.addWidget(self.bag_browse_btn)
        algorithm_row.addWidget(self.run_algorithm_btn)
        algorithm_row.addWidget(self.stop_algorithm_btn)
        algorithm_row.addWidget(self.check_algorithms_btn)

        topic_row = QHBoxLayout()
        topic_row.addWidget(QLabel("点云话题:"))
        topic_row.addWidget(self.topic_edit, 1)

        edit_row = QHBoxLayout()
        edit_row.addWidget(self.value_edit)
        edit_row.addWidget(self.apply_btn)
        edit_row.addWidget(self.apply_restart_btn)

        layout = QVBoxLayout(central)
        layout.addLayout(top)
        layout.addLayout(ros_row)
        layout.addLayout(sim_row)
        layout.addLayout(lio_row)
        layout.addLayout(record_row)
        layout.addLayout(record_note_row)
        layout.addLayout(algorithm_row)
        layout.addLayout(topic_row)
        layout.addWidget(self.table, 1)
        layout.addLayout(edit_row)
        layout.addWidget(QLabel("日志:"))
        layout.addWidget(self.log_edit, 1)

    def _connect(self):
        self.show_btn.clicked.connect(self.refresh_params)
        self.start_ros_btn.clicked.connect(self.start_ros)
        self.stop_ros_btn.clicked.connect(self.stop_ros)
        self.start_fastlio_btn.clicked.connect(self.start_fastlio)
        self.start_pointlio_btn.clicked.connect(self.start_pointlio)
        self.stop_all_btn.clicked.connect(self.stop_all)
        self.restart_lio_btn.clicked.connect(self.restart_lio)
        self.stop_lio_btn.clicked.connect(self.stop_lio)
        self.rollback_btn.clicked.connect(self.rollback)
        self.record_dual_btn.clicked.connect(lambda: self.start_record("dual"))
        self.record_custom_btn.clicked.connect(lambda: self.start_record("custom"))
        self.record_pc2_btn.clicked.connect(lambda: self.start_record("pointcloud2"))
        self.stop_record_btn.clicked.connect(self.stop_record)
        self.check_environment_btn.clicked.connect(self.check_environment)
        self.bag_browse_btn.clicked.connect(self.choose_bag)
        self.run_algorithm_btn.clicked.connect(self.start_algorithm)
        self.stop_algorithm_btn.clicked.connect(self.stop_algorithm)
        self.check_algorithms_btn.clicked.connect(self.check_algorithms)
        self.apply_btn.clicked.connect(lambda: self.apply_param(False))
        self.apply_restart_btn.clicked.connect(lambda: self.apply_param(True))
        self.table.itemSelectionChanged.connect(self.selection_changed)

    def algo(self):
        return self.algo_combo.currentData()

    def refresh_params(self):
        algo = self.algo()
        try:
            data = lt.load_yaml(lt.REGISTRY[algo]["active"])
            params = dict(lt.iter_params(lt.params_of(data)))
        except Exception as exc:
            self.log(f"[错误] 读取配置失败: {exc}")
            return

        self.table.setRowCount(0)
        for key, value in params.items():
            row = self.table.rowCount()
            self.table.insertRow(row)
            self.table.setItem(row, 0, QTableWidgetItem(key))
            self.table.setItem(row, 1, QTableWidgetItem(str(value)))
        self.log(f"已加载 {algo} 参数: {lt.REGISTRY[algo]['active']}")

    def selection_changed(self):
        row = self.table.currentRow()
        if row < 0:
            return
        key_item = self.table.item(row, 0)
        value_item = self.table.item(row, 1)
        if key_item and value_item:
            self.value_edit.setText(value_item.text())
            self.value_edit.setToolTip(key_item.text())

    def current_key(self):
        row = self.table.currentRow()
        if row < 0:
            return None
        item = self.table.item(row, 0)
        return item.text() if item else None

    def log(self, text):
        self.log_edit.appendPlainText(text)

    def start_ros(self):
        if self.ros_process is not None and self.ros_process.state() == QProcess.Running:
            self.log("ROS 已经在运行")
            return
        if self.sim_process is not None and self.sim_process.state() == QProcess.Running:
            self.log("请先停止仿真，再启动真实雷达")
            return
        if self.record_process is not None and self.record_process.state() == QProcess.Running:
            self.log("录制进行中，请先停止录制")
            return
        cmd = (
            "set +u; "
            "unset AMENT_CURRENT_PREFIX COLCON_CURRENT_PREFIX; "
            f"exec {ROOT}/envs/livox_mid360s/run_mid360s_rviz.sh"
        )
        self.ros_process = QProcess(self)
        self.ros_process.setProcessChannelMode(QProcess.MergedChannels)
        self.ros_process.readyReadStandardOutput.connect(self._ros_output)
        self.ros_process.finished.connect(self._ros_finished)
        self.ros_process.start("bash", ["-lc", cmd])
        self.log("正在启动 MID360s 驱动 + RViz ...")

    def _ros_output(self):
        if self.ros_process:
            data = bytes(self.ros_process.readAllStandardOutput()).decode("utf-8", "replace")
            if data.strip():
                self.log(data.rstrip())

    def _ros_finished(self, code, status):
        self.log(f"ROS 进程结束: exit_code={code}, status={status}")

    def stop_ros(self):
        if self.ros_process is not None:
            self.ros_process.terminate()
            self.ros_process.waitForFinished(2000)
            self.ros_process.kill()
            self.ros_process = None
        import subprocess

        subprocess.run(["pkill", "-x", "livox_ros_drive"], capture_output=True)
        subprocess.run(["pkill", "-x", "rviz2"], capture_output=True)
        self.log("已停止雷达驱动和 RViz")

    def start_fastlio(self):
        self.start_sim_script(str(ROOT / "scripts" / "run_fastlio_2026.sh"))

    def start_pointlio(self):
        self.start_sim_script(str(ROOT / "scripts" / "run_pointlio_2026.sh"))

    def start_sim_script(self, script):
        if self.ros_process is not None and self.ros_process.state() == QProcess.Running:
            self.log("请先停止雷达+RViz，再启动仿真")
            return
        if self.sim_process is not None and self.sim_process.state() == QProcess.Running:
            self.log("仿真已经在运行，请先停止全部")
            return
        if self.record_process is not None and self.record_process.state() == QProcess.Running:
            self.log("录制进行中，请先停止录制")
            return
        if self.algorithm_process is not None and self.algorithm_process.state() == QProcess.Running:
            self.log("算法运行中，请先停止算法")
            return
        cmd = f"exec {script}"
        self.sim_process = QProcess(self)
        self.sim_process.setProcessChannelMode(QProcess.MergedChannels)
        self.sim_process.readyReadStandardOutput.connect(self._sim_output)
        self.sim_process.finished.connect(self._sim_finished)
        self.sim_process.start("bash", ["-lc", cmd])
        self.log(f"正在启动仿真: {script}")

    def _sim_output(self):
        if self.sim_process:
            data = bytes(self.sim_process.readAllStandardOutput()).decode("utf-8", "replace")
            if data.strip():
                self.log(data.rstrip())

    def _sim_finished(self, code, status):
        self.log(f"仿真进程结束: exit_code={code}, status={status}")

    def stop_sim(self):
        if self.sim_process is not None:
            self.sim_process.terminate()
            self.sim_process.waitForFinished(3000)
            self.sim_process.kill()
            self.sim_process = None
        import subprocess
        for name in [
            "gzserver", "gzclient", "fastlio_mapping", "small_point_lio",
            "map_server", "controller_serv", "smoother_server",
            "planner_server", "behavior_server", "bt_navigator",
            "waypoint_follow", "velocity_smooth", "lifecycle_manag",
            "static_transfor", "rviz2",
        ]:
            subprocess.run(["pkill", "-x", name], capture_output=True)
        self.log("已停止仿真进程")

    def stop_all(self):
        self.stop_record()
        self.stop_algorithm()
        self.stop_ros()
        self.stop_sim()
        if self.check_process is not None and self.check_process.state() == QProcess.Running:
            self.check_process.terminate()
            self.check_process.waitForFinished(1000)
            self.check_process = None
        self.log("已停止全部")

    def check_environment(self):
        self._start_worker(self._task_environment)

    def _task_environment(self):
        return lt.environment_report()

    def choose_bag(self):
        path = QFileDialog.getExistingDirectory(self, "选择 bag 目录", str(ROOT / "bags"))
        if path:
            self.bag_edit.setText(path)

    def start_record(self, mode):
        if self.record_process is not None and self.record_process.state() == QProcess.Running:
            self.log("录制已经在运行")
            return
        if self.sim_process is not None and self.sim_process.state() == QProcess.Running:
            self.log("请先停止仿真，再录制真实雷达数据")
            return
        if self.algorithm_process is not None and self.algorithm_process.state() == QProcess.Running:
            self.log("请先停止算法，再开始录制")
            return
        if self.ros_process is not None and self.ros_process.state() == QProcess.Running:
            self.log("请先停止“雷达+RViz”，再启动录制；双录脚本需要 CustomMsg 驱动")
            return

        note = self.record_note.text().strip()
        if mode == "dual":
            script = ROOT / "scripts" / "record_mid360s_dual.sh"
            args = ["--start-driver"]
        else:
            script = ROOT / "scripts" / "record_mid360s.sh"
            args = ["--mode", mode, "--start-driver"]
        if note:
            args += ["--note", note]
        if self.record_rviz_check.isChecked():
            if mode == "dual":
                args.append("--rviz")
            else:
                self.log("RViz 预览需要“录制双数据”；本次录制不会自动开 RViz")

        cmd = "exec " + shlex.join([str(script), *args])
        self.record_process = QProcess(self)
        self.record_process.setProcessChannelMode(QProcess.MergedChannels)
        self.record_process.readyReadStandardOutput.connect(self._record_output)
        self.record_process.finished.connect(self._record_finished)
        self.record_process.start("bash", ["-lc", cmd])
        self.log(f"开始录制({mode})：日志会显示在下方；停止请点“停止录制”或 Ctrl+C")

    def _record_output(self):
        if self.record_process:
            data = bytes(self.record_process.readAllStandardOutput()).decode("utf-8", "replace")
            if data.strip():
                self.log(data.rstrip())

    def _record_finished(self, code, status):
        self.log(f"录制进程结束: exit_code={code}, status={status}")
        self.record_process = None

    def stop_record(self):
        if self.record_process is not None:
            self.record_process.terminate()
            self.record_process.waitForFinished(3000)
            if self.record_process is not None:
                self.record_process.kill()
                self.record_process = None
            self.log("已停止录制")
        else:
            self.log("当前没有录制进程")

    def start_algorithm(self):
        algo = self.bag_algo_combo.currentData()
        bag = self.bag_edit.text().strip()
        topic = self.topic_edit.text().strip() or "/livox/lidar_pointcloud2"
        if not bag:
            bag = "-"
        live = bag == "-"
        if live and topic == "/livox/lidar_pointcloud2":
            # "启动雷达+RViz" starts the PointCloud2 driver on /livox/lidar.
            # The bridge topic only exists while dual recording is running.
            topic = "/livox/lidar"
            self.topic_edit.setText(topic)
            self.log("实时模式自动切换点云话题为 /livox/lidar")
        if live and algo in ("fastlio", "pointlio"):
            QMessageBox.warning(self, "提示", "FAST-LIO/Point-LIO 实时运行请用顶部“启动雷达+RViz”或仿真入口；对比算法实时模式仅支持 KISS-ICP/GLIM")
            return
        if not live and not Path(bag).exists():
            QMessageBox.warning(self, "提示", f"bag 不存在:\n{bag}")
            return
        if self.record_process is not None and self.record_process.state() == QProcess.Running:
            self.log("录制进行中，先停止录制再运行算法")
            return
        if self.sim_process is not None and self.sim_process.state() == QProcess.Running:
            self.log("请先停止仿真，再回放 bag")
            return
        if (not live) and self.ros_process is not None and self.ros_process.state() == QProcess.Running:
            self.log("请先停止“雷达+RViz”，再回放 bag")
            return
        if self.algorithm_process is not None and self.algorithm_process.state() == QProcess.Running:
            self.log("算法已经在运行")
            return

        args = [algo, bag]
        if algo in ("kiss", "glim", "dlio"):
            args.append(topic)
        cmd = "exec " + shlex.join([str(ROOT / "scripts" / "run_algorithm.sh"), *args])
        self.algorithm_process = QProcess(self)
        self.algorithm_process.setProcessChannelMode(QProcess.MergedChannels)
        self.algorithm_process.readyReadStandardOutput.connect(self._algorithm_output)
        self.algorithm_process.finished.connect(self._algorithm_finished)
        self.algorithm_process.start("bash", ["-lc", cmd])
        mode = "实时雷达" if live else f"bag={bag}"
        self.log(f"运行算法: {algo}, {mode}, topic={topic if algo in ('kiss','glim','dlio') else 'n/a'}")

    def _algorithm_output(self):
        if self.algorithm_process:
            data = bytes(self.algorithm_process.readAllStandardOutput()).decode("utf-8", "replace")
            if data.strip():
                self.log(data.rstrip())

    def _algorithm_finished(self, code, status):
        self.log(f"算法进程结束: exit_code={code}, status={status}")
        self.algorithm_process = None

    def stop_algorithm(self):
        if self.algorithm_process is not None:
            self.algorithm_process.terminate()
            self.algorithm_process.waitForFinished(3000)
            if self.algorithm_process is not None:
                self.algorithm_process.kill()
                self.algorithm_process = None
            import subprocess
            for name in ["kiss_icp_node", "glim_rosnode", "fastlio_mapping", "small_point_lio"]:
                subprocess.run(["pkill", "-x", name], capture_output=True)
            self.log("已停止算法")
        else:
            self.log("当前没有算法进程")

    def check_algorithms(self):
        if self.check_process is not None and self.check_process.state() == QProcess.Running:
            self.log("算法检查正在运行")
            return
        self.check_process = QProcess(self)
        self.check_process.setProcessChannelMode(QProcess.MergedChannels)
        self.check_process.readyReadStandardOutput.connect(self._check_output)
        self.check_process.finished.connect(self._check_finished)
        self.check_process.start("bash", ["-lc", "exec " + shlex.quote(str(ROOT / "scripts" / "check_algorithms.sh"))])
        self.log("检查算法集成状态...")

    def _check_output(self):
        if self.check_process:
            data = bytes(self.check_process.readAllStandardOutput()).decode("utf-8", "replace")
            if data.strip():
                self.log(data.rstrip())

    def _check_finished(self, code, status):
        self.log(f"算法检查结束: exit_code={code}, status={status}")
        self.check_process = None

    def restart_lio(self):
        algo = self.algo()
        sim = True if self.sim_check.isChecked() else None
        self._start_worker(self._task_restart, algo, sim)

    def stop_lio(self):
        algo = self.algo()
        lt.kill_processes(algo)
        self.log(f"已停止 {lt.REGISTRY[algo]['label']}")

    def apply_param(self, restart):
        key = self.current_key()
        value = self.value_edit.text().strip()
        if not key or not value:
            QMessageBox.warning(self, "提示", "请先选择参数并输入值")
            return
        algo = self.algo()
        sim = True if self.sim_check.isChecked() else None
        self._start_worker(self._task_set, algo, key, value, restart, sim)

    def rollback(self):
        self._start_worker(self._task_rollback)

    def _task_set(self, algo, key, value, restart, sim):
        old, new, backups = lt.write_param(algo, key, value)
        print(f"{key}: {old} -> {new}")
        if restart:
            ok = lt.restart(algo, sim=sim)
            print("重启成功" if ok else "重启失败")
        return ""

    def _task_restart(self, algo, sim):
        return lt.restart(algo, sim=sim)

    def _task_rollback(self):
        lt.rollback()
        return ""

    def _start_worker(self, fn, *args):
        if self.worker is not None and self.worker.isRunning():
            self.log("已有任务在运行")
            return
        self.worker = Worker(fn, *args)
        self.worker.log.connect(self.log)
        self.worker.done.connect(self._task_done)
        self.worker.start()

    def _task_done(self, ok, _message):
        self.worker = None
        self.refresh_params()

    def closeEvent(self, event):
        for proc in (self.ros_process, self.sim_process, self.record_process,
                     self.algorithm_process, self.check_process):
            if proc is not None and proc.state() == QProcess.Running:
                proc.terminate()
                proc.waitForFinished(1500)
                proc.kill()
        event.accept()


def main():
    app = QApplication(sys.argv)
    window = LioTunerWindow()
    window.show()
    sys.exit(app.exec_())


if __name__ == "__main__":
    main()
