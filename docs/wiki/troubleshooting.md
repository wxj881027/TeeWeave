# 插件没有生效怎么办

先按 F1 执行 `tw_list`。记住插件 ID，找到它的状态和最早一条错误。只改一个因素，再刷新观察结果。改动前保留一份备份在 mods 目录外。

## 按现象排查

| 现象 | 先检查 | 下一步 |
| --- | --- | --- |
| F1 提示找不到 `tw_settings` | 启动的可执行文件 | 运行体验包里的 `TeeWeave.exe`，确认客户端包含宿主 |
| 列表里完全没有文件 | 路径和扩展名 | 从管理页「打开目录」，检查 `.luau.txt`、ZIP 未解压或多一层目录 |
| `disabled` | 本地启用偏好 | 输入 `tw_enable 实际ID`，不要填显示名称或路径 |
| 两个副本都不能用 | 重复 ID | 移走旧版或备份，再扫描。只改文件名不一定改变头部 ID |
| `missing or unavailable dependency` | 缺少提供者或提供者故障 | 先找到消息中点名的 ID，并解决它的加载问题 |
| 插件运行中却没有选项 | 是否声明参数或订阅 `settings.draw` | 确认 `tw_api` 中有 `options.slider`。检查作者有没有把参数暴露出来 |
| `attempt to index nil` | 变量为空或接口不存在 | 看报错行左侧对象，核对 `tw_api`、加载顺序和直接依赖 |
| `unknown service` 或 `cannot subscribe` | 名称拼写和 `requires` | 找到提供者，检查事件与函数是否混用 |
| `permission denied` | 是否声明且获得授权 | 在宿主页面核对用途。能在未授权时降级的功能应先调用 `weave.allowed` |
| `argument type/count mismatch` | 参数数量、顺序和类型 | 例如 `draw.rect` 需要六个数字，颜色也是数值 |
| `execution budget exceeded` | 死循环、大范围地图遍历或大量同步调用 | 增加退出条件，拆成每帧一小批，避免每帧反复加载 |
| `memory budget exceeded` | 持续增长的表、缓存和闭包 | 限制历史条数，复用缓冲区，离开地图时清空 |
| 看不到 `overlay.draw` | 正在管理页或权限弹窗 | 回普通主菜单再试。收起控制台 |
| 看不到 `hud.draw` | 没进入地图、`cl_showhud` 被关掉或没有角色 | 检查原版 HUD 开关以及 `player[8]`，不要把世界坐标直接当作 HUD 坐标 |
| 分身小窗没有出现 | 另一条连接是否已经入图、出生 | 确认 `mini.view` 已启用、原版 HUD 可见，并等待有效快照 |
| 关闭统计后 HUD 也消失 | 消费脚本依赖提供者 | 重新启用 `freeze.stats`。只想换样式时调整 `freeze.hud` |
| 参数看起来没有保存 | 文件有无变化、存储是否可写 | 保持文件内容不变再测。确认未占满键数或容量 |
| DLL 新版本加载不了 | 位数、依赖 DLL、摘要、ABI 和 `build` | 退出客户端，核对编译目标和清单，再独立决定是否信任 |
| 更换后端后启动失败 | 后端与构建是否匹配 | 退出客户端。在同目录 CMD 执行 `twctl.exe select backend original`，必要时把该包移出 mods |

## 读懂第一条错误

例如下面这一行是教学示意。实际措辞和前缀以客户端输出为准。

```text
[learn.speed] hud.draw ... my_speed.luau:18: attempt to perform arithmetic on nil
```

先定位 ID，再找事件名、行号和错误原文。这里是 HUD 中有人拿空值做算术。找到第 18 行用到的每个值，核对是否先检查了 `player[8]`，以及数组下标是否写错。修好后按 Ctrl+S，运行 `tw_scan`。脚本因错误停止且内容未变时，单纯刷新未必重试，可用 `tw_reload` 强制重启。

## 常用命令放在哪里输入

以下命令在游戏里按 F1 输入。表里的 ID 用实际插件 ID 替换。

| 命令 | 用途 |
| --- | --- |
| `tw_settings` | 打开管理页 |
| `tw_options mini.view` | 进入已运行小窗的设置页 |
| `tw_list` | 显示版本、实际状态和各槽位选择 |
| `tw_scan` | 新增、修改、移除文件后增量刷新 |
| `tw_reload` | 重新启动普通 Mod，丢失未保存状态 |
| `tw_enable example.comet` | 启用拖尾 |
| `tw_disable example.comet` | 停用拖尾 |
| `tw_api` | 导出当前服务文档与 Luau 类型 |

这些示例在可执行文件同目录的 Windows CMD 执行。命令行工具读取安装包和本地策略。它不会执行插件，运行时的失败仍要回到 F1 日志确认。

```bat
twctl.exe list
twctl.exe info mini.view
twctl.exe disable mini.view
twctl.exe enable mini.view
twctl.exe select scoreboard original
twctl.exe select map auto
```

## 报告问题时带什么

提供系统和图形后端、`tw_list` 中的产品与构建信息、最小插件组合、复现顺序、预期和实际现象、带行号的第一条日志。截图先检查玩家姓名、聊天和个人信息。不要提交私人存档、授权文件或账号凭据。
