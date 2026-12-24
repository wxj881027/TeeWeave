-- id=mini.view
-- name=分身小窗

-- 在线优先显示另一条连接，单人时预览当前角色。只读服务器快照，不切换控制角色。
local WIDTH, HEIGHT, SCALE = 116, 68, 0.18
local mapWidth, mapHeight, gameLayer
local lastCol, lastRow
local batch, packed = {}, nil

weave.on("game.map_ready", function(w, h)
    mapWidth, mapHeight = w, h
    gameLayer, lastCol, lastRow = nil, nil, nil
    local info = weave.map.info()
    for i = 0, info[4] - 1 do
        local layer = weave.map.layer(i)
        if layer[1] == 2 and layer[5] == 1 then gameLayer = i end
    end
end)

weave.on("session.reset", function()
    gameLayer, packed = nil, nil
    table.clear(batch)
end)

-- 每次跨过格子边界时重新收集视口内的实体，缓存扁平绘制数据。
local function prepareTiles(cx, cy)
    local col, row = math.floor(cx / 32), math.floor(cy / 32)
    if lastCol == col and lastRow == row then return end
    lastCol, lastRow, packed = col, row, nil
    table.clear(batch)
    local rx = math.ceil(WIDTH / (64 * SCALE))
    local ry = math.ceil(HEIGHT / (64 * SCALE))
    local left, right = math.max(col - rx, 0), math.min(col + rx, mapWidth - 1)
    if left > right then return end
    for y = math.max(row - ry, 0), math.min(row + ry, mapHeight - 1) do
        local cells = weave.map.tiles(gameLayer, y * mapWidth + left, right - left + 1)
        for i = 1, #cells, 2 do
            if cells[i] == 0 then continue end
            local n = #batch
            batch[n+1], batch[n+2] = (left + (i - 1) / 2) * 32, y * 32
            batch[n+3], batch[n+4] = 32, 32
            batch[n+5], batch[n+6], batch[n+7] = cells[i], cells[i + 1], 0xFFFFFFDF
        end
    end
    if #batch > 0 then
        packed = buffer.create(#batch * 8)
        for i, value in batch do buffer.writef64(packed, (i - 1) * 8, value) end
    end
end

weave.on("hud.draw", function(width, height)
    if not gameLayer or width < WIDTH + 20 or height < HEIGHT + 30 then return end
    local active = weave.game.connection()
    if active < 0 then return end
    local conn = 1 - active
    local snap = weave.game.snapshot(conn)
    if #snap == 0 then
        conn = active
        snap = weave.game.snapshot(active)
    end
    local cx, cy
    for i = 3, #snap, 9 do
        if snap[i] == snap[2] then
            cx, cy = snap[i+1], snap[i+2]
            break
        end
    end
    if not cx or math.abs(cx) > 16000000 or math.abs(cy) > 16000000 then return end
    prepareTiles(cx, cy)
    local x, y = width - WIDTH - 10, 34
    weave.draw.rect(x - 2, y - 14, WIDTH + 4, HEIGHT + 16, 0x101928E8, 3)
    local title = if conn == active then "当前视角" elseif conn == 1 then "分身" else "主身"
    weave.draw.text(x + 3, y - 13, 8, title, 0xBFE3FFFF)
    weave.draw.viewport(x, y, WIDTH, HEIGHT, cx, cy, SCALE)
    if packed then weave.draw.tiles(-2, packed) end
    for i = 3, #snap, 9 do
        local px, py = snap[i+1], snap[i+2]
        if math.abs(px - cx) > 600 or math.abs(py - cy) > 400 then continue end
        if snap[i+6] > 0 and math.abs(snap[i+7] - px) < 2048 and math.abs(snap[i+8] - py) < 2048 then
            weave.draw.line(px, py, snap[i+7], snap[i+8], 0xFFFFFFFF)
        end
        local color = if snap[i] == snap[2] then 0x53E6BBFF else 0xFFE1ABFF
        weave.draw.rect(px - 14, py - 14, 28, 28, color, 14)
    end
    weave.draw.reset_view()
end)
