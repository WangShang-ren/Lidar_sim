# 集成快照（供阅读）

`envs/` 不随 Git 分发，这里保留三个历史集成场景，方便只克隆仓库的人查看启动逻辑、示例参数和地图素材。快照不自动同步；修改它不会改变 `scripts/` 启动的程序。

| 快照目录 | 原名 | 运行与调试时应查看 |
|---|---|---|
| `fastlio_sim/` | `sim2026` | `envs/sim_tools/sim2026/` |
| `pointlio_sim/` | `cod26_sim` | `envs/sim_tools/pointlio_sim/` |
| `mid360s_driver/` | `livox_ws` | `envs/livox_mid360s/` |

日常运行从根目录的 `scripts/` 进入。要复制可运行环境，按 [迁移说明](../docs/15_TUTORIAL_MIGRATION.md) 携带工作区源码；不要用快照覆盖本机运行目录。
