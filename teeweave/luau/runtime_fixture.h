#ifndef TEEWEAVE_LUAU_RUNTIME_FIXTURE_H
#define TEEWEAVE_LUAU_RUNTIME_FIXTURE_H

#include "runtime.h"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace
{
void Check(bool Success, const char *pMessage)
{
	if(!Success)
		throw std::runtime_error(pMessage);
}

struct SHandler
{
	TwFn m_Fn = nullptr;
	void *m_pUser = nullptr;

	TwValue Fire(const TwValue *pArgs = nullptr, size_t Count = 0) const
	{
		const TwCall Call{pArgs, Count, "test", nullptr};
		return m_Fn ? m_Fn(m_pUser, &Call) : TwError("unbound");
	}
};

// 只替换宿主边界。所有用例通过内置 Mod 的公开入口创建和销毁真实 Luau VM。
struct SHost
{
	TwCreateScript m_Create = nullptr;
	TwUnload m_Destroy = nullptr;
	SHandler m_Event, m_Service;
	void *m_pScript = nullptr;
	std::vector<std::string> m_vLog;
	std::string m_EventName;
	std::map<std::string, SHandler> m_Events;
	TwApi m_Api{};

	SHost()
	{
		m_Api = {sizeof(TwApi), TW_ABI_MAJOR, TW_ABI_MINOR, this, "demo", "test",
			[](void *pCtx, const char *pText) { static_cast<SHost *>(pCtx)->m_vLog.emplace_back(pText); },
			[](void *pCtx, const char *pName, TwFn Fn, void *pUser) {
				auto &Host = *static_cast<SHost *>(pCtx);
				Host.m_EventName = pName;
				Host.m_Event = {Fn, pUser};
				Host.m_Events.emplace(pName, Host.m_Event);
				return 0;
			},
			[](void *, const char *pName, const TwValue *pArgs, size_t Count) {
				if(std::string_view(pName) == "test.arrays.sum" && Count == 2 &&
					pArgs[0].type == TW_NUMBERS && pArgs[0].size == 2 &&
					pArgs[1].type == TW_NUMBERS && pArgs[1].size == 50)
					return TwNumber(static_cast<const double *>(pArgs[0].data)[1] + static_cast<const double *>(pArgs[1].data)[49]);
				if(std::string_view(pName) == "test.echo" && Count == 1)
					return pArgs[0];
				return TwError("permission denied");
			},
			[](void *pCtx, const char *, const char *, const char *, const char *, TwFn Fn, void *pUser) {
				static_cast<SHost *>(pCtx)->m_Service = {Fn, pUser};
				return 0;
			},
			[](void *, const char *, const char *, const char *, const char *) { return 0; },
			[](void *pCtx, const char *pName, const TwValue *pArgs, size_t Count) {
				auto &Host = *static_cast<SHost *>(pCtx);
				return Host.m_EventName == pName && Host.m_Event.Fire(pArgs, Count).type != TW_ERROR ? 0 : 1;
			},
			[](void *, size_t Index) -> const TwDescriptor * {
				static constexpr TwDescriptor s_aEntries[] = {
					{sizeof(TwDescriptor), "test.arrays.sum", "numbers,numbers->number", "", "", 0},
					{sizeof(TwDescriptor), "test.echo", "string->string", "", "", 0},
					{sizeof(TwDescriptor), "test.hidden", "", "", "", 1}};
				return Index < 3 ? &s_aEntries[Index] : nullptr;
			},
			[](void *, const char *pName) { return std::string_view(pName) == "draw" ? 1 : 0; },
			[](void *pCtx, const char *pName, TwCreateScript Create, TwUnload Destroy) {
				auto &Host = *static_cast<SHost *>(pCtx);
				Host.m_Create = Create;
				Host.m_Destroy = Destroy;
				return std::string_view(pName) == "luau" ? 0 : 1;
			}};
		void *pState = nullptr;
		Check(TwLuauLoad(&m_Api, &pState) == 0 && !pState && m_Create && m_Destroy, "runtime registration");
	}

	~SHost() { m_Destroy(m_pScript); }

	bool Load(std::string_view Source)
	{
		const bool Ok = m_Create(&m_Api, Source.data(), Source.size(), &m_pScript) == 0;
		Check(Ok == (m_pScript != nullptr), "script lifetime");
		if(!Ok && !m_vLog.empty())
			std::fprintf(stderr, "%s\n", m_vLog.back().c_str());
		return Ok;
	}
};
}
#endif
