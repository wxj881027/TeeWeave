-- id=qm.word-filter
-- name=Qm 本地屏蔽词
-- version=1.0.0
-- default=0
-- permissions=chat.filter

-- 过滤命中自定义词表的其他玩家公开聊天。原文不写入文件，也不会上传。
-- 操作 F1 输入 tw_text qm.word-filter words 词一|词二 。默认空词表，输入 - 清空。只支持字面量。
local o = weave.options
local cfg = {
    action = o.choice("action", "处理方式", 1, "隐藏整条|整段一颗星|按字符遮盖|按字节遮盖"),
    mode = o.choice("mode", "匹配方式", 1, "包含|整句相等|前缀"),
    case = o.choice("case", "大小写", 1, "忽略英文大小写|区分"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.filter") then print("等待授权 chat.filter") return end

local defaults = {words = ""}
local text = {}
for key, value in pairs(defaults) do text[key] = weave.storage.read(key) or value end
weave.on("options.text", function(key, value)
    if defaults[key] == nil or #value > 512 then print("请检查参数名和长度") return end
    local nextText = if value == "-" then defaults[key] else value
    if weave.storage.write(key, nextText) then text[key] = nextText print("已更新", key) else print("保存失败", key) end
end)
weave.on("chat.review", function(_, line)
    if text.words == "" then return end
    local hay = if cfg.case == 1 then string.lower(line) else line
    for item in string.gmatch(text.words, "[^|]+") do
        local word = if cfg.case == 1 then string.lower(item) else item
        local pos,finish = string.find(hay, word, 1, true)
        while pos and (cfg.mode == 1 or cfg.mode == 2 and hay == word or cfg.mode == 3 and pos == 1) do
            if cfg.action == 1 or not weave.chat.mask(pos,finish,cfg.action-2) then weave.chat.hide() return end
            pos,finish = string.find(hay,word,finish+1,true)
        end
    end
end)
