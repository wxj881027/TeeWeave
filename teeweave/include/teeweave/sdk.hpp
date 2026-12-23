#ifndef TEEWEAVE_SDK_HPP
#define TEEWEAVE_SDK_HPP
#include "sdk.h"

#include <initializer_list>
#include <new>
#include <string_view>

namespace teeweave
{
// 封装仅存在于作者的 DLL 内。函数、数据和清理仍然经过 C ABI。
class Host
{
	const TwApi *m_pApi;
public:
	explicit Host(const TwApi *pApi) : m_pApi(pApi) {}
	const TwApi *operator->() const { return m_pApi; }
	void *Context() const { return m_pApi->ctx; }
	void Log(const char *pText) const { m_pApi->log(Context(), pText); }
	bool Allowed(const char *pName) const { return m_pApi->allowed(Context(), pName) != 0; }
	TwValue Call(const char *pName, std::initializer_list<TwValue> Args = {}) const
	{
		return m_pApi->call(Context(), pName, Args.begin(), Args.size());
	}
	bool On(const char *pEvent, TwFn Fn, void *pUser) const
	{
		return !m_pApi->on(Context(), pEvent, Fn, pUser);
	}
	bool Event(const char *pName, const char *pSignature, const char *pDoc, const char *pPermission = "") const
	{
		return !m_pApi->event(Context(), pName, pSignature, pPermission, pDoc);
	}
	bool Emit(const char *pName, std::initializer_list<TwValue> Args = {}) const
	{
		return !m_pApi->emit(Context(), pName, Args.begin(), Args.size());
	}
	bool Provide(const char *pName, const char *pSignature, const char *pDoc, TwFn Fn, void *pUser, const char *pPermission = "") const
	{
		return !m_pApi->provide(Context(), pName, pSignature, pPermission, pDoc, Fn, pUser);
	}
	template<class T, class... Args>
	TwValue Make(const char *pType, Args &&...Arguments) const
	{
		auto *pPayload = new(std::nothrow) T{static_cast<Args &&>(Arguments)...};
		if(!pPayload)
			return TwError("allocation failed");
		const auto Value = m_pApi->object(Context(), pType, pPayload, [](void *p) { delete static_cast<T *>(p); });
		if(Value.type != TW_OBJECT)
			delete pPayload;
		return Value;
	}
};

template<class T>
const TwPlugin *Plugin(uint32_t Major, const char *pId)
{
	static const TwPlugin s_Plugin{sizeof(TwPlugin), TW_ABI_MAJOR, TW_ABI_MINOR, pId,
		[](const TwApi *pApi, void **ppState) noexcept {
			if(!ppState || !pApi || pApi->major != TW_ABI_MAJOR ||
				pApi->size < offsetof(TwApi, drop) + sizeof(pApi->drop))
				return 1;
			*ppState = nullptr;
			try
			{
				auto *pState = new T(Host(pApi));
				*ppState = pState;
				return pState->Load() ? 0 : 1;
			}
			catch(...) { return 1; }
		},
		[](void *p) { delete static_cast<T *>(p); }};
	return Major == TW_ABI_MAJOR ? &s_Plugin : nullptr;
}
}
#endif
