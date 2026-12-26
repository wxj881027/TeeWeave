-- id=qm.word-filter
-- name=Qm 聊天过滤
-- version=2.0.0
-- default=0
-- category=聊天工具
-- description=在本地筛选其他玩家的公开聊天。按字面词表隐藏或遮盖内容，也能用正则表达式隐藏或仅保留命中的整条消息。
-- usage=词表默认开启，可填 广告|推广 并点「应用」。正则默认关闭，开启后可填 ^(广告|推广)[0-9]+$ 并点「应用」。两者同时开启时先按正则筛选，留下的消息再查词表。清空后点「应用」可移除该规则。无效正则保留原值。旧 qm.regex 的表达式需手动重新填写，旧文件请备份保留。
-- parameters=开启屏蔽词、处理方式、匹配方式、大小写、开启正则表达式、命中处理
-- tags=qm_block_words_enabled qm_regex_chat_ignore 本地屏蔽词 正则聊天过滤 qm.regex
-- permissions=chat.filter
-- required=chat.filter
-- texts=words|屏蔽词,pattern|过滤表达式
-- groups=literal_on|字面词表,regex_on|正则表达式
-- conflicts=qm.regex
-- imports=qm.regex|action|regex_action,qm.regex|case|regex_case

local o = weave.options
local cfg = {
    literal_on = o.choice("literal_on", "开启屏蔽词", 1, "开|关"),
    action = o.choice("action", "处理方式", 1, "隐藏整条|整段一颗星|按字符遮盖|按字节遮盖"),
    mode = o.choice("mode", "匹配方式", 1, "包含|整句相等|前缀"),
    case = o.choice("case", "大小写", 1, "忽略英文大小写|区分"),
    regex_on = o.choice("regex_on", "开启正则表达式", 2, "开|关"),
    regex_action = o.choice("regex_action", "命中处理", 1, "隐藏命中|只看命中"),
    regex_case = o.choice("regex_case", "大小写", 1, "忽略英文大小写|区分"),
}
weave.on("options.changed", function(key, value)
    cfg[key] = value
end)
if not weave.allowed("chat.filter") then print("等待授权 chat.filter") return end

local defaults = {words = "", pattern = ""}
local words = weave.storage.read("words") or defaults.words

-- 编译成 Thompson 非确定有限自动机。同一字符位置的每个状态只访问一次，避免嵌套重复导致指数回溯。
local function fold(ch)
    if cfg.regex_case==1 then return string.lower(ch) end
    return ch
