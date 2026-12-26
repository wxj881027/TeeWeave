-- id=mod.center
-- name=插件中心
-- version=1.1.0
-- category=插件管理
-- description=用双栏面板浏览插件、筛选状态、切换开关并调整效果参数。
-- usage=授权后接管插件页。点「使用与按键」进入完整说明和按键设置，点上方「内置管理」可随时返回客户端页面。
-- tags=插件中心 管理 搜索 设置
-- author=TeeWeave
-- default=0
-- replaces=manager
-- permissions=ui.manager
-- required=ui.manager

-- 权限由原版管理页授予。未授权时不接管页面，也不在后台收集插件信息。
if not weave.allowed("ui.manager") then return end

local m, d = weave.manager, weave.draw
local rect, text, line = d.rect, d.text, d.line
local white, body, soft, muted = 0xF6FAFFFF, 0xD8E4F2FF, 0xA1B5CBFF, 0x7189A4FF
local surface, raised, active, track = 0x152235FF, 0x23344AFF, 0x21454FFF, 0x374D63FF
local accent, amber, dark = 0x63E8C4FF, 0xFFBE80FF, 0x0E1B28FF
local selectedId, selected, filter, offset, firstOption = "", nil, 1, 0, 1
local pressed, selectionY, togglePosition, priorW, priorH = nil, nil, nil, 0, 0
local widths, filtered, cached = {}, {}, 0
local listReveal, detailReveal, previousSelection = 0, 0, nil
local mx, my, down, held, up, zh, progress = -1, -1, false, false, false, true, 1

local function tr(cn, en) return if zh then cn else en end
local function width(size, value)
    local key = tostring(size) .. "/" .. value
    local n = widths[key]
    if not n then
        if cached >= 1024 then table.clear(widths) cached = 0 end
        cached += 1
        n = d.measure(size, value)[1]
        widths[key] = n
    end
    return n
end
local function fit(size, value, limit)
    if #value > 512 then value = string.sub(value, 1, (utf8.offset(value, 100) or 1) - 1) .. "…" end
    -- 超长的自定义标题只测量可能放得下的部分，避免首次为整行不可见字符创建字形。
    local endAt = utf8.offset(value, math.ceil(limit * 1.6 / size) + 4)
    if endAt and endAt <= #value then value = string.sub(value, 1, endAt - 1) .. "…" end
    if width(size, value) <= limit then return value end
    local lo, hi = 0, utf8.len(value) or 0
    while hi - lo > 1 do
        local n = math.floor((lo + hi) * 0.5)
        local prefix = string.sub(value, 1, utf8.offset(value, n + 1) - 1)
        if width(size, prefix .. "…") > limit then hi = n else lo = n end
    end
    return string.sub(value, 1, utf8.offset(value, lo + 1) - 1) .. "…"
end
local function center(x, y, size, value, ink)
    text(x - width(size, value) * 0.5, y - size * 0.53, size, value, ink)
end
local function near(x, y, w, h)
    return mx >= x and mx < x + w and my >= y and my < y + h
end
local function hit(key, x, y, w, h)
    local over = near(x, y, w, h)
    if down and over then pressed = key end
    return up and over and pressed == key
end
local function button(key, x, y, w, label, primary)
    local over = near(x, y, w, 26)
    rect(x, y, w, 26, if primary then (if over then 0x94F6DFFF else accent) elseif over then track else raised, 7)
    center(x + w * 0.5, y + 13, 13, label, if primary then dark elseif over then white else body)
    return hit(key, x, y, w, 26)
end
local function arrow(key, x, y, dir)
    local ink = if near(x, y, 24, 24) then white else soft
    rect(x, y, 24, 24, if ink == white then track else raised, 6)
    line(x + 12 - dir * 2, y + 7, x + 12 + dir * 3, y + 12, ink)
    line(x + 12 + dir * 3, y + 12, x + 12 - dir * 2, y + 17, ink)
    return hit(key, x, y, 24, 24)
end

