-- id=counter.client
-- name=计数器调用示例
-- author=TeeWeave
-- version=1.0.0
-- category=开发示例
-- description=调用原生计数器，检查服务返回值与收到的事件是否一致。
-- usage=需要启用 TeeWeave Counter。切换游戏会话后，在 F1 控制台查看计数。
-- requires=counter

local count = weave.counter.open(40)
local last = 0
weave.on("counter.changed", function(n)
    last = n
end)
weave.on("session.reset", function()
    local value = weave.counter.add(count, 2)
    assert(last == value)
    weave.log("Counter", value)
end)
