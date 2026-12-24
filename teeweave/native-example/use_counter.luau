-- id=counter.client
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
