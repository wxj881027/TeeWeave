# 让两个插件一起工作

把某一项计算从界面里拆出来，另一个作者就能替换外观，保留原有计算。我们做两个独立文件，一个读取玩家速度，另一个负责显示。它们都能单独发布。

## 1. 提供一项服务

把这段保存为 `TeeWeave/mods/motion.luau`。服务名以自己的 ID 加点开头。`number->numbers` 表示接收一个数字，返回一组数字。

<!-- sample:motion.luau -->
```luau
-- id=learn.motion
-- name=运动数据服务
-- category=开发示例
-- description=将角色运动数据提供给依赖它的脚本。
-- usage=与运动标签一起使用。单独运行没有画面。

weave.provide("learn.motion.read", "number->numbers", function(id)
    local p = weave.game.player(id)
    if p[8] ~= 1 then return {} end
    local vx, vy = p[3], p[4]
    return {math.sqrt(vx * vx + vy * vy), vx, vy}
end, "Player ID to speed, vx and vy in world units per tick. Empty when absent.")
```

执行 `tw_scan`，再执行 `tw_api`。打开客户端旁的 `TeeWeave/api.md`，搜索 `learn.motion.read`。这一步让你先确认服务已注册。它没有绘制回调，在列表里显示运行中、屏幕上没有新内容属于预期行为。

## 2. 在另一个文件里使用

将这段存为 `motion_badge.luau`。第二行声明了直接依赖，加载器据此安排顺序，并给这个脚本生成对应的函数绑定。

<!-- sample:motion_badge.luau -->
```luau
-- id=learn.badge
-- requires=learn.motion
-- name=运动标签
-- category=开发示例
-- description=读取运动数据服务并显示角色运动状态。
-- usage=确保运动数据服务正在运行，进入地图移动角色。

weave.on("hud.draw", function(w, h)
    local values = weave.learn.motion.read(weave.game.local_id())
    if #values == 0 then return end
    local label = string.format("水平 %+.1f   垂直 %+.1f", values[2], values[3])
    weave.draw.text(12, 122, 10, label, 0xFFFFFFFF)
end)
```

刷新后进图。左右移动时水平速度的符号会变化，跳跃和下落时注意竖直速度的符号。世界坐标的纵轴向下增大。

## 3. 故意断开依赖

1. 在 F1 输入 `tw_disable learn.motion`。标签也会停用，独立的 `learn.speed` 继续工作。
2. 执行 `tw_list`。查找 `learn.badge` 和缺失依赖的诊断。无需去改加载顺序。
3. 输入 `tw_enable learn.motion`。如果标签自身仍启用，依赖恢复后它会重新加载。
4. 改写显示脚本，改为读取 `values[1]` 显示总速度。只刷新这个变化，计算服务无需改代码。

服务可以有许多使用者。数组的字段顺序要写进说明，已经有人使用时避免调换顺序。若一定要更改返回含义，可给新服务另起一个名字，保留旧入口供旧插件使用。

## 4. 需要主动通知时注册事件

下面两份文件演示向订阅者报告达到阈值的时刻。只在从慢到快跨过阈值时触发。没有监听者也可以运行。`tick` 是收到的游戏快照更新，`frame` 则跟着动画时间推进。

<!-- sample:threshold.luau -->
```luau
-- id=learn.threshold
-- name=速度提醒服务
-- category=开发示例
-- description=速度越过阈值时向订阅者发出通知。
-- usage=调整速度阈值，启用速度提醒后进图试跑。
-- parameters=速度阈值

local limit = weave.options.slider("limit", "速度阈值", 5, 1, 30)
local above = false
weave.event("learn.threshold.crossed", "number", "Current speed when crossing the limit.")

weave.on("options.changed", function(key, value)
    if key == "limit" then limit = value end
end)

weave.on("session.reset", function()
    above = false
end)

weave.on("tick", function(tick, switched)
    local p = weave.game.player(weave.game.local_id())
    if p[8] ~= 1 then above = false return end
    local speed = math.sqrt(p[3]^2 + p[4]^2)
    local fast = speed >= limit
    if fast and not above and not switched then
        weave.emit("learn.threshold.crossed", speed)
    end
    above = fast
end)
```

<!-- sample:notice.luau -->
```luau
-- id=learn.notice
-- requires=learn.threshold
-- name=速度提醒
-- category=开发示例
-- description=超过设定速度时短暂显示提示。
-- usage=先启用速度提醒服务，进入地图加速。

local remaining = 0
weave.on("learn.threshold.crossed", function(speed)
    remaining = 1
end)
weave.on("frame", function(dt)
    remaining = math.max(0, remaining - dt)
end)
weave.on("session.reset", function()
    remaining = 0
end)
weave.on("hud.draw", function(w, h)
    if remaining > 0 then
        weave.draw.text(12, 140, 10, "到达设定速度", 0xFFD580FF)
    end
end)
```

玩家只想换提示样式时，替换 `learn.notice`。想调速度阈值时，打开 `tw_options learn.threshold`。初次观察到角色时若已超过阈值，上例也会提示一次。若要严格记录连续观测到的变化，参考掉水统计示例中针对第一次采样和角色切换的处理。

## 5. 在现成的插件里试一次

`qm.practice` 和选装的 `example.practice-feedback` 演示了如何只分享对方需要的数据。练习插件控制本地副本，另一个脚本只画存点特效。

1. 启用 Qm 本地练习，阅读授权说明，绑定「进入或退出练习」和「存点」。建议在本地服测试，真实服务器的时间仍然继续。
2. 启用「练习存点星芒」。它通过 `-- requires=qm.practice` 声明依赖，自己无需申请控制权限。
3. 进入练习后手动存点。默认不会出现星芒。打开练习插件的「公开练习状态和手动存点通知」，再存一次，屏幕中心会出现星芒。可以在特效插件中调整持续时间。
4. 关闭公开开关。未公开时 `weave.call("qm.practice.status")` 返回 -1，公开时分别用 0 和 1 表示未练习和练习中。`qm.practice.saved` 只发送手动保存成功时的槽号 1 到 4，不含位置或录像。退出练习可按原快捷键或用 F1 输入 `tw_practice_exit`。

## 6. 共享能力的边界

- 服务适合按需读取，事件适合通知变化。依赖要求写真实 Mod ID，文件名和显示名称都不能代替 ID。
- 每个脚本的表、全局变量和存储独立。通过已注册服务传数据，避免让别的插件改自己的内部表。
- `numbers` 适合扁平数值批次。脚本接到的是 Luau 数字表，原生对象要通过已注册的类型和不透明句柄传递。
- 服务通过同步调用链检查权限。调用者不能凭依赖关系自动获得提供者全部权限。原生代码和跨帧转发仍需独立判断信任。
- 加载器会拒绝循环依赖。A 和 B 都需要共同数据时，把共享部分提取成 C，让 A、B 各自依赖 C。
- 在 `tw_api` 导出的类型文件和说明中核对函数名、参数和权限。新增接口可以先做成第三方服务，再由 Luau 或其他运行时生成绑定。
