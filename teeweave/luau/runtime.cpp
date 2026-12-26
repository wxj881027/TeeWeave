#include "runtime.h"

#include "values.h"

#include <luacode.h>

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <memory>

namespace
{
using namespace tw::luau;
using TClock = std::chrono::steady_clock;
constexpr size_t MAX_SOURCE = 1024 * 1024;
constexpr size_t MAX_HEAP = 16 * 1024 * 1024;
constexpr size_t MAX_TOTAL_HEAP = 256 * 1024 * 1024;
// 一个客户端的 VM 仅在客户端主线程上创建、执行与销毁。
thread_local size_t s_TotalHeap = 0;
constexpr size_t MAX_REGISTRATIONS = 256;
constexpr size_t MAX_DEPTH = 8;
constexpr size_t REQUIRED_API = offsetof(TwApi, runtime) + sizeof(TwApi::runtime);
constexpr auto START_LIMIT = std::chrono::milliseconds(100);
constexpr auto CALLBACK_LIMIT = std::chrono::milliseconds(20);

class CScript
{
	struct SBinding
	{
		CScript *m_pOwner;
		int m_Ref;
	};

	struct SInvocation
	{
		const SBinding *m_pBinding;
		const TwCall *m_pCall;
		TwValue m_Result = TwNil();
	};

	const TwApi &m_Api;
	lua_State *m_pLua = nullptr;
	lua_State *m_pExecuting = nullptr;
	size_t m_Used = 0;
	TClock::time_point m_Deadline;
	unsigned m_Interrupts = 0;
	bool m_Expired = false;
	bool m_Failed = false;
	bool m_Registering = true;
	size_t m_Events = 0;
	size_t m_Depth = 0;
	// 每层调用独占参数缓冲区。跨脚本回调可以同步嵌套，不能覆盖仍被原生扩展借用的数据。
	std::array<SArguments, MAX_DEPTH + 1> m_aArguments;
	SResult m_Result;
	std::deque<SBinding> m_Bindings;
	int m_InvokeRef = LUA_NOREF;
	const char *m_pBytecode = nullptr;
	size_t m_BytecodeSize = 0;
	TClock::time_point m_LogWindow{};
	int m_LogCount = 0;
	std::string m_Error;

	static CScript &Self(lua_State *pLua)
	{
		return *static_cast<CScript *>(lua_callbacks(pLua)->userdata);
	}

	static void *Allocate(void *pUser, void *pBlock, size_t Old, size_t Size)
	{
		auto &Used = static_cast<CScript *>(pUser)->m_Used;
		if(!Size)
		{
			Used -= Old;
			s_TotalHeap -= Old;
			std::free(pBlock);
			return nullptr;
		}
		if(Size > MAX_HEAP - (Used - Old) || Size > MAX_TOTAL_HEAP - (s_TotalHeap - Old))
			return nullptr;
		void *pNew = std::realloc(pBlock, Size);
		if(pNew)
		{
			Used = Used - Old + Size;
			s_TotalHeap = s_TotalHeap - Old + Size;
		}
		return pNew;
	}

	static void Interrupt(lua_State *pLua, int Gc)
	{
		if(Gc >= 0)
			return;
		auto &Script = Self(pLua);
		// 一旦超时，每次安全点都中断，避免脚本用 pcall 吞掉超时后继续循环。
		if(Script.m_Expired || ((++Script.m_Interrupts & 127u) == 0 && TClock::now() >= Script.m_Deadline))
		{
			Script.m_Expired = true;
			luaL_error(pLua, "Luau execution budget exceeded");
		}
	}

	static const char *Text(lua_State *pLua, int Index, size_t Max = 128)
	{
		luaL_checktype(pLua, Index, LUA_TSTRING);
		size_t Length;
		const char *pText = lua_tolstring(pLua, Index, &Length);
		if(Length > Max || std::memchr(pText, 0, Length))
			luaL_error(pLua, "invalid text at argument %d", Index);
		return pText;
	}

	void WriteLog(std::string &Message) const
	{
		for(char &Ch : Message)
			if(static_cast<unsigned char>(Ch) < 32 || Ch == 127)
				Ch = ' ';
		m_Api.log(m_Api.ctx, Message.c_str());
	}

