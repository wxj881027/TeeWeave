# Luau 接口速查

文档列出开发预览的内置接口。函数前加 `weave.`，例如调用 `weave.game.local_id()`。事件用 `weave.on("事件名", 回调)` 订阅。权限列空白表示这个入口没有额外命名权限，仍须满足对应的游戏状态和绘制阶段。

F1 执行 `tw_api` 会生成你这份客户端实际加载的 `TeeWeave/api.md` 和 `TeeWeave/weave.d.luau`。已安装的依赖还可能注册自己的接口。输入框可按函数、事件、参数含义或权限筛选。

<!-- widget:filter -->

## Luau 运行时

| 写法 | 说明 |
| --- | --- |
| `weave.id` | 当前插件的 ID |
| `print(...)`、`weave.log(...)` | 写带 ID 的日志。避免每帧输出 |
| `weave.allowed(permission)` | 判断当前插件是否获准使用一项能力 |
| `weave.on(name, callback)` | 初始化时订阅事件 |
| `weave.provide(name, signature, callback, doc?, permission?)` | 声明服务。函数签名形如 `number,number->number`，名称以自己的 ID 加点开头 |
| `weave.event(name, signature, doc?, permission?)` | 声明事件。事件签名只写参数类型，如 `string,number` |
| `weave.localPlayer()` | 当前控制的角色，未出生或不可用时为 `nil`。可读 `position.x`、`velocity.y`、`weapon`、`frozen` 等字段 |
| `weave.player(id)` | 指定角色的具名数据表，不可见时返回 `nil` |
| `weave.players()` | 当前可用角色的数组。用元素的 `id` 确认身份，勿将下标当成玩家编号 |
| `weave.emit(name, ...)` | 发出本插件声明的事件 |
| `weave.call(name, ...)` | 按完整名称调用服务。可处理无法用点号直接访问的名字 |

签名中的 `number` 是数字，`string` 是字符串，`bool` 是布尔值，`numbers` 是扁平数字数组，`nil` 表示无值。还有提供者声明的对象类型。数字数组可用普通 Luau 数字表传入，批量接口也接受紧密排列的 f64 缓冲区。**表下标从 1 开始，地图、玩家和连接编号按客户端定义从 0 开始。**

## 生命周期和绘制事件

| 事件 | 回调参数 | 何时触发 |
| --- | --- | --- |
| `game.map_ready` | w, h | 地图就绪，单位是格。刚加载的新脚本也可收到 |
| `tick` | tick, switched | 接受游戏快照。编号可能跳跃，布尔值表示切换控制对象 |
| `frame` | dt | 动画时间增量，单位秒，考虑回放速度。这里不画图 |
| `session.reset` | 无 | 断开或会话重置，丢弃旧地图和角色状态 |
| `world.before_players` | 无 | 物品之后、人物之前，世界坐标 |
| `world.after_players` | 无 | 人物之后、地图前景之前 |
| `world.after_names` | 无 | 名称牌绘制之后 |
| `hud.draw` | w, h | 原版或选中 HUD 之后。h 为 300 |
| `overlay.draw` | w, h | 普通菜单和游戏覆盖层，位于控制台下方。管理页隐藏 |
| `settings.draw` | w, h, mx, my, clicked, held | 仅当前插件面板。鼠标不在区域内时坐标为 -1，绘制受裁剪 |
| `options.changed` | key, value | 仅所属插件。成功保存或恢复后，按实际变化逐项通知 |

## 角色和连接

| 函数 | 返回值和用途 |
| --- | --- |
| `game.connection()` | 0 主身、1 分身、-1 无有效游戏连接 |
| `game.local_id()` | 当前控制的玩家 ID，缺失时为 -1 |
| `game.players()` | 按服务器分数顺序排列的玩家 ID，含观察者 |
| `game.name(id)` | 玩家显示名，缺失时为空字符串 |
| `game.player(id)` | 角色和玩家状态，字段见下表。无玩家时为空表 |
| `game.prediction(id)` | 预测 x、y、速度 x、y、预测 tick。没有预测时为空表 |
| `game.anchor(id)` | 名称牌上方的世界 x、y，适合在 `world.after_names` 中使用 |
| `game.snapshot(conn)` | 指定连接实际收到的原始角色快照，未连接时为空表，不包含预测 |
| `game.controls()` | 当前游戏操作的方向、跳跃、钩索、开火、瞄准 x 和 y。游戏未持有输入时可能为空 |

### game.player 的 13 个字段

| Luau 下标 | 含义 |
| --- | --- |
| 1、2 | 当前绘制位置 x、y |
| 3、4 | 水平、竖直速度，每 Tick 世界单位数 |
| 5、6、7 | 队伍、分数、延迟 |
| 8 | 角色有效为 1。读取角色相关字段前先判断 |
| 9、10 | 冻结结束与开始 Tick。结束值 -1 可表示持续冻结 |
| 11、12 | 快照位置 x、y |
| 13 | 存在扩展角色数据为 1。缺字段时不要用 0 猜测冻结状态 |

