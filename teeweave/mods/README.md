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

按 F1 输入 `tw_settings`，收起控制台。按 Ctrl+F 搜名称、ID、来源、类别、标签和可调项。未启用时先读功能、用法、按键及参数预览。启用后在「使用与设置」调节参数、绑定动作或输入文本。遇到按键冲突，请选空闲键，或按提示确认临时覆盖。禁用后插件不再接收动作。

- 点击「启用」时，如果尚有未确认的能力，宿主会列出请求。必需项随启用确认，可选项可以留空，取消不会提交本次选择。在「权限与数据」可重新检查或撤销。确认前会重新核对文件，文件已改变则旧确认失效。撤销会让受影响的实例在帧边界重新检查，不会收回已发送的消息。
- DLL 要在客户端单独核对完整摘要并勾选信任，再确认运行。撤销信任会禁用插件。已经装入的渲染后端需要重启才能停用。不要信任来路不明的 DLL。
- 升级后，在「权限与数据 → 查找旧版数据」选择来源和要导入的项目。兼容参数会覆盖相应值。按键和私人数据只允许同 ID 单独选择，保留现有绑定和私人记录。不同 ID 仅支持作者列出的兼容参数映射。授权不会随数据迁移。
- 「依赖与替换」可选择接管组件的插件或恢复原版。点「刷新」或执行 `tw_scan` 发现新增、修改或移走的 Mod。故障脚本停止后切换无关 Mod 不会重试。修改代码再刷新，或用 `tw_reload` 强制重启普通实例。

## 为玩家声明用法和动作

单文件脚本仍可省略元数据。公开发布时建议在首个空行前描述功能，避免玩家先运行代码才能知道它做什么。下面的动作示例只订阅本插件的绑定。进入游戏后每次按下打印一条日志。

```luau
-- id=sample.ping
-- name=按键入门
-- version=1.0.0
-- default=0
-- author=示例作者
-- category=练习与保护
-- description=在游戏日志中显示一次按键提示。
-- usage=启用后给「打印提示」绑定空闲键，进入地图按一下，再用 F1 查看日志。
-- tags=示例 快捷键
-- permissions=game.bind
-- required=game.bind
-- actions=sample.ping|打印提示

weave.on("game.binding", function(action, pressed)
    if action == "sample.ping" and pressed then print("已收到按键") end
end)
```

- `required` 必须是 `permissions` 的子集。缺必需权限时等待授权。可选能力用 `weave.allowed` 检查，未授权时保留其他功能。按键应使用带插件 ID 的唯一动作名。处理长按时订阅 `game.binding_lost` 清理本地状态。
- `parameters` 是给未运行插件的参数预览，实际控件仍由 `weave.options` 在加载时声明。`groups=key|分组标题` 从指定选项开始分组。`needs=key|权限名` 标记某个参数所需的已声明权限，插件执行操作时仍须检查授权。
- `texts=key|输入框标签` 将文本交给自己的 `options.text` 回调。更新或删除前要告诉玩家哪些输入会持久化。不要在界面索取账号凭据。
- `conflicts=old.id` 标记可能同时执行的旧插件。`imports=old.id|old_key|new_key` 只列出确实兼容的参数映射。不同条目用逗号分隔。导入前由玩家核对来源，旧 ID 的私人数据不会提供给新 ID。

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