	static int Log(lua_State *pLua)
	{
		auto &Script = Self(pLua);
		auto Now = TClock::now();
		if(Now - Script.m_LogWindow >= std::chrono::seconds(1))
		{
			Script.m_LogWindow = Now;
			Script.m_LogCount = 0;
		}
		if(Script.m_LogCount >= 20)
			return 0;
		++Script.m_LogCount;
		std::string Message;
		const int Count = lua_gettop(pLua);
		for(int i = 1; i <= Count && Message.size() < 1024; ++i)
		{
			if(i > 1)
				Message += ' ';
			size_t Length = 0;
			const char *pText = luaL_tolstring(pLua, i, &Length);
			Message.append(pText, Length > 1024 - Message.size() ? 1024 - Message.size() : Length);
			lua_pop(pLua, 1);
		}
		Script.WriteLog(Message);
		return 0;
	}

	// 按需构造具名快照。原始数据仍走公开注册表；批量热路径继续提供 world.actors。
	static void ActorTable(lua_State *pLua, const double *p, double Tick)
	{
		lua_createtable(pLua, 0, 20);
		const auto Number = [&](const char *pKey, double Value) {
			lua_pushnumber(pLua, Value);
			lua_setfield(pLua, -2, pKey);
		};
		const auto Flag = [&](const char *pKey, bool Value) {
			lua_pushboolean(pLua, Value);
			lua_setfield(pLua, -2, pKey);
		};
		const auto Point = [&](const char *pKey, size_t Offset) {
			lua_createtable(pLua, 0, 2);
			Number("x", p[Offset]);
			Number("y", p[Offset + 1]);
			lua_setfield(pLua, -2, pKey);
		};
		Number("id", p[0]);
		Point("position", 1);
		Point("velocity", 3);
		Number("angle", p[5]);
		Number("direction", p[6]);
		Number("weapon", p[7]);
		Number("attackTick", p[8]);
		Number("jumped", p[9]);
		Number("hookState", p[10]);
		Point("hookEnd", 11);
		Number("hookedId", p[13]);
		Number("team", p[14]);
		Number("freezeEnd", p[15]);
		Number("flags", p[16]);
		Number("freezeStart", p[17]);
		const auto Flags = p[16] >= 0 && p[16] < 256 ? int(p[16]) : 0;
		Flag("frozen", (Flags & 3) || p[15] == -1 || (p[15] > 0 && p[15] > Tick));
		Flag("deepFrozen", Flags & 1);
		Flag("liveFrozen", Flags & 2);
		Flag("solo", Flags & 4);
	}

	template<bool All, bool Local>
	static int Players(lua_State *pLua)
	{
		const auto &Api = Self(pLua).m_Api;
		const auto Clock = Api.call(Api.ctx, "world.clock", nullptr, 0);
		const auto Tick = Clock.type == TW_NUMBERS && Clock.data && Clock.size ? *static_cast<const double *>(Clock.data) : 0.;
		TwValue Id = TwNil();
		if constexpr(Local)
			Id = Api.call(Api.ctx, "game.local_id", nullptr, 0);
		else if constexpr(!All)
			Id = TwNumber(luaL_checknumber(pLua, 1));
		const auto Rows = All ? Api.call(Api.ctx, "world.actors", nullptr, 0) :
			(Id.type == TW_NUMBER && Id.number >= 0 ? Api.call(Api.ctx, "world.actor", &Id, 1) : TwNil());
		constexpr size_t Fields = 18;
		const auto Count = Rows.type == TW_NUMBERS && Rows.data && !(Rows.size % Fields) && Rows.size <= Fields * 128 ? Rows.size / Fields : 0;
		const auto *p = static_cast<const double *>(Rows.data);
		if constexpr(All)
		{
			lua_createtable(pLua, int(Count), 0);
			for(size_t i = 0; i < Count; ++i)
			{
				ActorTable(pLua, p + Fields * i, Tick);
				lua_rawseti(pLua, -2, int(i + 1));
			}
		}
		else if(Count == 1)
			ActorTable(pLua, p, Tick);
		else
			lua_pushnil(pLua);
		return 1;
	}

	static int Allowed(lua_State *pLua)
	{
		const auto &Api = Self(pLua).m_Api;
		lua_pushboolean(pLua, Api.allowed(Api.ctx, Text(pLua, 1)) == 1);
		return 1;
	}