end
local function chars(s)
    local out={}
    for _,v in utf8.codes(s) do out[#out+1]=utf8.char(v) end
    return out
end
local classes={
    d=function(s) return s>="0" and s<="9" end,
    w=function(s) return s=="_" or s>="0" and s<="9" or s>="A" and s<="Z" or s>="a" and s<="z" end,
    s=function(s) return s==" " or s=="\t" or s=="\n" or s=="\r" end,
}
local function compile(pattern)
    if pattern=="" then return nil end
    local tokens=chars(pattern)
    assert(#tokens<=96,"超过 96 个字符")
    local pos,count=1,0
    local function pop()
        local s=tokens[pos]
        assert(s,"缺少字符")
        pos+=1
        return s
    end
    local function literal()
        local ch=pop()
        if ch=="\\" then
            local name=pop()
            local fn=classes[string.lower(name)]
            if fn then
                if name==string.lower(name) then return fn end
                return function(s) return not fn(s) end
            end
            assert(not string.find(name,"[%w]"),"不支持的转义或反向引用")
            ch=name
        end
        local v=fold(ch)
        return function(s) return s==v end,v
    end
    local function bracket()
        pop()
        local invert=tokens[pos]=="^"
        if invert then pop() end
        local set={}
        while tokens[pos] and tokens[pos]~="]" do
            local match,left=literal()
            if tokens[pos]=="-" and tokens[pos+1]~="]" then
                pop()
                local _,right=literal()
                assert(left and right and left<=right,"字符范围无效")
                match=function(s) return s>=left and s<=right end
            end
            table.insert(set,match)
        end
        assert(#set>0 and pop()=="]","字符类需要方括号")
        return function(s)
            for _,match in ipairs(set) do if match(s) then return not invert end end
            return invert
        end
    end
    local function state(kind,test)
        count+=1
        return {id=count,kind=kind,test=test}
    end
    local expression
    local function term(depth)
        local head,tip
        while tokens[pos] and tokens[pos]~=")" and tokens[pos]~="|" do
            local ch=tokens[pos]
            local part,tail
            if ch=="(" then
                pop()
                part,tail=expression(depth+1)
                assert(pop()==")","括号未配对")
            else
                if ch=="[" then part=state("match",bracket())
                elseif ch=="." then pop() part=state("match",function() return true end)
                elseif ch=="^" or ch=="$" then part=state(pop())
                else
                    assert(ch~="*" and ch~="+" and ch~="?" and ch~="{" and ch~="}" and ch~="]","意外的重复符或括号")
                    part=state("match",literal())
                end
                tail=state("next")
                part.a=tail
            end
            local repeatOp=tokens[pos]
            if repeatOp=="*" or repeatOp=="?" or repeatOp=="+" then
                pop()
                assert(ch~="^" and ch~="$","不能重复锚点")
                local split,after=state("split"),state("next")
                split.a,split.b=part,after
                if repeatOp=="?" then tail.a=after else tail.a=split end
                if repeatOp~="+" then part=split end
                tail=after
            end
            if tip then tip.a=part else head=part end
            tip=tail
        end
        assert(head,"表达式的一侧为空")
        return head,tip
    end
    expression=function(depth)
        assert(depth<=12,"括号嵌套超过 12 层")
        local start,tail=term(depth)
        while tokens[pos]=="|" do
            pop()
            local alt,last=term(depth)
            local split,after=state("split"),state("next")
            split.a,split.b=start,alt
            tail.a,last.a=after,after
            start,tail=split,after
        end
        return start,tail
    end
    local start,tail=expression(0)
    assert(not tokens[pos],"多余的括号")
    tail.a=state("done")
    return function(line)
        local items=chars(line)
        local current,nextList,stack,seen={},{},{},{}
        for i=1,#items+1 do
            table.insert(current,start)
            local char=items[i] and fold(items[i])
            for _,node in ipairs(current) do
                table.insert(stack,node)
                while #stack>0 do
                    local q=stack[#stack]
                    stack[#stack]=nil
                    if seen[q.id]==i then continue end
                    seen[q.id]=i
                    if q.kind=="done" then return true end
                    if q.kind=="match" then
                        if char and q.test(char) then table.insert(nextList,q.a) end
                    elseif q.kind=="split" then
                        table.insert(stack,q.a)
                        table.insert(stack,q.b)
                    elseif q.kind=="next" or q.kind=="^" and i==1 or q.kind=="$" and not char then
                        table.insert(stack,q.a)
                    end
                end
            end
            table.clear(current)
            current,nextList=nextList,current
        end
        return false
    end
end
local raw=weave.storage.read("pattern") or defaults.pattern
local filter
local function refresh(pattern,save)
    local ok,nextFilter=pcall(compile,pattern)
    if not ok then print("正则未生效",tostring(nextFilter)) return end
    if save and not weave.storage.write("pattern",pattern) then print("保存失败") return end
    raw,filter=pattern,nextFilter
    if save then print("已更新","pattern") end
end
refresh(raw,false)

weave.on("options.text", function(key, value)
    if key == "pattern" then
        refresh(if value == "-" then defaults.pattern else value, true)
    elseif key == "words" and #value <= 512 then
        local nextWords = if value == "-" then defaults.words else value
        if weave.storage.write("words", nextWords) then
            words = nextWords
            print("已更新", key)
        else
            print("保存失败")
        end
    end
end)
weave.on("options.changed", function(key)
    if key == "regex_case" then
        filter = nil
        refresh(raw, false)
    end
end)

weave.on("chat.review", function(_, line)
    -- 先用未经遮盖的原文进行整条筛选。已排除的消息不再提交局部遮盖请求。
    if cfg.regex_on == 1 and filter and filter(line) == (cfg.regex_action == 1) then
        weave.chat.hide()
        return
    end
    if cfg.literal_on ~= 1 or words == "" then return end
    local hay = if cfg.case == 1 then string.lower(line) else line
    for item in string.gmatch(words, "[^|]+") do
        local word = if cfg.case == 1 then string.lower(item) else item
        local pos,finish = string.find(hay, word, 1, true)
        while pos and (cfg.mode == 1 or cfg.mode == 2 and hay == word or cfg.mode == 3 and pos == 1) do
            if cfg.action == 1 or not weave.chat.mask(pos,finish,cfg.action-2) then weave.chat.hide() return end
            pos,finish = string.find(hay,word,finish+1,true)
        end
    end
end)
