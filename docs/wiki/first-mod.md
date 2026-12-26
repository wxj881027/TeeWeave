# 从零写第一个插件

这一课只需要 Windows 记事本和一份能启动的 TeeWeave 开发客户端。我们用一个文件做出能跟随主身和分身切换的速度 HUD。先看见第一行文字，再接游戏数据，最后让玩家自己调位置、颜色和字号。

**先看结果。** 走动时数值跟着变，人物停稳后接近零。打开插件的「使用与设置」，改完参数关掉菜单就能看见变化。退出重开，参数仍在。

![教程成品在游戏中显示角色速度](media/speed.png)

如果想先试成品，打开[参数面板与速度表配置器](options.md#调出自己的速度表)，调好外观后下载 `my_speed.luau`。按第 1 步找到目录，把文件放进去，回游戏执行 `tw_scan`。跟着下面从头写时，请先把成品移出插件目录。

## 1. 找到正确的文件夹

1. 解压完整的 Windows x64 体验包。不要直接在 ZIP 预览窗口里双击程序。找到同一层的 `TeeWeave.exe`、`twctl.exe` 和 `SDK`。
2. 启动 `TeeWeave.exe`。按 **F1** 打开本地控制台，输入 `tw_settings` 后回车，再按一次 **F1** 收起控制台。看到 Mod 列表后，点「打开目录」。
3. 确认资源管理器的结尾是 `TeeWeave\mods`。这里的 `TeeWeave` 是与可执行文件同级的文件夹。`SDK\examples` 只放参考源码。
4. 在资源管理器打开「查看 → 显示 → 文件扩展名」。Windows 10 可在「查看」选项卡勾选「文件扩展名」。
5. 打开记事本，下一步复制代码后按 **Ctrl+Shift+S**。保存类型选「所有文件」，编码选 **UTF-8**，文件名填 `my_speed.luau`。保存到刚才的 mods 目录。
6. 回到文件夹，检查完整文件名。`my_speed.luau.txt` 不会被发现。不要把 Markdown 的三枚反引号或示例说明复制进文件。

```text
体验包/
  TeeWeave.exe
  twctl.exe
  TeeWeave/
    mods/
      my_speed.luau     这一份才会加载
  SDK/
    api.md
    weave.d.luau
```

本课的三个版本使用相同的 ID。**每次替换同一个文件的全部内容**。如果用了网页的下载按钮，移动到 mods 时覆盖旧文件，不要保留浏览器生成的第二份副本。

## 2. 让插件先打个招呼

把下面整段作为 `my_speed.luau` 的第一版。这里不需要服务器、开发工具或单独的清单。

<!-- sample:hello.luau -->
```luau
-- id=learn.speed
-- name=我的速度表
-- category=开发示例
-- description=入门第一步，在主菜单绘制一条问候语。
-- usage=收起 F1 并离开设置页，在画面上方查看。

print("速度表已经加载")

weave.on("overlay.draw", function(width, height)
    local x = width / 2 - 66
    weave.draw.rect(x, 4, 132, 23, 0x12313AF0, 6)
    weave.draw.text(x + 10, 9, 12, "你好，TeeWeave", 0x8EF2D7FF)
end)
```

保存。回游戏，按 F1，依次执行下面两行，每行回车一次。

```text
tw_scan
tw_list
```

看到 `[learn.speed] 速度表已经加载` 和 `learn.speed | active`，就说明脚本启动了。收起控制台，**离开 TeeWeave 管理页**，回到普通主菜单。顶部应出现一块深色圆角底板和一行薄荷色文字。

![第一版在普通菜单顶部的文字](media/hello.png)

如果看到 `disabled`，输入 `tw_enable learn.speed`。如果根本没有这个 ID，先确认文件夹、扩展名和编码。管理页和权限弹窗会主动隐藏 `overlay.draw`，避免脚本覆盖确认按钮。

### 每一行在做什么

| 代码 | 含义 |
| --- | --- |
| `-- id=learn.speed` | 两个减号表示注释。加载器会额外读取文件头的元数据。ID 用于启用、依赖和设置。 |
| `-- name=我的速度表` | 列表里给人看的名称。换成你喜欢的中文即可。 |
| `print(...)` | 写到本地日志。它在事件外面，加载时只运行一次。 |
| `weave.on("overlay.draw", ...)` | 告诉宿主，画覆盖层时请调用这里的函数。字符串中的事件名要精确匹配。 |
| `function(width, height)` | 函数接收两个参数。宿主每次绘制都会填入当前画布的宽和高。 |
| `local x = width / 2 - 66` | 把宽度为 132 的矩形放在水平中间。66 是矩形宽度的一半。 |
| `draw.rect` | 从左上角开始画矩形。参数依次是横坐标、纵坐标、宽、高、颜色和圆角。 |
| `draw.text` | 依次给它横坐标、纵坐标、字号、字符串和颜色。这里让文字比底板向右挪 10，向下挪 5。 |
| `end)` | `end` 结束函数，右括号结束外面的 `weave.on(` 调用。 |

**现在亲手改一处。** 把「你好，TeeWeave」替换成自己的昵称，按 Ctrl+S，在 F1 输入 `tw_scan`。回菜单核对文字。只想重读改过的文件时优先使用这个命令。`tw_reload` 会重启全部普通 Mod，其他插件的临时计数也会丢失。

## 3. 接入角色速度

用下面这段覆盖整个文件。执行 `tw_scan`，进入一张可游玩的地图。菜单上的招呼消失属于预期行为，这次订阅的是游戏 HUD。

<!-- sample:velocity.luau -->
```luau
-- id=learn.speed
-- name=我的速度表
-- category=开发示例
-- description=显示当前控制角色的移动速度。
-- usage=进入地图移动角色，切换分身后继续观察。

weave.on("hud.draw", function(width, height)
    local id = weave.game.local_id()
    if id < 0 then return end

    local player = weave.game.player(id)
    if player[8] ~= 1 then return end

    local vx, vy = player[3], player[4]
    local speed = math.sqrt(vx * vx + vy * vy)
    local label = string.format("速度 %.1f u/tick", speed)

    weave.draw.rect(12, 82, 144, 24, 0x12313AE8, 6)
    weave.draw.text(20, 87, 12, label, 0x8EF2D7FF)
end)
```

### 数据从哪里来

- `weave.game.local_id()` 给出当前控制的玩家编号。切换分身后它会变化，每帧重新读就能跟随。找不到玩家时得到 -1，提前 `return` 结束本次绘制。
- `weave.game.player(id)` 返回一个数字表。Luau 表的第一项是 `[1]`，玩家编号本身却可以是 0。两种编号不要混用。
- `player[8]` 是角色是否有效，1 才能读位置和速度。缺少玩家时是空表，读第八项会得到 `nil`。`~=` 表示不相等。不要写成 `if not player[8]`，Luau 里的数字 0 仍然算真。
- `player[3]` 和 `player[4]` 是水平、竖直方向的速度分量。宿主已处理网络定点数比例，无需再次除以 256。
- `math.sqrt(vx * vx + vy * vy)` 求速度大小。水平 3、竖直 4 时，结果是 5。这里选择每游戏 Tick 的世界单位数，界面上写 `u/tick`。它与显示帧率无关。
- `string.format` 把数字放进文字里。`%.1f` 保留一位小数。换成 `%.2f`，保存并刷新，就能看到两位小数。

按住方向键、跳起来、落地站稳，观察哪一刻数字最大。想只看水平速度，把计算那一行换成 `local speed = math.abs(vx)`。

## 4. 给玩家一页参数

最后一次覆盖文件。下面是完整成品，改完按 Ctrl+S，回到客户端执行 `tw_scan`。如果直接从这一步开始，也可以把文件放进空的 mods 文件夹。

<!-- sample:my_speed.luau -->
```luau
-- id=learn.speed
-- name=我的速度表
-- category=开发示例
-- description=显示当前控制角色的移动速度，支持调整外观和位置。
-- usage=进入地图移动角色，用下方参数把速度表放到想要的位置。
-- parameters=字号、距左侧、距顶部、背景不透明度 (%)、文字颜色
-- version=1.0

local options = weave.options
local settings = {
    font = options.slider("font", "字号", 12, 6, 24),
    left = options.slider("left", "距左侧", 12, 0, 500),
    top = options.slider("top", "距顶部", 82, 0, 270),
    opacity = options.slider("opacity", "背景不透明度 (%)", 90, 0, 100),
    theme = options.choice("theme", "文字颜色", 1, "薄荷|琥珀|白色"),
}
local colors = {0x8EF2D7FF, 0xFFD580FF, 0xFFFFFFFF}

weave.on("options.changed", function(key, value)
    settings[key] = value
end)

weave.on("hud.draw", function(width, height)
    local id = weave.game.local_id()
    if id < 0 then return end
    local player = weave.game.player(id)
    if player[8] ~= 1 then return end

    local vx, vy = player[3], player[4]
    local speed = math.sqrt(vx * vx + vy * vy)
    local label = string.format("速度 %.1f u/tick", speed)
    local bounds = weave.draw.measure(settings.font, label)
    local w, h = bounds[1] + 16, bounds[2] + 10
    local x = math.clamp(settings.left, 0, math.max(0, width - w))
    local y = math.clamp(settings.top, 0, math.max(0, height - h))
    local bg = 0x12313A00 + math.round(settings.opacity * 255 / 100)

    weave.draw.rect(x, y, w, h, bg, 5)
    weave.draw.text(x + 8, y + 5, settings.font, label, colors[settings.theme])
end)
```

输入 `tw_options learn.speed`，收起 F1。把字号从 12 调到 18，文字颜色切为琥珀。收起菜单，观察游戏中的变化。

![速度表的五项设置](media/speed-options.png)

这版保留了原来的计算，新增三件事。

1. 在加载阶段声明选项。每个声明都会返回已有的保存值，第一次使用时返回默认值。`settings.font` 是 `settings["font"]` 的简写。
2. `options.changed` 在参数保存后触发。例如调整字号时，`key` 收到 `"font"`，`value` 收到 18。`settings[key] = value` 就能同时处理五个控件。这里不需要每帧读磁盘。
3. `draw.measure` 实测文字的宽和高，横向加 16、纵向加 10 作为留白。`math.clamp` 把底板限制在屏幕里。颜色采用 `0xRRGGBBAA`，末尾两位是透明通道。`00` 完全透明，`FF` 完全不透明。

## 5. 自己验收，再交给朋友

| 做一次操作 | 你应该看到 |
| --- | --- |
| 进图后按住方向键 | 数值发生变化，背景包住文字 |
| 人物死亡、重生 | 无有效角色时隐藏，重生后恢复 |
| 连接分身并来回切换 | 速度跟随当前操控对象，不需要刷新 |
| 改字号再执行 `tw_reload` | 同一份脚本的设置仍保留 |
| 点「恢复默认值」 | 字号回到 12，颜色回到薄荷色 |
| `tw_disable learn.speed` | 速度表消失，其他插件继续运行 |
| `tw_enable learn.speed` | 速度表重新出现 |

你可以只发 `my_speed.luau`，附一句「放到 `TeeWeave/mods/`，F1 输入 `tw_scan`，再用 `tw_options learn.speed` 调参数」。对方需要有支持 `weave.options` 的 TeeWeave 客户端。不要把自己的 `save`、授权记录和存储目录一起打包。

**为什么改源码后参数回到默认值？** 当前版本按插件 ID 和文件内容一起隔离存储。即使只改注释也会形成新的内容摘要。调效果时直接使用参数面板，既能保留设置，也省去反复刷新。

下一课去 [给插件做参数面板](options.md)，学习怎么设计滑块、选择项和即时预览。报错时带着 F1 原文去 [排错手册](troubleshooting.md)。