-- 图案只参与展示。任何来源的 Mod 都使用相同的参数查询和提交路径。
local function icon(id, x, y, s)
    local k = s / 32
    local function box(a, b, w, h, color, r)
        rect(x + a * k, y + b * k, w * k, h * k, color, r * k)
    end
    if id == "mini.view" then
        box(0, 0, 32, 32, 0x264D54FF, 9)
        box(6, 8, 20, 16, accent, 4)
        box(8, 10, 16, 12, 0x173442FF, 2)
        box(14, 12, 8, 6, accent, 1.5)
    elseif id == "example.comet" or string.find(id, "trail", 1, true) then
        box(0, 0, 32, 32, 0x4E3630FF, 9)
        box(14, 6, 12, 12, amber, 6)
        box(9, 17, 6, 6, 0xFF9864FF, 3)
        box(5, 23, 3, 3, 0xFF9864FF, 2)
    elseif string.find(id, "bubble", 1, true) or string.find(id, "chat", 1, true) then
        box(0, 0, 32, 32, 0x39345AFF, 9)
        box(6, 7, 20, 15, 0xC5AEFFFF, 5)
        box(9, 18, 4, 7, 0xC5AEFFFF, 2)
        for dx = 10, 20, 5 do box(dx, 13, 2.5, 2.5, 0x39345AFF, 2) end
    elseif string.find(id, "freeze", 1, true) then
        box(0, 0, 32, 32, 0x253F5DFF, 9)
        local a = 0x86CCFFFF
        if id == "freeze.stats" then
            for i = 1, 3 do box(1 + i * 6, 22 - i * 5, 4, 2 + i * 5, a, 1.5) end
        else
            for i = 0, 5 do
                local dx, dy = math.cos(i * math.pi / 3), math.sin(i * math.pi / 3)
                line(x + s / 2, y + s / 2, x + (16 + dx * 10) * k, y + (16 + dy * 10) * k, a)
                box(14 + dx * 8, 14 + dy * 8, 4, 4, a, 2)
            end
        end
    elseif id == "mod.center" then
        box(0, 0, 32, 32, 0x3E3D32FF, 9)
        for i = 1, 3 do
            box(7, i * 6 + 3, 18, 2, 0xFFE19AFF, 1)
            box(if i == 2 then 17 else 9, i * 6 + 1, 6, 6, 0xFFE19AFF, 3)
        end
    else
        box(0, 0, 32, 32, 0x293D55FF, 9)
        for i = 0, 3 do box(7 + i % 2 * 10, 7 + math.floor(i / 2) * 10, 8, 8, if i == 1 then accent else soft, 2) end
    end
end

local function choose(row)
    selected = row
    selectedId = if row then m.field(row, "id") else ""
    pressed, firstOption, togglePosition = nil, 1, nil
end
local function matches(state)
    return filter == 1 or (filter == 2 and (state == 1 or state == 4)) or (filter == 3 and state == 0)
