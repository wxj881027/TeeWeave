#ifndef TEEWEAVE_LUAU_VALUES_H
#define TEEWEAVE_LUAU_VALUES_H

#include <lua.h>
#include <lualib.h>
#include <teeweave/sdk.h>

#include <array>
#include <cmath>
#include <cstring>
#include <string>
#include <vector>

namespace tw::luau
{
constexpr size_t MAX_ARGS = 32;
constexpr size_t MAX_NUMBERS = 65536;
constexpr size_t MAX_STRING = 256 * 1024;
// 仅供本运行时分配，Lua 不接收 lightuserdata、对象地址或释放函数。
constexpr int OBJECT_TAG = 1;

// 只转换 SDK 支持的值，绝不让用户元方法参与参数读取。
inline double ReadNumber(lua_State *pLua, int Index)
{
	if(lua_type(pLua, Index) != LUA_TNUMBER)
		luaL_error(pLua, "expected a number");
	const double Value = lua_tonumber(pLua, Index);
	if(!std::isfinite(Value))
		luaL_error(pLua, "expected a finite number");
	return Value;
}

inline TwValue ReadValue(lua_State *pLua, int Index, std::vector<double> &vNumbers)
{
	switch(lua_type(pLua, Index))
	{
	case LUA_TNIL: return TwNil();
	case LUA_TBOOLEAN: return TwBool(lua_toboolean(pLua, Index));
	case LUA_TNUMBER: return TwNumber(ReadNumber(pLua, Index));
	case LUA_TUSERDATA:
	{
		const auto *pToken = lua_touserdatatagged(pLua, Index, OBJECT_TAG);
		if(!pToken)
			luaL_error(pLua, "unexpected userdata");
		TwValue Object;
		std::memcpy(&Object, pToken, sizeof(Object));
		return Object;
	}
	case LUA_TSTRING:
	{
		size_t Length;
		const char *pText = lua_tolstring(pLua, Index, &Length);
		if(Length > MAX_STRING)
			luaL_error(pLua, "string argument too large");
		return TwText(pText, Length);
	}
	case LUA_TBUFFER:
	{
		// 数组也可使用小端 f64 缓冲区。复制到当前调用帧，避免重入修改同一个缓冲区。
		size_t Bytes;
		const void *pData = lua_tobuffer(pLua, Index, &Bytes);
		const size_t Count = Bytes / sizeof(double);
		const size_t Start = vNumbers.size();
		if(Bytes % sizeof(double) != 0 || Count > MAX_NUMBERS - Start)
			luaL_error(pLua, "expected a packed f64 array");
		if(!Count)
			return TwNumbers(nullptr, 0);
		vNumbers.resize(Start + Count);
		std::memcpy(vNumbers.data() + Start, pData, Bytes);
		for(size_t i = Start; i < vNumbers.size(); ++i)
			if(!std::isfinite(vNumbers[i]))
				luaL_error(pLua, "expected a finite number");
		return TwNumbers(vNumbers.data() + Start, Count);
	}
	case LUA_TTABLE:
	{
		const size_t Count = lua_objlen(pLua, Index);
		const size_t Start = vNumbers.size();
		if(Count > MAX_NUMBERS - Start)
			luaL_error(pLua, "number array too large");
		for(size_t i = 0; i < Count; ++i)
		{
			lua_rawgeti(pLua, Index, static_cast<int>(i + 1));
			vNumbers.push_back(ReadNumber(pLua, -1));
			lua_pop(pLua, 1);
		}
		return TwNumbers(Count ? vNumbers.data() + Start : nullptr, Count);
	}
	default: luaL_error(pLua, "unsupported TeeWeave value");
	}
}

inline void PushValue(lua_State *pLua, const TwValue &Value)
{
	if(Value.size && !Value.data)
		luaL_error(pLua, "missing service result");
	switch(Value.type)
	{
	case TW_NIL: lua_pushnil(pLua); break;
	case TW_BOOL: lua_pushboolean(pLua, Value.number != 0); break;
	case TW_NUMBER: lua_pushnumber(pLua, Value.number); break;
	case TW_OBJECT:
		if(!Value.data || Value.size)
			luaL_error(pLua, "invalid object token");
		std::memcpy(lua_newuserdatatagged(pLua, sizeof(Value), OBJECT_TAG), &Value, sizeof(Value));
		break;
	case TW_STRING:
		if(Value.size > MAX_STRING)
			luaL_error(pLua, "string result too large");
		lua_pushlstring(pLua, Value.size ? static_cast<const char *>(Value.data) : "", Value.size);
		break;
	case TW_NUMBERS:
		if(Value.size > MAX_NUMBERS)
			luaL_error(pLua, "number array result too large");
		lua_createtable(pLua, static_cast<int>(Value.size), 0);
		for(size_t i = 0; i < Value.size; ++i)
		{
			lua_pushnumber(pLua, static_cast<const double *>(Value.data)[i]);
			lua_rawseti(pLua, -2, static_cast<int>(i + 1));
		}
		break;
	case TW_ERROR:
		if(Value.size == 0 || Value.size > MAX_STRING)
			luaL_error(pLua, "service failed");
		lua_pushlstring(pLua, static_cast<const char *>(Value.data), Value.size);
		lua_error(pLua);
	default: luaL_error(pLua, "unknown TeeWeave value type");
	}
}

struct SArguments
{
	std::array<TwValue, MAX_ARGS> m_aValues;
	std::vector<double> m_vNumbers;

	size_t Read(lua_State *pLua, int First)
	{
		const int Count = lua_gettop(pLua) - First + 1;
		if(Count < 0 || static_cast<size_t>(Count) > MAX_ARGS)
			luaL_error(pLua, "too many arguments");

		// 一次预留所有数字数组的容量，避免后续数组扩容让已借出的地址失效。
		size_t Total = 0;
		for(int i = First; i < First + Count; ++i)
		{
			if(lua_istable(pLua, i))
				Total += lua_objlen(pLua, i);
			else if(lua_isbuffer(pLua, i))
			{
				size_t Bytes;
				lua_tobuffer(pLua, i, &Bytes);
				Total += Bytes / sizeof(double);
			}
			if(Total > MAX_NUMBERS)
				luaL_error(pLua, "number array arguments too large");
		}
		m_vNumbers.clear();
		m_vNumbers.reserve(Total);
		for(int i = 0; i < Count; ++i)
			m_aValues[i] = ReadValue(pLua, First + i, m_vNumbers);
		return Count;
	}
};

struct SResult
{
	std::string m_Text;
	std::vector<double> m_vNumbers;

	// 服务返回时 Lua 栈会被清理，C ABI 返回值必须另存至下一次调用。
	TwValue Read(lua_State *pLua)
	{
		m_vNumbers.clear();
		const TwValue Value = ReadValue(pLua, -1, m_vNumbers);
		if(Value.type != TW_STRING)
			return Value;
		m_Text.assign(static_cast<const char *>(Value.data), Value.size);
		return TwText(m_Text.data(), m_Text.size());
	}
};
}
#endif