`game.snapshot(conn)` 前两项为 Tick 和本地 ID。从第 3 项开始每 9 个数字为一位角色，依次是 ID、x、y、vx、vy、武器、钩索状态、钩索 x、钩索 y。用 `for i = 3, #snap, 9 do` 遍历。不保证包含整张地图的玩家。

## 参数和存储

| 函数 | 结果 |
| --- | --- |
| `options.slider(key, label, default, min, max)` | 顶层声明整数滑块，返回已保存值或默认值 |
| `options.choice(key, label, default, labels)` | 顶层声明 2 至 8 个竖线分隔的选项，返回从 1 开始的序号 |
| `options.get(key)` | 当前插件已声明的数值，键不存在会报错 |
| `storage.read(key)` | 私有字符串值，没有对应项则返回 `nil` |
| `storage.write(key, value)` | 保存字符串，成功返回真。每秒最多尝试 32 次，失败须处理 |

每个 Mod 最多 128 个标准参数。`tw.options` 和 `tw.bindings` 保留给宿主。详见 [参数面板](options.md)。

## 常用绘制

| 函数 | 约定 |
| --- | --- |
| `draw.view()` | 当前画布左、上、宽、高 |
| `draw.rect(x, y, w, h, rgba, radius)` | 从左上角绘制圆角底板 |
| `draw.line(x1, y1, x2, y2, rgba)` | 连接两个点 |
| `draw.text(x, y, size, text, rgba)` | UTF-8 文字，最多 1024 字节，字号 1 至 128 |
| `draw.measure(size, text)` | 当前绘制坐标中的文字宽、高 |
| `draw.sprites(batch)` | 每项中心 x、y、宽、高、弧度、颜色，最多 1024 个 |
| `draw.quads(image, batch)` | 每个四边形按左上、右上、左下、右下给四个顶点，每顶点 x、y、u、v、颜色。最多 1024 个。-1 表示无纹理 |
| `draw.tiles(image, batch)` | 每格 x、y、宽、高、图块编号、标记、颜色。最多 1024 格。-2 实体图集，-3 开关图集 |
| `draw.viewport(x, y, w, h, cx, cy, scale)` | 在区域内投影世界坐标。每个世界单位对应 scale 个画布单位，范围 1/256 到 16 |
| `draw.reset_view()` | 回到这个插件原来的画布 |
| `draw.scene(conn, target, x, y, w, h, zoom, radius, rgba)` | 绘制独立视角。-1 跟随该连接自己的角色，放大 0.5 到 3 倍。仅屏幕绘制阶段，失败返回假 |
| `draw.cache(id, batch)` | 地图绘制时登记私有静态四边形批次。只缓存不绘制，重复 ID 或超出额度返回假 |
| `draw.cached(id)` | 在当前视口绘制已有批次，找不到时返回假 |
| `draw.release(id)` | 交还缓存。地图重置和卸载也会清理相关资源 |

颜色统一为 `0xRRGGBBAA`。例如 `0x8EF2D7FF` 是不透明薄荷色。以普通数组绘制两颗粒子时，传入一个包含 12 个数字的表。绘制函数必须用在对应的绘制事件中。

## 地图和碰撞

| 函数 | 返回值和单位 |
| --- | --- |
| `map.info()` | 宽和高的格数、组数、层数 |
| `map.group(id)` | 起始层、层数、偏移 x/y、视差 x/y、是否裁剪、裁剪框 x/y/w/h |
| `map.layer(id)` | 类型、标记、宽或四边形数、高、图块标记、图片 ID、颜色通道及包络信息 |
| `map.image(id)` | 使用标记。0 不可用，1 图块，2 四边形，3 两者都有 |
| `map.quad(layer, id)` | 五个世界点、四种 RGBA 颜色、四对 UV、位置和颜色包络 ID 与偏移 |
| `map.tile(x, y)` | 世界位置对应的游戏层编号和标记、前景层编号和标记 |
| `map.tiles(layer, start, count)` | 从行优先格子编号开始，返回编号和标记对。每次最多 4096 格 |
| `map.entities(layer, start, count)` | 传送、加速、开关或调参层。每格类型、标记、编号、延迟、力度、最大速度、角度。最多 1024 格 |
| `map.solid(x, y)` | 世界坐标的点碰撞，布尔值。一格 32 单位 |
| `map.solids(points)` | 一批最多 2048 对世界坐标，返回每点的 1 或 0 |
| `map.intersect(x1, y1, x2, y2)` | 线段最大 8192 单位。返回图块、碰撞 x/y、最后畅通点 x/y |

行优先编号的算法是 `row * layerWidth + column`，其中行列从 0 开始。接收数据后先检查长度。没有有效地图时多项查询会给空表。

## 输入、聊天、音频和配置

