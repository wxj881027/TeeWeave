# 给插件做参数面板

玩家想把拖尾调短、速度表移到角落、分身小窗放大时，最好能在游戏里直接完成。TeeWeave 提供两种入口。常规参数用 `weave.options` 让宿主生成控件，想要预览图、调色板或特殊交互时再写 `settings.draw`。

## 先在客户端试一次

按 F1 输入 `tw_settings`，收起控制台。搜索「分身小窗」，点「启用」，在「使用与设置」里滚动查看七个参数。也可以直接输入 `tw_options mini.view`。

![小窗设置界面](media/mini-options.png)

- **窗口大小** 改变小窗占用的屏幕面积。**画面放大** 改变窗内看见的世界范围。看不清人物时先试画面放大，挡住 HUD 时先调窗口大小。
- **停靠位置** 决定贴哪一个角。水平、垂直边距从这个角向里计算。小窗接近边缘时会自动限制在屏幕内。
- **圆角** 控制圆角半径占高度的比例。调成 0 可显示直角。边框细线默认随窗内角色变色。
- 拖动滑块，松开后提交。加减按钮每次调一格。左右箭头循环选择。修改会写入此插件的私有存储。
- 「恢复默认参数」会重置当前插件的标准参数。只做统计、没有外观参数的插件可以不显示这个入口。

## 从一个滑块开始

假设你只想改变一个数。把以下内容单独存成 `font_demo.luau`。执行 `tw_scan` 和 `tw_options learn.font`，调字号，返回普通菜单看变化。

<!-- sample:font_demo.luau -->
```luau
-- id=learn.font
-- name=可调字号
-- category=开发示例
-- description=用一行文字预览字号变化。
-- usage=拖动字号滑块，收起设置页查看效果。
-- parameters=字号

local font = weave.options.slider("font", "字号", 12, 6, 24)

weave.on("options.changed", function(key, value)
    if key == "font" then font = value end
end)

weave.on("overlay.draw", function(w, h)
    weave.draw.text(14, 42, font, "当前字号 " .. tostring(font), 0x8EF2D7FF)
end)
```

1. `"font"` 是稳定的内部键，`"字号"` 是玩家看见的标签。键不要跟着翻译变化。
2. 后三个参数依次是默认值、最小值、最大值。这里默认 12，闭区间为 6 到 24。
3. 声明时返回已保存值或默认值。`options.changed` 不会为了初始化而发一次事件。
4. 收到新值后更新局部变量。你也可以用 `weave.options.get("font")` 按键读取已经声明的值，写高频回调时优先缓存。
5. 把下载来的旧版脚本直接打开，并不会凭空出现滑块。作者要用这些函数把参数和实际效果连起来。

## 做一项选择，处理一组设置

在[速度表成品](first-mod.md)里找到 `theme`。`options.choice("theme", "文字颜色", 1, "薄荷|琥珀|白色")` 中的竖线把三项文字分开。默认序号 1 指薄荷。选择琥珀后，事件传来的是数字 2，程序用 `colors[2]` 找到 `0xFFD580FF`。

给速度表加第四种颜色可以分三步。

1. 在字符串末尾补 `|樱粉`，保留引号。
2. 在 `colors` 数组末尾补 `, 0xFF99CCFF`。
3. 保存刷新，进入选项，切到第四项。切换前先检查选择项数量和颜色数组长度一致。

制作一组设置时，用同名键保存到表里。事件只需写一次 `settings[key] = value`。如果「粒子数量」会改变缓冲区大小，就在这个事件里按新数量重建一次。改颜色无需重新加载整张地图。

## 调出自己的速度表

下面的配置器在浏览器本地预览排版并生成一份完整脚本。它使用示例数值演示布局。进游戏后脚本读取当前角色的真实速度。下载文件默认沿用 `learn.speed`，请替换旧文件，避免重复 ID。

<!-- widget:designer -->