end
local function list(w, h, rows, states, focus, wheel)
    local count = 0
    for _, s in ipairs(states) do if s == 1 or s == 4 then count += 1 end end
    rect(0, 0, w, h, 0x0E1A2AFF, 14)
    text(17, 14, 19, tr("插件中心", "Mods"), white)
    local running = tostring(count) .. " / " .. tostring(#states)
    local rw = width(12, running)
    rect(w - rw - 38, 13, rw + 24, 22, 0x1B3542FF, 11)
    rect(w - rw - 30, 21, 6, 6, accent, 3)
    text(w - rw - 23, 17, 12, running, accent)
    local labels = if zh then {"全部", "运行中", "已关闭"} else {"All", "Active", "Off"}
    local tw = (w - 28) / 3
    rect(12, 45, w - 24, 29, 0x18283AFF, 8)
    for i, label in ipairs(labels) do
        local x = 14 + (i - 1) * tw
        if hit("filter" .. i, x, 46, tw, 27) then filter, offset, selectionY = i, 0, nil end
        if filter == i then rect(x, 47, tw, 25, track, 7) end
        center(x + tw / 2, 59.5, 13, label, if filter == i or near(x, 46, tw, 27) then white else soft)
    end
    if focus ~= "" then filter, selectedId, selected = 1, focus, nil end
    if selected == nil and selectedId == "" and filter == 1 then
        for _, row in ipairs(rows) do
            if states[row] == 1 and m.info(row)[2] > 0 then choose(row) break end
        end
    end
    table.clear(filtered)
    for _, row in ipairs(rows) do
        if matches(states[row]) then table.insert(filtered, row) end
    end
    local pos = selected and table.find(filtered, selected)
    if not pos or m.field(selected, "id") ~= selectedId then
        pos = nil
        if selectedId ~= "" then
            for i, row in ipairs(filtered) do
                if m.field(row, "id") == selectedId then pos = i break end
            end
        end
        choose(filtered[pos or 1])
        offset, selectionY = math.max(0, (pos or 1) - 2), nil
    end
    local visible = math.max(1, math.floor((h - 92) / 48))
    local rowH = math.min(58, (h - 92) / visible)
    -- 字形按字号生成。OpenGL 冷启动时分帧显示新条目，避免首帧同步栅格化整页中文。
    listReveal = math.min(visible, listReveal + 3)
    if near(0, 0, w, h) then offset -= wheel end
    offset = math.clamp(offset, 0, math.max(0, #filtered - visible))
    if #filtered > visible then
        local rail = rowH * visible
        rect(w - 5, 84 + rail * offset / #filtered, 2.5, rail * visible / #filtered, muted, 1)
    end
    if #filtered == 0 then
        center(w / 2, 120, 14, tr("没有匹配的插件", "No matches"), soft)
        return
    end
    for i = 1, listReveal do
        local row = filtered[offset + i]
        if not row then break end
        if hit("row" .. row, 8, 84 + (i - 1) * rowH, w - 16, rowH - 2) then choose(row) end
    end
    local index = table.find(filtered, selected)
    if index and index > offset and index <= offset + visible then
        local target = 84 + (index - offset - 1) * rowH
        selectionY = if selectionY and wheel == 0 then selectionY + (target - selectionY) * progress else target
        rect(9, selectionY, w - 18, rowH - 3, active, 9)
        rect(9, selectionY + rowH / 2 - 13, 3, 23, accent, 1.5)
    else selectionY = nil end
    for i = 1, listReveal do
        local row = filtered[offset + i]
        if not row then break end
        local id = m.field(row, "id")
        local y = 84 + (i - 1) * rowH
        local cy = y + rowH / 2 - 1
        if row ~= selected and near(9, y, w - 18, rowH - 3) then rect(9, y, w - 18, rowH - 3, 0x26394CBB, 8) end
        icon(id, 20, cy - 16, 32)
        text(62, cy - 17, 15, fit(15, m.field(row, "name"), w - 96), if row == selected then white else body)
        text(62, cy + 2, 11, fit(11, id, w - 96), if row == selected then 0x9DCECBFF else muted)
        local s = states[row]
        rect(w - 28, cy - 3, 6, 6, if s == 1 then accent elseif s == 0 then track else amber, 3)
    end
end

local function request(action, index, value)
    m.request(selected, action, index or 0, value or 0)
end
local function step(key, x, y, sign, enabled)
    local over = enabled and near(x, y, 23, 24)
    rect(x, y, 23, 24, if over then track else raised, 6)
    local ink = if not enabled then muted elseif over then white else soft
    rect(x + 6, y + 11, 11, 1.6, ink, 1)
    if sign == 1 then rect(x + 10.7, y + 6, 1.6, 11, ink, 1) end
    return enabled and hit(key, x, y, 23, 24)
end
local function setting(index, x, y, w)
    local p = m.option(selected, index)
    local v, low, high, choices = p[1], p[2], p[3], p[5]
    local labelW = math.min(math.max(110, w * 0.30), 195)
    text(x, y - 8, 14, fit(14, m.label(selected, index, 0), labelW - 9), body)
    local left, right = x + labelW, x + w
    if choices > 0 then
        local room = right - left
        local columns = room / choices
        local multi = columns >= 56 and choices <= 6
        if multi then
            for j = 1, choices do
                if width(13, m.label(selected, index, j)) > columns - 10 then multi = false break end
            end
        end
        if multi then
            rect(left, y - 14, room, 28, dark, 7)
            for j = 1, choices do
                local xx = left + columns * (j - 1)
                if j == v then rect(xx + 2, y - 12, columns - 4, 24, active, 6) end
                local ink = if j == v then accent elseif near(xx, y - 14, columns, 28) then white else soft
                center(xx + columns / 2, y, 13, m.label(selected, index, j), ink)
                if hit("pick" .. index .. "/" .. j, xx, y - 14, columns, 28) and j ~= v then request("set", index, j) end
            end
        else
            if arrow("prev" .. index, left, y - 12, -1) then request("set", index, if v == low then high else v - 1) end
            center(left + room / 2, y, 13, fit(13, m.label(selected, index, v), room - 60), accent)
            if arrow("next" .. index, right - 24, y - 12, 1) then request("set", index, if v == high then low else v + 1) end
        end
        return
    end
    local numW = math.max(48, width(14, tostring(low)) + 8, width(14, tostring(high)) + 8)
    local rail = math.max(10, right - left - numW - 76)
    local key = "slide" .. index
    if down and near(left - 5, y - 14, rail + 10, 28) then pressed = key end
    local drag = pressed == key and (held or up)
    local t = (v - low) / math.max(1, high - low)
    if drag then
        t = math.clamp((mx - left) / rail, 0, 1)
        local candidate = math.floor(low + t * (high - low) + 0.5)
        if up and candidate ~= v then request("set", index, candidate) end
        v = candidate
    end
    rect(left, y - 2, rail, 4, track, 2)
    rect(left, y - 2, rail * t, 4, accent, 2)
    local r = if drag or near(left - 5, y - 12, rail + 10, 24) then 7 else 5
    rect(left + rail * t - r, y - r, r * 2, r * 2, if drag then accent else white, r)
    if step("minus" .. index, right - numW - 46, y - 12, -1, v > low) then request("set", index, v - 1) end
    center(right - 23 - numW / 2, y, 14, tostring(v), if drag then accent else white)
    if step("plus" .. index, right - 23, y - 12, 1, v < high) then request("set", index, v + 1) end
end

local function detail(x, w, h, states, wheel, feedback)
    rect(x, 0, w, h, surface, 14)
    local cx = x + w / 2
    if not selected then
        icon("mod.center", cx - 24, h / 2 - 62, 48)
        center(cx, h / 2 + 14, 17, tr("找不到插件", "No mods found"), white)
        center(cx, h / 2 + 43, 14, tr("清空搜索框，或选择「全部」", "Clear the search or select All"), soft)
        return
    end
    if previousSelection ~= selectedId then
        detailReveal, previousSelection = 0, selectedId
    end
    detailReveal += 1
    local state, info = states[selected], m.info(selected)
    local on, count, custom, direct = info[1] == 1, info[2], info[3] == 1, info[4] == 1
    local left, right, room = x + 20, x + w - 20, w - 40
    local name = m.field(selected, "name")
    local lang, version = m.field(selected, "runtime"), m.field(selected, "version")
    local deps = m.field(selected, "requires")
    local summary = m.field(selected, "description")
    local review = not direct and not on and (info[5] > 0 or lang == "DLL")
    local status = if zh then {"已关闭", "运行中", "待处理", "重启生效", "重启停用"} else {"Off", "Running", "Needs setup", "Pending", "Until restart"}
    local stateInk = if state == 1 then accent elseif state == 0 then soft else amber
    icon(selectedId, left, 19, 45)
    local titleW = room - 58 - 133
    text(left + 58, 18, 20, fit(20, if name == "" then tr("无效插件", "Invalid mod") else name, titleW), white)
    local subtitle = lang .. (if version ~= "" then "  " .. version else "") .. "    /    " .. selectedId
    text(left + 58, 46, 12, fit(12, subtitle, titleW), soft)
    if direct then
        local target = if on then 1 else 0
        togglePosition = if togglePosition then togglePosition + (target - togglePosition) * progress else target
        local color = if on then accent elseif near(right - 46, 28, 46, 26) then muted else track
        rect(right - 46, 29, 46, 24, color, 12)
        rect(right - 43 + 22 * togglePosition, 32, 18, 18, if on then dark else white, 9)
        local label = status[state + 1]
        text(right - 57 - width(13, label), 34, 13, label, stateInk)
        if hit("toggle", right - 53, 21, 60, 40) then request("toggle") end
    else
        local caption = if review then tr("启用并确认", "Review access") else tr("使用与按键", "Setup & keys")
        if button("review", right - 110, 28, 110, caption, review) then request(if review then "review" else "details") end
    end
    if summary ~= "" then
        text(left, 74, 13, fit(13, summary, room), body)
    end
    rect(left, 98, room, 1, raised, 0)
    if detailReveal == 1 then return end
    local foot = h - 50
    rect(left, foot, room, 1, raised, 0)
    if button("details", right - 104, foot + 12, 104, tr("使用与按键", "Setup & keys"), false) then request("details") end
    local tip = if deps ~= "" then tr("依赖  ", "Requires  ") .. deps
        elseif not direct then status[state + 1] .. "   ·   " .. tr("由客户端确认开关", "Confirm changes in host")
        elseif count > 0 then tr("修改后自动保存", "Changes are saved automatically")
        else tr("由 TeeWeave 管理", "Managed by TeeWeave")
    text(left, foot + 18, 13, fit(13, if feedback ~= "" then feedback else tip, room - 120), if feedback ~= "" then accent else soft)

    if count == 0 then
        local title, desc, action
        if not on then
            title, desc = tr("插件已关闭", "Mod disabled"), tr("启用后可以使用插件提供的功能和参数。", "Enable the mod to load its features and options.")
            action = if direct then "toggle" elseif review then "review" else "details"
        elseif state ~= 1 then
            title, desc, action = status[state + 1], tr("进入内置管理页查看按键、依赖和状态。", "Check keys and dependencies in the host."), "details"
        elseif custom then
            title, desc, action = tr("自定义选项", "Custom options"), tr("这个插件提供了独立的参数面板。", "This mod provides a custom settings panel."), "custom"
        else
            title, desc = tr("正在运行", "Running"), tr("这个插件没有公开可调整的参数。", "This mod has no adjustable options.")
        end
        local cy = (foot + 82) / 2 - 18
        center(cx, cy - 20, 19, title, white)
        center(cx, cy + 11, 14, fit(14, desc, room), soft)
        if action then
            local label = if action == "toggle" or action == "review" then tr("启用插件", "Enable") elseif action == "custom" then tr("打开选项", "Open options") else tr("查看详情", "Show details")
            if button("empty", cx - 62, cy + 43, 124, label, true) then request(action) end
        end
        return
    end

    local top = 143
    local visible = math.max(1, math.floor((foot - top - 3) / 35))
    local rowH = math.min(48, (foot - top - 3) / math.min(count, visible))
    text(left, 111, 16, tr("效果参数", "Settings"), white)
    if button("reset", right - 84, 107, 84, tr("恢复默认", "Reset"), false) then request("reset") end
    if custom and button("custom", right - 175, 107, 83, tr("自定义", "Custom"), false) then request("custom") end
    if count > visible then
        local px = right - (if custom then 275 else 186)
        if near(x, 80, w, foot - 80) then firstOption -= wheel end
        if arrow("earlier", px, 108, -1) then firstOption -= visible end
        if arrow("later", px + 65, 108, 1) then firstOption += visible end
        firstOption = math.clamp(firstOption, 1, count - visible + 1)
        center(px + 44, 120, 11, tostring(firstOption) .. "/" .. count, soft)
    else firstOption = 1 end
    for j = 0, math.min(count - firstOption, visible - 1, (detailReveal - 2) * 3 - 1) do
        local y = top + rowH * j
        if j ~= 0 then rect(left, y, room, 0.7, 0x2C4054AA, 0) end
        setting(firstOption + j, left, y + rowH / 2, room)
    end
end

weave.on("manager.replace", function(w, h, x, y, click, holding, release, wheel, chinese, dt, rows, states, focus, feedback)
    if w < 559 or h < 310 then return false end
    mx, my, down, held, up, zh = x, y, click, holding, release, chinese
    if w ~= priorW or h ~= priorH then
        listReveal, detailReveal = 0, 0
    end
    if w ~= priorW or h ~= priorH or dt <= 0 then
        table.clear(widths)
        cached = 0
        priorW, priorH, selectionY, pressed = w, h, nil, nil
    end
    if down or not (held or up) then pressed = nil end
    progress = if dt > 0 then 1 - math.exp(-27 * dt) else 1
    local leftW = math.clamp(w * 0.32, 184, 326)
    list(leftW, h, rows, states, focus, wheel)
    detail(leftW + 10, w - leftW - 10, h, states, wheel, feedback)
    if up then pressed = nil end
    return true
end)