| 函数或事件 | 参数与结果 | 权限 |
| --- | --- | --- |
| `game.input` 事件 | 按键编号、按下状态、按键名称 | `game.input` |
| `game.binding` 事件 | 分配给本插件的动作名、按下状态。用 `-- actions=插件ID.动作|标签` 声明 | `game.bind` |
| `game.binding_lost` 事件 | 不带参数。游戏失焦或停止接收输入时清除长按、连按状态 | `game.bind` |
| `game.action` 事件 | 兼容未声明动作的老脚本，已声明的动作只发给本插件 | `game.input` |
| `options.text` 事件 | 本插件收到明确提交的文本键和值，最多分别为 48 和 512 字节。重置时为 `-` | |
| `game.key_down(name)` | 游戏持有输入时查询指定按键 | `game.input` |
| `game.weapon(n)` | 请求 1 至 5 号武器，布尔结果 | `game.weapon` |
| `chat.message` 事件 | 已接收的公开玩家消息，玩家 ID 和原文 | |
| `chat.team` 事件 | 队聊，玩家 ID 和原文 | `chat.team` |
| `chat.whisper` 事件 | 私聊，玩家 ID 和原文 | `chat.whisper` |
| `chat.send(text)` | 发送普通公开消息，布尔结果，最多每秒一条 | `chat.send` |
| `audio.levels()` | 请求并读取最近一次游戏混音的左右声道峰值 | `audio.output` |
| `audio.samples()` | 请求下一窗口，返回已有的采样率、序列号及最多 512 对左右声道数值。可能为空 | `audio.samples` |
| `config.get(key)` | 读取支持的视觉设置 | |
| `config.overlay(key, value)` | 临时覆盖受支持参数，返回是否成功 | `config.overlay` |
| `config.release(key)` | 释放本插件持有的覆盖，布尔结果 | `config.overlay` |

当前支持的配置为 `cl_showhud`、`cl_showhud_score`、`cl_showhud_timer`、`cl_nameplates`、`cl_nameplates_own` 和 `cl_nameplates_offset`。不支持其他控制台命令。权限声明、降级方法和恢复步骤见 [权限说明](trust.md)。

## 独占替换事件

| 事件 | 槽位 | 参数与责任 |
| --- | --- | --- |
| `manager.replace` | manager | 管理页内容区，需要 `ui.manager`，参数见下节 |
| `hud.replace` | hud | w、h。接管成功返回真，否则回原版 |
| `scoreboard.replace` | scoreboard | w、h。仅在打开计分板时触发 |
| `map.load` | map | 地图格数宽、高。准备就绪返回真 |
| `map.background` | map | 中心 x/y、相机缩放、实体不透明度百分比。完成返回真 |
| `map.foreground` | map | 同上，完成前景后返回真 |
| `map.unload` | map | 交还本轮地图的资源，允许部分初始化 |

后端由启动时的原生接口创建。对应的接口和限制见 [渲染与底层扩展](rendering.md)。

## 开发插件管理页

在开头声明 `-- replaces=manager` 和 `-- permissions=ui.manager`。先判断 `weave.allowed("ui.manager")`，未获授权就跳过订阅。只在当前选中的管理器处理 `manager.replace` 事件时，以下服务可用。函数名省略了 `weave.` 前缀。

回调依次收到 `w, h, mx, my, click, held, release, wheel, zh, dt, rows, states, focus, feedback`。宽高和指针坐标使用内容区本地单位。不可交互时指针为 -1，滚轮向上为正，`zh` 表示中文，`dt` 单位为秒。`focus` 是从原版页返回时建议选中的 ID，`feedback` 是宿主保存或导出的提示。返回 `true` 才能保留页面和请求，返回假或抛错都会退回原版。

`rows` 是宿主搜索结果的一组行号。`states` 按所有行号列出状态，0 关闭、1 运行、2 需处理（停止、缺依赖、待绑定等）、3 重启生效、4 重启停用。行号从 1 开始，只在本次回调有效。跨帧保留选中对象要用 ID。宿主只传入匹配结果，不传搜索词。

| 调用 | 返回与约定 |
| --- | --- |
| `manager.field(row, key)` | 字符串。支持 `id`、`name`、`version`、`runtime`、`requires`、`description`、`usage`、`parameters`、`category`、`author`、`tags`。不提供目录路径、私有存储或授权摘要 |
| `manager.info(row)` | 数组依次为是否开启、标准参数数目、是否有自定义面板、能否直接开关、申请的权限总数。标记为 0 或 1 |
| `manager.option(row, i)` | 第 i 项的当前值、最小值、最大值、默认值、选项数。选项数为 0 时画滑块 |
| `manager.label(row, i, j)` | j 为 0 取标题，1 到选项数取对应选项文字 |
| `manager.request(row, action, i, value)` | 布尔值表示是否进入待处理队列。`set` 需要参数编号和范围内的整数值。`reset`、`toggle`、`custom`、`details`、`review` 后面两项传 0 |

参数编号从 1 开始。请求必须对应搜索结果中的有效目标，一次按下和松开最多发出一个请求。客户端等回调成功结束才实际执行，请在下一帧重新查询。`toggle` 适用于不要求额外权限且不替换组件的 Luau 插件，也允许页面停用自己。`review` 请求客户端显示审核窗口，无法替玩家授予权限。`details` 打开内置设置，`custom` 打开目标自己的绘制面板。
