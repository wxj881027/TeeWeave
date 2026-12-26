-- id=test.consumer
-- requires=qm.practice

-- 消费者不申请任何权限。应能读取公开状态，但不能借提供者执行受限操作。
assert(not weave.allowed("game.practice"))
local pending = false
weave.on("qm.practice.saved", function(slot)
    assert(slot == 1 and not pending)
    pending = true
end)
local last
weave.on("frame", function()
    local current = weave.qm.practice.status()
    if current ~= last then
        print("TW_STATUS", current)
        last = current
    end
    if pending then
        assert(current == 1)
        print("TW_SAVED")
        pending = false
    end
end)
