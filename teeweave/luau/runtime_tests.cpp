#include "example_tests.h"
#include "runtime_fixture.h"

#include <algorithm>
#include <chrono>

namespace
{
void Sandbox()
{
	SHost A;
	Check(A.Load(R"(
		assert(io == nil and os == nil and debug == nil and require == nil)
		assert(getfenv == nil and setfenv == nil and loadstring == nil)
		assert(weave.id == "demo" and weave.allowed("draw") and not weave.allowed("chat.private"))
		assert(not pcall(function() weave.test.echo = 1 end))
		assert(not pcall(function() weave.call("denied") end))
		assert(not pcall(function() weave.call("test.echo\0sneak", "data") end))
		counter = 19
		weave.on("tick", function() counter += 1 return counter end)
	)"), "sandbox functions");
	SHost B;
	Check(B.Load("assert(counter == nil)"), "private globals");
	Check(A.m_Event.Fire().number == 20 && A.m_Event.Fire().number == 21, "persistent state");
}

void Registry()
{
	SHost Host;
	Check(Host.Load(R"(
		assert(weave.test.hidden == nil)
		assert(weave.test.arrays.sum({1,2}, table.create(50, 3)) == 5)
		local a, b = buffer.create(16), buffer.create(400)
		buffer.writef64(a, 8, 12.5)
		buffer.writef64(b, 392, -2.5)
		assert(weave.test.arrays.sum(a, b) == 10)
		assert(weave.test.arrays.sum({1, 2}, b) == -0.5)
		assert(weave.test.echo(a)[2] == 12.5)
		buffer.writef64(a, 0, 0/0)
		assert(not pcall(weave.test.echo, a))
		assert(not pcall(weave.test.echo, buffer.create(7)))
		assert(not pcall(weave.test.echo, buffer.create(65537 * 8)))
		assert(weave.call("test.echo", "x\0y") == "x\0y")
		assert(not pcall(function() weave.test.echo({0/0}) end))
		assert(not pcall(function() weave.test.echo({true}) end))
		weave.provide("demo.status", "number,string->numbers", function(n, s) return {n, #s} end)
		weave.on("frame", function(ok, pos)
			assert(not pcall(function() weave.on("again", function() end) end))
			return ok and pos[1] == 30 and pos[2] == 42
		end)
	)"), "auto binding");
	const double aPos[] = {30, 42};
	const TwValue aFrame[] = {TwBool(1), TwNumbers(aPos, 2)};
	const TwValue Ack = Host.m_Event.Fire(aFrame, 2);
	Check(Ack.type == TW_BOOL && Ack.number == 1, "event parameters");
	const TwValue aStatus[] = {TwNumber(3), TwText("a\0b", 3)};
	const TwValue Result = Host.m_Service.Fire(aStatus, 2);
	Check(Result.type == TW_NUMBERS && Result.size == 2 && static_cast<const double *>(Result.data)[1] == 3, "array service return");
}

void NamedPlayers()
{
	SHost Host;
	Host.m_Api.call = [](void *, const char *pName, const TwValue *pArgs, size_t Count) {
		static const double s_aClock[]{100, 50};
		static const double s_aActors[]{2, 10, 11, 3, 4, 0, 1, 2, 30, 0, 1, 12, 14, 3, 4, 140, 4, 95,
			5, 20, 21, 0, 0, 0, 1, 3, 7, 0, 0, 12, 14, -1, 2, 90, 0, 80};
		const std::string_view Name(pName);
		if(Name == "game.local_id") return TwNumber(2);
		if(Name == "world.clock") return TwNumbers(s_aClock, 2);
		if(Name == "world.actor" && Count == 1 && pArgs[0].number == 2) return TwNumbers(s_aActors, 18);
		if(Name == "world.actors") return TwNumbers(s_aActors, 36);
		return TwNumbers(nullptr, 0);
	};
	Check(Host.Load(R"(
		local a = weave.localPlayer()
		assert(a.id == 2 and a.position.x == 10 and a.velocity.y == 4 and a.team == 4)
		assert(a.hookEnd.y == 14 and a.solo and a.frozen and not a.deepFrozen)
		assert(weave.player(2).weapon == 2 and weave.player(4) == nil)
		local both = weave.players()
		assert(#both == 2 and both[2].id == 5 and not both[2].frozen)
	)"), "named player access");
	Check(TwLuauHeap(Host.m_pScript, Host.m_Destroy) > 0, "live Luau heap");
}

void NestedCall()
{
	SHost Host;
	Check(Host.Load(R"(
		weave.event("demo.changed", "string")
		local saved = ""
		weave.on("demo.changed", function(value) saved = value end)
		weave.provide("demo.get", "->string", function()
			weave.emit("demo.changed", "ok")
			return saved
		end)
	)"), "nested registration");
	const TwValue Value = Host.m_Service.Fire();
	Check(Value.type == TW_STRING && std::string_view(static_cast<const char *>(Value.data), Value.size) == "ok", "synchronous event");
}

void Registration()
{
	SHost Host;
	Check(Host.Load(R"(
		weave.event("demo.ready", "")
		local fired = false
		weave.on("demo.ready", function()
			fired = true
			assert(not pcall(weave.on, "demo.ready", function() end))
			assert(not pcall(weave.event, "demo.other", ""))
			assert(not pcall(weave.provide, "demo.value", "->nil", function() end))
		end)
		weave.emit("demo.ready")
		assert(fired)
		weave.on("frame", function() return true end)
		for i = 4, 256 do weave.event("demo.e" .. i, "") end
		assert(not pcall(weave.event, "demo.overflow", ""))
		assert(not pcall(weave.on, "tick", function() end))
	)"), "registration during dispatch and script quota");
	Check(Host.m_Event.Fire().type == TW_BOOL, "registration resumes after dispatch");
}

void OpaqueObjects()
{
	SHost Host;
	Check(Host.Load(R"(
		weave.provide("demo.identity", "test.object->test.object", function(value)
			assert(type(value) == "userdata" and getmetatable(value) == nil)
			assert(not pcall(function() value.token = 3 end))
			assert(not pcall(function() setmetatable(value, {}) end))
			local packed = weave.test.echo(buffer.create(32))
			assert(type(packed) == "table" and #packed == 4 and packed[4] == 0)
			return weave.test.echo(value)
		end)
	)"), "opaque registration");
	int Token;
	const TwValue Object{TW_OBJECT, 0., &Token, 0};
	const TwValue Result = Host.m_Service.Fire(&Object, 1);
	Check(Result.type == TW_OBJECT && Result.data == &Token, "opaque round trip");
}

void InvalidSource()
{
	SHost Broken;
	Check(!Broken.Load("local broken = ") && !Broken.m_vLog.empty() && Broken.m_vLog.back().find("demo.luau") != std::string::npos, "syntax diagnostic");
	SHost Binary;
	Check(!Binary.Load(std::string_view("\1\0\0", 3)), "reject binary input");
	SHost Diagnostics;
	Check(!Diagnostics.Load(R"(error("first\r\nsecond"))") && !Diagnostics.m_vLog.empty() &&
			Diagnostics.m_vLog.back().find_first_of("\r\n") == std::string::npos,
		"single-line diagnostics");
}

void Budget()
{
	SHost Oversized;
	Check(!Oversized.Load("local t = table.create(3000000, 1)"), "Luau allocation limit");
	SHost Loop;
	Check(!Loop.Load("while true do pcall(function() while true do end end) end"), "startup deadline");
	SHost EventLoop;
	Check(EventLoop.Load("weave.on('tick', function() while true do end end)"), "register callback");
	Check(EventLoop.m_Event.Fire().type == TW_ERROR && EventLoop.m_Event.Fire().type == TW_ERROR, "timeout disables callbacks");
	SHost Healthy;
	Check(Healthy.Load("weave.on('tick', function() return 73 end)") && Healthy.m_Event.Fire().number == 73, "fault isolation");
}
}

int main(int argc, char **argv)
{
	try
	{
		if(argc == 3 && std::string_view(argv[1]) == "--bench")
		{
			// 使用固定时间步独立测脚本与数组转换。合成输入不包含图形和真实碰撞成本。
			SExample Comet(argv[2], "example.comet");
			std::vector<double> vTimes;
			for(int Batch = 0; Batch < 25; ++Batch)
			{
				const auto Begin = std::chrono::steady_clock::now();
				for(int i = 0; i < 500; ++i)
				{
					Comet.Send("frame", {TwNumber(0.001)});
					Comet.Send("world.before_players");
				}
				const auto Elapsed = std::chrono::steady_clock::now() - Begin;
				vTimes.push_back(std::chrono::duration<double, std::micro>(Elapsed).count() / 500);
			}
			Check(Comet.m_SpriteCount == 500 && Comet.m_ProbeCount > 0, "missing particle batch");
			std::sort(vTimes.begin(), vTimes.end());
			std::printf("500 particles, 1000 simulated FPS, median %.2f us per frame\n", vTimes[vTimes.size() / 2]);
			return 0;
		}
		Sandbox();
		Registry();
		NamedPlayers();
		NestedCall();
		Registration();
		OpaqueObjects();
		InvalidSource();
		Budget();
		if(argc == 2)
			TestExamples(argv[1]);
		std::puts("Luau runtime tests passed");
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::fprintf(stderr, "Luau runtime test failed: %s\n", Error.what());
		return 1;
	}
}
