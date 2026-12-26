# Luau 参考 Mod

将想体验的 .luau 文件复制到客户端可执行文件旁的 `TeeWeave/mods/` 目录。按 F1 打开本地控制台，输入 `tw_scan`，用 `tw_list` 查看加载结果。移走文件并再次刷新即可卸下。`tw_scan` 会保留无关 Mod 的状态。`tw_reload` 强制重启所有普通 Mod，会清空内存中的临时数据。便携包的 Mods 目录已包含五份默认关闭的示例，直接启用即可。

这些脚本不依赖外部 DLL，也无需单独的 manifest 或额外授权。脚本文件头的 `-- id=` 标识模块，`-- requires=` 声明依赖。每个 ID 在同一个目录中只保留一份。

## 星屑拖尾

单独安装 [comet.luau](comet.luau)。进入地图后，星屑会在当前控制的角色身后运动并遇墙反弹。切换角色或跨越较远距离时，脚本在新位置重建粒子。

启用后在 **使用与设置** 调整，或执行 `tw_options example.comet`，可调数量、大小、持续时间、散开速度、不透明度与配色。默认 500 颗，范围为 1 至 682。每个模拟步为每粒子查询三个点，一批最多查询 2048 个点。脚本按 120 Hz 推进粒子，逐帧插值绘制。这个例子只使用点碰撞，适合视觉效果。

## 公开聊天气泡

单独安装 [bubbles.luau](bubbles.luau)。玩家发送公开聊天后，名称牌上方显示该玩家最近一条消息。每条消息默认保留 8 秒，末尾淡出。脚本按 UTF-8 码点截断长消息，切换会话时清空。

脚本只订阅 `chat.message`，不读取私聊、队聊和输入草稿。启用后在 **使用与设置** 点 **打开面板**，或输入 `tw_options example.bubbles`。选择时长、字号和颜色，预览会立即更新。面板与消息显示都由这一个文件提供。

## 掉水计数和 HUD

一起安装 [freeze_stats.luau](freeze_stats.luau) 和 [freeze_hud.luau](freeze_hud.luau)。前者独立统计主角色和分身，后者在原版 HUD 上显示当前角色的计数。用 `tw_options freeze.hud` 调整字号、位置、背景不透明度和冻结文字颜色。

只有从明确未冻结到明确冻结的状态变化才会计数。初次观察到的冻结、切换控制时已经发生的冻结、快照缺少扩展字段时的状态都不会增加计数。两次观察之间已经结束的短暂冻结可能漏计。断开连接、脚本重载或回放倒退后重新建立基线。

想自行设计样式时，可以只替换显示脚本。保留 `-- requires=freeze.stats` 并调用 `weave.freeze.stats.current()`。返回值前两项分别为累计次数和冻结标记（1 表示冻结，0 表示未冻结）。缺少可靠数据时返回空表。

## 让玩家直接调参数

在脚本顶层声明 `weave.options.slider("size", "字号", 12, 6, 24)` 或 `weave.options.choice("theme", "主题", 1, "深色|浅色")`。返回值是当前保存值或默认值。订阅 `options.changed` 接收参数键和新值，在绘制时使用这些值。面板提供滚动查看和恢复默认值，每个插件最多 128 个标准参数。自绘设置仍可使用 `settings.draw`。

