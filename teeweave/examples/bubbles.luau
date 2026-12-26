-- id=example.bubbles
-- name=公开聊天气泡
-- version=1.1.0
-- author=TeeWeave
-- category=聊天工具
-- description=将收到的公开聊天显示在发言者头顶。只在本机绘制。
-- usage=打开专属面板调整气泡时长、字号和样式，在游戏中收到公开聊天后查看。
-- parameters=显示时长、字号、气泡底色
-- tags=气泡 聊天 文字

local draw = weave.draw
local durations = {2, 4, 8, 12}
local sizes = {11, 14, 17, 20}
local colors = {0x10223400, 0x073D4400, 0x3E2C5400, 0x5C323500}
local function readChoice(key, options, fallback)
    local value = tonumber(weave.storage.read(key) or "")
    return if table.find(options, value) then value else fallback
end
local duration = readChoice("duration", durations, 8)
local fontSize = readChoice("font", sizes, 14)
local color = readChoice("color", colors, colors[1])
local saved = true
local messages = {}
local now = 0

weave.on("session.reset", function()
    table.clear(messages)
    now = 0
end)

weave.on("frame", function(dt)
    now += dt
end)

-- 只订阅已被原版接收的公开消息。限制单行长度，避免截断 UTF-8 码点。
weave.on("chat.message", function(id, text)
    text = string.gsub(text, "%c", " ")
    local cut = utf8.offset(text, 33)
    if cut and cut <= #text then
        text = string.sub(text, 1, cut - 1) .. "…"
    end
    messages[id] = {name = weave.game.name(id), text = text, start = now}
end)

local function bubble(x, bottom, size, text, alpha)
    local bounds = draw.measure(size, text)
    local w, h = bounds[1] + 20, bounds[2] + 12
    draw.rect(x - w / 2, bottom - h, w, h, color + math.floor(230 * alpha), 7)
    draw.text(x - bounds[1] / 2, bottom - h + 6, size, text, 0xFFFFFF00 + math.floor(255 * alpha))
end

-- 只有固定字号和有限文案的按钮使用缓存。聊天内容不进入此表。
local durationLabels = {"2 秒", "4 秒", "8 秒", "12 秒"}
local sizeLabels = {"11", "14", "17", "20"}
local colorLabels = {"深海", "松绿", "紫罗兰", "陶红"}
local labelWidths = {}
local panelW, panelH = 0, 0
local function center(x, y, text, ink)
    local width = labelWidths[text]
    if not width then
        width = draw.measure(15, text)[1]
        labelWidths[text] = width
    end
    draw.text(x - width / 2, y, 15, text, ink)
end

local function restore(key, current, default)
    if current == default then return current end
    if weave.storage.write(key, tostring(default)) then return default end
    saved = false
    return current
end

-- 面板中的控件、即时预览和保存逻辑都在脚本里。只有实际选择改变时才写入。
weave.on("settings.draw", function(w, h, mx, my, clicked)
    if w ~= panelW or h ~= panelH then
        panelW, panelH = w, h
        table.clear(labelWidths)
    end
    local function choices(y, key, label, items, names, current)
        local start = math.min(160, w * 0.29)
        local width = (w - start - 20) / #items
        draw.text(18, y + 8, 15, label, 0xE2F3FCFF)
        for i, value in ipairs(items) do
            local x = start + (i - 1) * width
            local hover = mx >= x and mx < x + width - 6 and my >= y and my < y + 34
            if hover and clicked and current ~= value then
                saved = weave.storage.write(key, tostring(value))
                if saved then current = value end
            end
            local selected = current == value
            local fill = if selected then 0x6DE6D7FF elseif hover then 0x386076FF else 0x203E53FF
            draw.rect(x, y, width - 6, 34, fill, 6)
            center(x + (width - 6) / 2, y + 8, names[i], if selected then 0x082537FF else 0xECF5FBFF)
        end
        return current
    end

    draw.rect(12, 10, w - 24, 125, 0x1B3348FF, 8)
    draw.text(27, 23, 14, "公开聊天气泡", 0x8EEFE1FF)
    draw.rect(w / 2 - 27, 87, 54, 4, 0x71D6CAFF, 2)
    center(w / 2, 97, "TeeWeave", 0xCFE4F6FF)
    duration = choices(162, "duration", "显示时长", durations, durationLabels, duration)
    fontSize = choices(211, "font", "字号", sizes, sizeLabels, fontSize)
    color = choices(260, "color", "气泡底色", colors, colorLabels, color)
    bubble(w / 2, 77, fontSize * 1.4, "下一关见！", 1)
    local resetX = w - 144
    local hover = mx >= resetX and mx < w - 24 and my >= 310 and my < 344
    if hover and clicked then
        saved = true
        duration = restore("duration", duration, 8)
        fontSize = restore("font", fontSize, 14)
        color = restore("color", color, colors[1])
    end
    draw.rect(resetX, 310, 120, 34, if hover then 0x386076FF else 0x203E53FF, 6)
    center(resetX + 60, 318, "恢复默认值", 0xECF5FBFF)
    draw.text(18, 317, 14, if saved then "即时生效，自动保存。" else "写入失败，请重试。",
        if saved then 0xA2BCCCFF else 0xFF9B8AFF)
end)

weave.on("world.after_names", function()
    for id, message in pairs(messages) do
        local age = now - message.start
        if age >= duration or weave.game.name(id) ~= message.name then
            messages[id] = nil
            continue
        end
        local anchor = weave.game.anchor(id)
        if #anchor == 0 then continue end

        local alpha = math.clamp(math.min(age * 6, duration - age), 0, 1)
        bubble(anchor[1], anchor[2] - 5 - 7 * (1 - alpha), fontSize, message.text, alpha)
    end
end)