配置器会改写 [完整代码](first-mod.md) 的五个默认值。文件改变后宿主会分配新的私有存储，旧版参数可选择迁移。只调整已装好的速度表时，直接在「使用与设置」操作就能保留当前文件和其他设置。

## 可接受的输入

| 项目 | 约定 |
| --- | --- |
| 声明时机 | 文件顶层初始化期间。不要在每帧回调里注册。 |
| 每个 Mod 的标准参数 | 最多 128 项。在「使用与设置」中滚动查看。 |
| 参数键 | 1 到 48 个小写英文字母、数字、下划线或短横线，同一 Mod 内唯一。 |
| 显示标签 | 每个标签为 1 到 96 字节 UTF-8，不能含换行或其他 ASCII 控制符。 |
| 数值范围 | 整数，绝对值最多 1,000,000。最小值严格小于最大值，默认值必须在范围内。 |
| 选择项 | 2 到 8 项，按 `|` 分开，从 1 编号，不能有空项。 |
| 小数 | 用整数倍率表达。例如声明 50 到 300 的百分比，计算时除以 100 得到 0.5 到 3。 |
| 保存 | 宿主保留 `tw.options` 和 `tw.bindings`。脚本不能直接读写这两个键。保存失败时原值保留。 |
| 多人开发 | 不同 Mod 可使用相同参数名。只有所属 Mod 收到变更，重置不会更改其他 Mod。 |

## 自己画一个带预览的按钮

要做像聊天气泡那样的面板，可以完全接管自己的内容区。下面的插件提供一个开关。点击按钮后，面板右边同步改变，回到菜单再看屏幕上的标记。

<!-- sample:preview.luau -->
```luau
-- id=learn.preview
-- name=自绘设置练习
-- category=开发示例
-- description=用自绘面板控制右上角标记。
-- usage=打开面板切换标记，再回菜单检查是否显示。

local show = weave.storage.read("visible") ~= "no"
local failed = false

weave.on("settings.draw", function(w, h, mx, my, clicked, held)
    local hover = mx >= 16 and mx < 176 and my >= 20 and my < 56
    if clicked and hover then
        local nextValue = not show
        local ok = weave.storage.write("visible", if nextValue then "yes" else "no")
        failed = not ok
        if ok then show = nextValue end
    end

    local fill = if hover then 0x397769FF else 0x21554EFF
    weave.draw.rect(16, 20, 160, 36, fill, 7)
    local text = if show then "显示标记 · 已开" else "显示标记 · 已关"
    weave.draw.text(26, 29, 15, text, 0xFFFFFFFF)
    if show then
        weave.draw.rect(w - 52, 24, 28, 28, 0x84EACBFF, 14)
    end
    if failed then
        weave.draw.text(16, 66, 13, "没有保存，请检查存储空间", 0xFFA18FFF)
    end
end)

weave.on("overlay.draw", function(w, h)
    if show then weave.draw.rect(w - 32, 12, 18, 18, 0x84EACBFF, 9) end
end)
```

- `w, h` 是内容区尺寸，原点在内容区左上角。这里的高度不固定为 300。
- `mx, my` 是相对鼠标位置，离开内容区时为 -1。`clicked` 只在按下的那帧成立。每帧用 `held` 翻转开关会造成闪烁。
- 宿主绘制标题、来源和返回按钮，并裁剪脚本的绘制。插件无法通过这块面板确认权限。
- 同一个插件同时声明标准参数和 `settings.draw` 时，在「使用与设置」可调整参数或点「打开面板」进入专属页。标准参数的恢复按钮仅管理标准参数，自绘页的数据由作者处理。
- `storage.read` 没找到键时返回 `nil`。`storage.write` 接收字符串，返回布尔值。每个插件每秒最多尝试写 32 次。拖动时用内存做预览，松手再写入。

练习完成后运行 `tw_disable learn.preview` 和 `tw_disable learn.font`，就能单独保留速度表。