	template<bool Emit, bool Alias = false>
	static int Call(lua_State *pLua)
	{
		auto &Script = Self(pLua);
		const auto &Api = Script.m_Api;
		const char *pName = Alias ? lua_tostring(pLua, lua_upvalueindex(1)) : Text(pLua, 1);
		auto &Args = Script.m_aArguments[Script.m_Depth];
		const size_t Count = Args.Read(pLua, Alias ? 1 : 2);

		// 若脚本在协程里调用宿主，同步事件也需在这个协程的受保护调用中分派。
		lua_State *pPrevious = Script.m_pExecuting;
		Script.m_pExecuting = pLua;
		TwValue Result;
		try
		{
			if constexpr(Emit)
				Result = Api.emit(Api.ctx, pName, Args.m_aValues.data(), Count) == 0 ? TwNil() : TwError("event rejected");
			else
				Result = Api.call(Api.ctx, pName, Args.m_aValues.data(), Count);
		}
		catch(...)
		{
			Script.m_pExecuting = pPrevious;
			luaL_error(pLua, "%s: host call failed", pName);
		}
		Script.m_pExecuting = pPrevious;
		if(Result.type == TW_ERROR)
		{
			const std::string Reason = Result.data && Result.size && Result.size <= MAX_STRING ?
				std::string(static_cast<const char *>(Result.data), Result.size) : "call failed";
			luaL_error(pLua, "%s: %s", pName, Reason.c_str());
		}
		if constexpr(Emit)
			return 0;
		PushValue(pLua, Result);
		return 1;
	}

	static int Invoke(lua_State *pLua)
	{
		auto &Invocation = *static_cast<SInvocation *>(lua_tolightuserdata(pLua, 1));
		const TwCall &CallInfo = *Invocation.m_pCall;
		luaL_checkstack(pLua, static_cast<int>(CallInfo.count + 4), "too many event arguments");
		lua_getref(pLua, Invocation.m_pBinding->m_Ref);
		for(size_t i = 0; i < CallInfo.count; ++i)
			PushValue(pLua, CallInfo.args[i]);
		lua_call(pLua, static_cast<int>(CallInfo.count), 1);
		Invocation.m_Result = Self(pLua).m_Result.Read(pLua);
		return 0;
	}

	bool Check(lua_State *pLua, int Status)
	{
		if(Status == LUA_OK && !m_Expired && !m_Failed)
			return true;
		if(!m_Failed)
		{
			m_Failed = true;
			const char *pError = "Luau callback failed";
			if(m_Expired)
				pError = "Luau execution budget exceeded";
			else if(Status == LUA_ERRMEM)
				pError = "Luau memory budget exceeded";
			else if(lua_type(pLua, -1) == LUA_TSTRING)
				pError = lua_tostring(pLua, -1);
			const size_t Length = std::strlen(pError);
			m_Error.assign(pError, std::min<size_t>(Length, 2048));
			WriteLog(m_Error);
		}
		return false;
	}

	static TwValue Dispatch(void *pUser, const TwCall *pCall) noexcept
	{
		const auto &Binding = *static_cast<SBinding *>(pUser);
		auto &Script = *Binding.m_pOwner;
		if(Script.m_Failed || !pCall || pCall->count > MAX_ARGS || (pCall->count && !pCall->args))
			return TwError("invalid Luau invocation");
		if(Script.m_Depth >= MAX_DEPTH)
			return TwError("Luau re-entry limit exceeded");
		try
		{
			if(!Script.m_Depth && !Script.m_Registering)
				Script.m_Deadline = TClock::now() + CALLBACK_LIMIT;
			auto *pLua = Script.m_pExecuting;
			const int Top = lua_gettop(pLua);
			if(!lua_checkstack(pLua, 2))
				return TwError("Luau stack limit exceeded");
			++Script.m_Depth;
			SInvocation Invocation{&Binding, pCall};
			lua_getref(pLua, Script.m_InvokeRef);
			lua_pushlightuserdata(pLua, &Invocation);
			const int Status = lua_pcall(pLua, 1, 0, 0);
			--Script.m_Depth;
			const bool Success = Script.Check(pLua, Status);
			lua_settop(pLua, Top);
			return Success ? Invocation.m_Result : TwError(Script.m_Error.empty() ? "Luau callback failed" : Script.m_Error.c_str());
		}
		catch(...)
		{
			Script.m_Failed = true;
			return TwError("Luau dispatch failed");
		}
	}

	bool CanRegister() const
	{
		// 加载脚本可同步发出事件。回调内不能再修改宿主正在遍历的订阅列表。
		return m_Registering && !m_Depth && m_Bindings.size() + m_Events < MAX_REGISTRATIONS;
	}

