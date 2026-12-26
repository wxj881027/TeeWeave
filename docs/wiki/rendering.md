# 渲染、视角与底层扩展

先确定想改变哪一层。给角色加拖尾，只需在角色绘制前提交一批图形。想减少地图绘制工作量，则需要接管地图阶段。想自行管理 GPU 资源和命令提交，还要匹配具体构建的后端接口。

## 先选正确的坐标系

| 绘制时机 | 坐标 | 常见用途 |
| --- | --- | --- |
| `world.before_players` | 世界坐标 | 在物品之上、人物身后画粒子 |
| `world.after_players` | 世界坐标 | 人物上方、地图前景之前画标记 |
| `world.after_names` | 世界坐标 | 使用 `game.anchor(id)` 在名称牌上方画气泡 |
| `hud.draw` | 高度固定为 300 的屏幕坐标 | 已选 HUD 之后追加速度表、小窗和统计 |
| `overlay.draw` | 同一屏幕坐标 | 普通菜单和局内的覆盖层。管理页和权限审核会隐藏这一层 |
| `settings.draw` | 选项内容区坐标 | 自绘插件设置。坐标和鼠标相对于内容区 |

屏幕原点在左上角，向右和向下增加。对于 1920 × 1080 的显示区域，HUD 宽约 533.33，高 300，1 个 HUD 单位约为 3.6 像素。每次使用回调传来的宽高定位，避免把一个显示器的分辨率写进脚本。地图中一格为 32 个世界单位。

如果把 `game.player` 返回的世界坐标直接传给 HUD，图形可能完全跑出屏幕。随角色移动的内容优先放在 `world.*` 事件里。总要贴在右上角的内容用 `hud.draw` 并从 `width` 减去自身宽度和边距。

## 画一个真正的第二视角

下面是一份精简的小窗。先禁用 `mini.view`，再把文件放进 mods，避免两个插件画在同一位置。

<!-- sample:second_view.luau -->
```luau
-- id=learn.view
-- name=双视角练习
-- category=开发示例
-- description=在主画面中绘制另一个角色的视角。
-- usage=连接分身，等两个角色进入地图并出生。

weave.on("hud.draw", function(width, height)
    local active = weave.game.connection()
    if active < 0 then return end
    local h = 68
    local w = h * 16 / 9
    weave.draw.scene(1 - active, -1, width - w - 16, 10,
        w, h, 1.55, 7.5, 0x34445EFF)
end)
```

- 参数 1 是连接，0 代表主身，1 代表分身。参数 2 是该连接能看到的玩家 ID，-1 表示跟随该连接自己的角色。
- 接下来是窗口左上角、宽和高。窗口要完整落在当前画布中，宽至少 24、高至少 16。
- 画面放大倍率为 0.5 到 3，1 对应当前相机的基础缩放。圆角不能超过短边四分之一。最后是细边框的 RGBA 颜色。
- 仅能在屏幕绘制阶段、没有进入自己的 `draw.viewport` 时调用。每帧共享最多两个场景请求。断开连接、目标不可见或额度已用完时可能返回 `false`。此时避免额外绘制一个空窗口。
- 如果只需要简化的小地图，使用 `draw.viewport` 设置局部投影，自行画格子和标记，用 `draw.reset_view()` 回到原画布。

![主画面跟随主身，小窗对准另一处的分身](media/apart.png)

客户端按指定连接取已解包的对象。两条连接都看得到的角色可复用已有渲染位置，其他角色使用目标连接的快照。角色和武器通过原版绘制入口提交。小窗使用局部视口，画完恢复完整视口、裁剪和投影。OpenGL 与 Vulkan 使用各自的视口机制，不需要对桌面截图。

小窗会增加一次地图和相关物件的绘制。它不复现其他 Mod 的绘制回调，避免重复发出事件或再次生成粒子。主画面由第三方地图渲染器接管时，子视角按需保留原版地图资源，这会增加部分资源占用。

## 叠加和替换有什么区别

只想增加一项显示时，选择 `hud.draw`。如果你确实要接管整套 HUD，在文件头添加 `-- replaces=hud`，订阅 `hud.replace`。选中的提供者完成绘制后返回 `true`。没有可靠数据时提前返回 `false`，让原版绘制。

