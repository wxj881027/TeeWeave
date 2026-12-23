# 安装和管理 Mod

将 `twctl.exe` 与开发客户端放在同一目录。配置、权限和私有数据都放在该目录下的 `TeeWeave/`，每个客户端副本独立管理。管理器不执行脚本或 DLL。启动后运行 `twctl list` 检查已发现的包，`twctl info <id>` 查看具体信息。列表中的“可加载”表示通过目录、权限和依赖检查。真正启动时还会校验接口版本、入口及构建标识。

## 单文件脚本

将 UTF-8 源码存为 `TeeWeave/mods/speed.luau` 即可使用。默认 ID 为小写文件名去掉扩展名。文件名无法直接用作 ID 时生成稳定的 `local.` 标识。需要自定义身份、声明依赖或申请特殊权限时，在文件顶部按需加入单行注释。

```lua
-- id=sample.speed
-- name=速度显示
-- version=1.0
-- default=1
```

可选字段 `requires`、`permissions`、`replaces` 都使用逗号分隔。例如 `-- requires=sample.stats` 和 `-- replaces=scoreboard`。ID 和槽位限 64 个小写 ASCII 字母、数字、点、横线或下划线。权限名限 96 个字符。首尾不能是点，不能包含连续两个点。重复 ID、循环依赖及缺失依赖会阻止相关 Mod 加载，其他 Mod 仍可运行。

## 包目录

将清单与入口文件放在同一个直接子目录，例如 `TeeWeave/mods/example/manifest.ini` 和 `TeeWeave/mods/example/Example.dll`。

```ini
[mod]
id=sample.provider
name=示例服务
version=1.0
library=Example.dll
```

脚本包将 `library=Example.dll` 换为 `script=main.luau`，此时元数据全部写入清单。文件名只能指向本目录，不能带路径。清单可指定 `default=0` 让玩家自行启用。使用构建专属接口时设置 `build` 为准确的宿主构建标识。

第三方语言运行时必须单独安装、信任和启用。脚本包在清单中指定 `runtime=sample.runtime`、`requires=sample.runtime` 和对应的 UTF-8 脚本入口。该脚本还需获得 `runtime.sample.runtime` 授权。运行时的隔离保证取决于提供者。

## 游戏内管理

按 F1 输入 `tw_settings`，收起控制台。选中脚本，用左右箭头切换权限。点 **查看并授权**，逐项核对请求。确认时若脚本文件已经变化，旧确认会失效。在同一位置可以撤销。宿主在帧边界重建受影响的实例，撤销不会收回已经发送的聊天消息。

管理页也能禁用、启用、选择替换组件与恢复原版。点 **刷新目录** 或输入 `tw_scan` 发现新增、修改或移走的 Mod。故障脚本停止后切换其他无关 Mod 不会重试。修改代码再刷新，或使用 `tw_reload` 强制重启全部普通实例。只有脚本的权限可以在界面内授予，原生 DLL 须由玩家在终端单独信任。没有主动信任的 DLL 不会由加载器执行。

## CMD 操作示例

```bat
twctl list
twctl info sample.provider
twctl enable sample.provider
twctl trust sample.provider
twctl grant sample.widget runtime.sample.runtime
twctl deny sample.widget runtime.sample.runtime
twctl select scoreboard sample.board
twctl select scoreboard original
twctl select scoreboard auto
twctl revoke sample.provider
twctl disable sample.provider
```

- 原生 DLL 可以直接访问私人文件、网络和其他进程内数据。先独立核对来源与文件摘要，再输入 `TRUST` 确认。非交互调用必须使用 `twctl trust <id> <完整 SHA-256>`。摘要只区分文件内容，无法证明作者身份或代码安全。依赖建议静态链接，宿主不会主动将 Mod 目录加入 DLL 搜索路径。
- 脚本只能获得清单中声明或其运行时所要求的权限。授权和原生信任按 ID 与内容摘要记录，文件变化后须重新核对。私有存储也按 ID 与内容摘要隔离。每个脚本最多 128 个键，编码前约 64 KiB，包含索引开销。脚本升级不会自动继承旧脚本的私有数据。
- 同一槽位只有一个可用候选时自动选择。出现多个候选时沿用有效的显式选择，否则使用原版。已选提供者不可用时回到原版。指定 `original` 固定原版，`auto` 清除偏好。
- 修改后重启客户端最稳妥。撤销信任或禁用不会强制终止正在运行的 DLL。图形后端的特殊要求见 [后端接入说明](../backend/README.md)。