[分步教学和可下载的完整代码](https://wxj881027.github.io/TeeWeave-Docs/options.html) 也收录在附带离线文档的 `SDK/wiki/options.html` 中。

## 第一个脚本

新建 `TeeWeave/mods/hello.luau`。不需要清单，也无需预先创建类或注册项目。输入如下内容，保存后在游戏里按 F1 输入 `tw_scan`，返回主菜单查看效果。

```luau
local seconds = 0

weave.on("frame", function(dt)
    seconds += dt
end)

weave.on("overlay.draw", function(width, height)
    local x = width / 2 - 57
    weave.draw.rect(x, 8, 114, 18, 0x162438F0, 4)
    local text = string.format("TeeWeave   %.1fs", seconds)
    weave.draw.text(x + 9, 11, 10, text, 0x93F5D8FF)
end)
```

`overlay.draw` 可在游戏和普通菜单使用。为了让玩家看到真实的权限提示，管理页和授权弹窗不派发该事件。脚本报错时先看 F1 中带 Mod ID 的行号，再检查 `tw_list`。完整重载会清空脚本内存，单项开关会保留无关 Mod 的状态。

### 交给 AI 的需求示例

> 写一个独立的 TeeWeave Luau 文件。只使用随附 api.md 和 weave.d.luau 中已有的函数。进入地图时读取受控角色状态，在原版 HUD 下方显示速度，换分身时跟随切换。角色暂未出现或断开连接时隐藏。返回 UTF-8 脚本，不要求额外授权或依赖。不要使用 Roblox 的服务或全局变量。

### 坐标、事件和性能

| 入口 | 适合做什么 |
| --- | --- |
| `game.map_ready(w,h)` 和 `session.reset` | 建立地图缓存、重置会话状态。地图尺寸按格计算，一格为 32 世界单位 |
| `tick(tick,swapped)` | 收到已接受的游戏快照时更新逻辑。快照可能跳号，也可能随回放后退 |
| `frame(dt)` | 动画和计时。`dt` 单位为秒，考虑回放速度。避免不受限的补算循环 |
| `world.before_players`、`world.after_players`、`world.after_names` | 在不同阶段使用世界坐标绘制 |
| `settings.draw(w,h,x,y,clicked,held)` | 仅给玩家当前打开的 Mod 选项页发送。面板左上角为原点，鼠标在面板外时两个坐标都为 -1 |
| `hud.draw(w,h)`、`overlay.draw(w,h)` | 使用高度 300 的屏幕坐标，宽度随窗口比例变化 |
| `map.load`、`map.background`、`map.foreground`、`map.unload` | 接管地图绘制，需声明 `-- replaces=map` |
| `hud.replace`、`scoreboard.replace` | 分别声明 `-- replaces=hud` 或 `-- replaces=scoreboard`。成功绘制后返回 `true`，否则使用原版 |

所有订阅在脚本顶层建立，绘制只能在绘制回调中进行。Lua 表从 1 开始，玩家 ID、地图图层 ID 与线性格子序号从 0 开始。`weave.game.player(id)` 返回空表表示玩家不存在。前两项为渲染位置，第 8 项等于 1 才有活动角色。`weave.draw.view()` 给出当前可见区域左上角、宽、高。颜色采用 `0xRRGGBBAA`。

碰撞采样使用 `weave.map.solids({x1,y1,x2,y2})`。一次最多 2048 个点。`weave.draw.sprites` 一次最多提交 1024 个带颜色的四边形，每项依次为中心坐标、宽高、弧度和颜色。需要大量重复数据时，`numbers` 参数也接受用 `buffer.writef64` 写入的小端双精度缓冲区。长度必须为 8 的倍数，元素必须有限。读取服务结果仍使用数字表。缓存可复用数据，避免逐个粒子调用宿主。不要在每帧写文件或输出日志。

### 静态图形缓存

在地图的绘制回调里，`draw.cache` 可以用与 `draw.sprites` 相同的数据预建四边形。第一次调用只上传，`draw.cached` 负责实际绘制。下面的脚本会在地图左上角画一个方块。

```luau
weave.on("world.before_players", function()
    if weave.draw.cached(1) then return end
    local batch = {48, 48, 28, 28, 0, 0x75E5D5FF}
    if weave.draw.cache(1, batch) then
        weave.draw.cached(1)
    else
        weave.draw.sprites(batch)
    end
end)
```

编号为 `0` 至 `2147483646` 的整数，作用域是本 Mod 的本轮地图。重复编号拒绝覆盖。`weave.draw.release(1)` 提前释放旧编号。卸载、会话重置或出错时宿主回收资源。每个 Mod 最多 256 批、65536 个四边形，客户端合计最多 1024 批、262144 个四边形，每帧最多新建 64 批。受限时可以直接绘制。经常变化的图形适合直接批量提交。

### 权限与数据

快捷键优先使用 `-- permissions=game.bind` 和 `-- actions=example.toggle|切换显示`。玩家在「使用与设置」选择空闲键。脚本订阅 `game.binding`，长按状态还要在 `game.binding_lost` 清除。参见[声明用法和动作](../mods/README.md)。

声明额外需求后，玩家启用时会收到权限弹窗。`-- required=` 指定必需项，必须同时列入 `permissions`。可选权限要用 `weave.allowed("game.weapon")` 等方式预检，缺少时保留其他功能。

| 权限 | 允许的操作 |
| --- | --- |
| `game.bind` | 接收本插件声明的动作和中断通知 |
| `game.input` | 读取游戏按键、订阅 `game.action` 和 `game.input`。不提供聊天草稿、密码框或系统键盘 |
| `game.weapon` | 请求切换当前连接持有的武器，参数为 1 到 5 |
| `chat.send` | 自动发送公开聊天，拒绝斜杠命令和换行。所有 Mod 共用每秒一条的限制 |
| `chat.team`、`chat.whisper` | 分别允许接收队伍聊天、私聊事件 |
| `audio.output` | 读取游戏音频混音的左右声道峰值。没有麦克风或系统音频 |
| `audio.samples` | 读取一段游戏立体声混音。与峰值权限分开授予 |
| `config.overlay` | 在原版组件绘制期间借用少量视觉配置。多方同时请求时检查返回值，玩家更改优先 |
| `runtime.<id>` | 授权一个脚本在指定的第三方运行时中执行 |

`weave.audio.samples()` 请求下一段混音并返回最近一次可用的数字表。尚无输出时返回空表。前两个数为采样率和序号，之后是最多 512 对交错的左、右声道样本，范围为 -1 至 1。序号未变时可以复用上次算好的波形。只提供短窗口，不保证连续录音。

`weave.storage.write("mode","compact")` 返回写入是否成功。每个实例在一秒内最多尝试写入 32 次。`weave.storage.read("mode")` 在键不存在时返回 `nil`。每个脚本最多 128 个键，合计约 64 KiB。ID 加入口内容摘要构成隔离边界，升级后不会自动继承数据和授权。

各脚本拥有独立 Luau VM。官方运行时只接收源码，禁用通用文件、网络、动态加载和调试入口。单文件上限 1 MiB，单个 VM 的堆上限 16 MiB，客户端主线程上全部 Luau 堆合计上限 256 MiB。加载与回调分别在 VM 安全点检查 100 ms 和 20 ms 的执行预算。配额不包含源码编译、宿主缓冲和原生扩展。进程内运行无法防止引擎自身缺陷或恶意 DLL，也无法中断尚未返回的原生调用。

### 跨 Mod 调用

提供者 `-- id=sample.math` 可在顶层注册 `weave.provide("sample.math.twice", "number->number", function(n) return 2*n end)`。调用者声明 `-- requires=sample.math` 后可以调用 `weave.sample.math.twice(3)`，或使用 `weave.call("sample.math.twice", 3)`。含连字符等特殊字符的名字适合通用入口。自定义事件用 `weave.event("sample.math.ready","number")` 声明，`weave.emit("sample.math.ready", 42)` 发布。事件不回放，若订阅者还没加载，使用查询服务获取当前状态。

### 自定义选项页

在顶层订阅 `settings.draw` 即可获得管理页的 **打开面板** 入口。鼠标状态只来自被打开的内容区域。`clicked` 表示左键在本帧按下，`held` 表示仍按住。调用其他提供者的绘制服务时也受面板边界裁剪。此处的尺寸由 DDNet 菜单给出，不能假定高度恒为 300。

```luau
local show = weave.storage.read("show") ~= "off"
weave.on("settings.draw", function(w, h, x, y, clicked)
    if clicked and x >= 8 and x < 160 and y >= 8 and y < 40 then
        show = not show
        weave.storage.write("show", if show then "on" else "off")
    end
    weave.draw.rect(8, 8, 152, 32, 0x183444FF, 5)
    weave.draw.text(18, 15, 14, if show then "显示计时" else "隐藏计时", 0xFFFFFFFF)
end)
```

## 分身小窗

单独安装 [mini_view.luau](mini_view.luau)。连接分身后，右上角的圆角小窗显示未操控一方的地图、角色、钩索和部分物件。只剩一条连接或角色未出现时隐藏。使用 `tw_options mini.view` 调整大小、倍率、停靠角、边距、圆角和边框细线。脚本调用 `weave.draw.scene`，以另一条连接现有快照里的角色为中心，复用原版地图和角色绘制。小窗不会改变控制权或再次执行其他插件的绘制，也不会补充服务器没有发送的对象。
