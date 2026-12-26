-- id=qm.drafts
-- name=Qm 分频道聊天草稿
-- version=1.1.0
-- default=0
-- category=聊天工具
-- description=用 Esc 收起聊天时，在客户端内存中按本体、分身、公聊和队聊分别保留草稿。
-- usage=重新打开同一频道后自己按回车才发送。带预填内容的绑定优先。未勾选频道遵循原版 cl_chat_reset。断开后清理。脚本看不到未发出的内容。
-- parameters=保留范围
-- tags=qm_chat_save_draft
-- permissions=chat.drafts
-- required=chat.drafts

local o = weave.options
local cfg = {
    mode = o.choice("mode", "保留范围", 1, "公聊和队聊|只公聊|只队聊"),
}
weave.on("options.changed", function(key, value) cfg[key] = value end)
if not weave.allowed("chat.drafts") then print("等待授权 chat.drafts") return end

weave.on("tick",function()
    weave.chat.drafts(cfg.mode~=3,cfg.mode~=2)
end)