<!-- sample:replacement.luau -->
```luau
-- id=learn.hud
-- name=最小替换练习
-- category=开发示例
-- description=用一行玩家名称替换原版 HUD。
-- usage=进入地图后查看。停用或选择原版可恢复原有 HUD。
-- replaces=hud
-- default=0

weave.on("hud.replace", function(w, h)
    local id = weave.game.local_id()
    if id < 0 then return false end
    local p = weave.game.player(id)
    if p[8] ~= 1 then return false end
    weave.draw.text(12, 18, 10, "玩家 " .. weave.game.name(id), 0xFFFFFFFF)
    return true
end)
```

这个练习只保留一行名字，原 HUD 的生命、时间等内容可能消失。用测试副本尝试，结束后禁用 `learn.hud` 或在对应槽位选回原版。计分板使用 `replaces=scoreboard` 和 `scoreboard.replace`，只在原本应该打开时绘制。

## 让地图渲染器独立发布

`SDK/map-example` 中的 Weave Tiles 通过公开接口读取图层，只绘制可见区域的简化纹理。主画面接管后，小窗仍保留原版地图。

![独立原生渲染器和原版子视角同时运行](media/renderer.png)

在独立 SDK 中打开 CMD，依次执行下列命令。工具准备和 DLL 信任流程见 [C++ 入门](native.md)。

```bat
cmake-windows.cmd -S map-example -B out-map -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake-windows.cmd --build out-map
```

1. 把 `tw_map_example.dll` 和对应 `manifest.ini` 放进 `TeeWeave/mods/tiles/`。清单 ID 为 `tw.tiles`，声明 `replaces=map`。
2. 退出测试客户端，在可执行文件旁核对 `twctl.exe info tw.tiles`。确认信任自己编译的文件后，执行 `twctl.exe trust tw.tiles`、`twctl.exe enable tw.tiles`、`twctl.exe select map tw.tiles`。
3. 进地图确认前后景都交给目标模块。`map.load`、`map.background`、`map.foreground` 三个阶段成功时都要返回 `true`。`map.unload` 负责交还缓存，部分初始化后也必须能清理。
4. 在管理页切回原版或运行 `twctl.exe select map original` 后刷新。检查原版地图资源能重建、其他绘制仍正常。

示例将地图分成 22 × 22 格的块，复用有限数量的几何缓存。它没有完整还原全部装饰、包络和特效。比较帧时间时保持地图、机位、画质和可见内容一致，避免把减少绘制内容带来的差异当成同画质的性能收益。

## 怎样压低绘制开销

- 首先量空载，再只开一个插件，最后启用常用组合。记录中位数和高分位帧时间，帧率上限要一致。
- 每个粒子一次宿主调用会很快累积。`draw.sprites` 一次最多提交 1024 个四边形，`map.solids` 一次最多查询 2048 个点。
- 使用扁平数组或复用的 f64 缓冲区。每个元素 8 字节，`buffer.writef64` 的偏移用字节计数，起点为 0。Luau 的普通数组通常从 1 开始。
- 每帧变化的几何直接提交。静态几何可用 `draw.cache` 上传，随后调用 `draw.cached`。处理额度不足或过期的返回值，离图时清理编号。
- 脚本不要在同一帧反复请求完整快照。只关心当前玩家速度时，调用一次 `game.player` 就够了。

## 自己实现后端需要承担什么

图形后端属于构建专属原生接口。它在普通插件之前初始化，必须是独立包，按要求导出 `TeeWeaveBackend`，精确匹配 `build`，只声明 `replaces=backend`，无需再维护一套 SDK。

后端可以包装宿主的默认实现，或在约定内提供自己的实现。图形线程、资源创建、队列同步、设备退出及错误清理都由对应实现承担。关闭时先停止工作线程、等 GPU 完成、释放图形资源，再销毁后端并卸载 DLL。选择变更要重启客户端。

`SDK/backend` 的转发示例用于理解命令提交和生命周期。要真正编译它还需要对应客户端的内部头文件、生成文件及构建参数。底层约定变更，例如改变整个客户端的线程模型或资源所有权，仍要在宿主中协同完成。
