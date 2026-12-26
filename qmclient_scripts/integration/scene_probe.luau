-- id=test.scene
-- 测试只观察开发客户端收到的两个快照，不影响选角和主相机。
local paired, last, ticks = false, nil, 0
local function position(conn)
    local snap = weave.game.snapshot(conn)
    for i = 3, #snap, 9 do
        if snap[i] == snap[2] then return snap[i + 1], snap[i + 2] end
    end
end

weave.on("tick", function()
    local main, y1 = position(0)
    if not main then return end
    local dummy, y2 = position(1)
    local active = weave.game.connection()
    local phase
    if not dummy then
        phase = if paired then "LEFT" else "SOLO"
    else
        paired = true
        phase = if active == 1 then "DUMMY" else "MAIN"
        if math.abs(main - dummy) > 720 then
            phase ..= "_FAR"
        end
    end
    if phase ~= last then
        last, ticks = phase, 0
    end
    ticks += 1
    if ticks == 8 or ticks % 25 == 0 then
        print("TW_VIEW_" .. phase, main, y1, dummy, y2)
    end
end)