	template<bool Provide>
	static int Bind(lua_State *pLua)
	{
		auto &Script = Self(pLua);
		const auto &Api = Script.m_Api;
		if(!Script.CanRegister())
			luaL_error(pLua, "callback registration unavailable");
		const char *pName = Text(pLua, 1);
		constexpr int Fn = Provide ? 3 : 2;
		luaL_checktype(pLua, Fn, LUA_TFUNCTION);
		const char *pSignature = Provide ? Text(pLua, 2, 512) : "";
		const char *pDoc = Provide && !lua_isnoneornil(pLua, 4) ? Text(pLua, 4, 2048) : "";
		const char *pPermission = Provide && !lua_isnoneornil(pLua, 5) ? Text(pLua, 5) : "";
		auto &Binding = Script.m_Bindings.emplace_back(SBinding{&Script, lua_ref(pLua, Fn)});
		const int Status = Provide ?
			Api.provide(Api.ctx, pName, pSignature, pPermission, pDoc, Dispatch, &Binding) :
			Api.on(Api.ctx, pName, Dispatch, &Binding);
		if(Status != 0)
		{
			lua_unref(pLua, Binding.m_Ref);
			Script.m_Bindings.pop_back();
			if constexpr(!Provide)
			{
				for(size_t i = 0; const TwDescriptor *pDesc = Api.describe(Api.ctx, i); ++i)
					if(pDesc->event == 1 && !std::strcmp(pDesc->name, pName) && pDesc->permission && *pDesc->permission &&
						!Api.allowed(Api.ctx, pDesc->permission))
						luaL_error(pLua, "event '%s' needs permission '%s'", pName, pDesc->permission);
				luaL_error(pLua, "cannot subscribe to '%s', check the event name and -- requires", pName);
			}
			else
				luaL_error(pLua, "cannot provide '%s', check the namespace and signature", pName);
		}
		return 0;
	}

	static int Event(lua_State *pLua)
	{
		auto &Script = Self(pLua);
		const auto &Api = Script.m_Api;
		const char *pName = Text(pLua, 1);
		const char *pDoc = lua_isnoneornil(pLua, 3) ? "" : Text(pLua, 3, 2048);
		const char *pPermission = lua_isnoneornil(pLua, 4) ? "" : Text(pLua, 4);
		if(!Script.CanRegister() || Api.event(Api.ctx, pName, Text(pLua, 2, 512), pPermission, pDoc) != 0)
			luaL_error(pLua, "cannot register event '%s'", pName);
		++Script.m_Events;
		return 0;
	}

	// 通用入口始终可用，别名只从宿主注册的名称生成，不执行描述中的代码。
	static void AddAlias(lua_State *pLua, const char *pName)
	{
		const int Top = lua_gettop(pLua);
		const char *pPart = pName;
		luaL_checkstack(pLua, 68, "too many namespaces");
		for(int Depth = 0; Depth < 64; ++Depth)
		{
			const char *pPeriod = std::strchr(pPart, '.');
			std::string Part(pPart, pPeriod ? pPeriod - pPart : std::strlen(pPart));
			if(Part.empty())
				break;
			lua_rawgetfield(pLua, -1, Part.c_str());
			if(lua_isnil(pLua, -1))
			{
				lua_pop(pLua, 1);
				if(!pPeriod)
				{
					lua_pushstring(pLua, pName);
					lua_pushcclosure(pLua, (Call<false, true>), "weave.call", 1);
					lua_setfield(pLua, -2, Part.c_str());
					break;
				}
				lua_newtable(pLua);
				lua_pushvalue(pLua, -1);
				lua_setfield(pLua, -3, Part.c_str());
			}
			if(!pPeriod || !lua_istable(pLua, -1))
				break;
			pPart = pPeriod + 1;
		}
		lua_settop(pLua, Top);
	}

	static void Freeze(lua_State *pLua)
	{
		luaL_checkstack(pLua, 3, "too many namespaces");
		lua_pushnil(pLua);
		while(lua_next(pLua, -2))
		{
			if(lua_istable(pLua, -1))
				Freeze(pLua);
			lua_pop(pLua, 1);
		}
		lua_setreadonly(pLua, -1, true);
	}

	static int Start(lua_State *pLua)
	{
		auto &Script = Self(pLua);
		const auto &Api = Script.m_Api;
		luaL_openlibs(pLua);
		for(const char *pName : {"os", "debug", "getfenv", "setfenv", "newproxy", "loadstring", "require"})
		{
			lua_pushnil(pLua);
			lua_setglobal(pLua, pName);
		}
		lua_pushcfunction(pLua, Log, "print");
		lua_setglobal(pLua, "print");
		lua_pushcfunction(pLua, Invoke, "weave.dispatch");
		Script.m_InvokeRef = lua_ref(pLua, -1);
		lua_pop(pLua, 1);

		lua_newtable(pLua);
		const luaL_Reg aFunctions[] = {
			{"on", Bind<false>}, {"provide", Bind<true>}, {"call", Call<false>}, {"log", Log},
			{"player", Players<false, false>}, {"players", Players<true, false>}, {"localPlayer", Players<false, true>},
			{"allowed", Allowed}, {"event", Event}, {"emit", Call<true>}, {nullptr, nullptr}};
		luaL_register(pLua, nullptr, aFunctions);
		lua_pushstring(pLua, Api.id);
		lua_setfield(pLua, -2, "id");
		for(size_t i = 0; const TwDescriptor *pDescriptor = Api.describe(Api.ctx, i); ++i)
		{
			if(!pDescriptor->event)
				AddAlias(pLua, pDescriptor->name);
		}
		Freeze(pLua);
		lua_setglobal(pLua, "weave");
		luaL_sandbox(pLua);
		luaL_sandboxthread(pLua);
		const std::string Chunk = std::string("@") + Api.id + ".luau";
		if(luau_load(pLua, Chunk.c_str(), Script.m_pBytecode, Script.m_BytecodeSize, 0) != 0)
			lua_error(pLua);
		lua_call(pLua, 0, 0);
		return 0;
	}

	bool Load(const char *pSource, size_t Size)
	{
		if(Size > MAX_SOURCE || std::memchr(pSource, 0, Size))
		{
			m_Api.log(m_Api.ctx, "Luau source must be text up to 1 MiB");
			return false;
		}
		if(Size >= 3 && std::memcmp(pSource, "\xef\xbb\xbf", 3) == 0)
		{
			pSource += 3;
			Size -= 3;
		}
		// 只把本地编译器的输出送入 VM，绝不把外部字节码交给加载器。
		std::unique_ptr<char, decltype(&std::free)> Bytecode(luau_compile(pSource, Size, nullptr, &m_BytecodeSize), std::free);
		if(!Bytecode || !(m_pLua = lua_newstate(Allocate, this)))
		{
			m_Api.log(m_Api.ctx, "cannot allocate Luau VM");
			return false;
		}
		m_pExecuting = m_pLua;
		lua_callbacks(m_pLua)->userdata = this;
		lua_callbacks(m_pLua)->interrupt = Interrupt;
		m_pBytecode = Bytecode.get();
		m_Deadline = TClock::now() + START_LIMIT;
		const int Status = lua_cpcall(m_pLua, Start, nullptr);
		m_pBytecode = nullptr;
		m_Registering = false;
		return Check(m_pLua, Status);
	}

public:
	size_t Heap() const { return m_Used; }
	explicit CScript(const TwApi &Api) : m_Api(Api) {}
	~CScript()
	{
		if(m_pLua)
			lua_close(m_pLua);
	}
	CScript(const CScript &) = delete;
	CScript &operator=(const CScript &) = delete;

	static int Create(const TwApi *pApi, const char *pSource, size_t Size, void **ppState) noexcept
	{
		if(!ppState)
			return 1;
		*ppState = nullptr;
		if(!pApi || pApi->size < REQUIRED_API || pApi->major != TW_ABI_MAJOR || !pApi->id || !pSource ||
			!pApi->log || !pApi->describe || !pApi->on || !pApi->provide || !pApi->call || !pApi->event || !pApi->emit || !pApi->allowed)
			return 1;
		try
		{
			auto pScript = std::make_unique<CScript>(*pApi);
			if(!pScript->Load(pSource, Size))
				return 1;
			*ppState = pScript.release();
			return 0;
		}
		catch(...)
		{
			pApi->log(pApi->ctx, "Luau initialization failed");
			return 1;
		}
	}

	static void Destroy(void *pState) { delete static_cast<CScript *>(pState); }
};
}

size_t TwLuauHeap(const void *pState, TwUnload Destroy)
{
	return pState && Destroy == CScript::Destroy ? static_cast<const CScript *>(pState)->Heap() : 0;
}

extern "C" int TwLuauLoad(const TwApi *pApi, void **ppState)
{
	if(!pApi || pApi->size < REQUIRED_API || pApi->major != TW_ABI_MAJOR || !pApi->runtime || !ppState)
		return 1;
	*ppState = nullptr;
	return pApi->runtime(pApi->ctx, "luau", CScript::Create, CScript::Destroy);
}
