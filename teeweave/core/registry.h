#ifndef TEEWEAVE_CORE_REGISTRY_H
#define TEEWEAVE_CORE_REGISTRY_H
#include "metrics.h"
#include "options.h"
#include <mods/catalog.h>
#include <teeweave/sdk.h>

#include <array>
#include <chrono>
#include <functional>
#include <map>
#include <memory>
#include <span>
#include <thread>

namespace tw
{
class CRegistry;
struct SInstance
{
	CRegistry *m_pHost;
	// 实例保留自己的元数据，刷新目录不影响已交给 DLL 的 ID 和服务指针。
	SMod m_Record;
	const SMod *m_pMod = &m_Record;
	SModMetrics m_Metrics;
	bool m_Retained = false;
	size_t m_Order = 0;
	TwApi m_Api{};
	void *m_pState = nullptr;
	TwUnload m_pfnUnload = nullptr;
	void *m_pLibrary = nullptr;
	bool m_Active = true;
	bool m_Loading = true;
	std::string m_Storage;
	std::vector<SOption> m_vOptions;
	std::string m_SavedOptions;
	std::string m_LoadMessage;
	std::chrono::steady_clock::time_point m_WriteStart{};
	unsigned m_Writes = 0;
	bool AllowWrite(std::chrono::steady_clock::time_point Now);
	std::vector<const TwDescriptor *> m_vVisible;
	bool CanSee(const SInstance *pOther) const;
	bool Advanced() const { return m_pMod->m_Native && !m_pMod->m_Build.empty(); }
	const char *Id() const { return m_pMod->m_Id.c_str(); }
};

struct SListener
{
	SInstance *m_pOwner;
	TwFn m_pfn;
	void *m_pUser;
};

struct SBinding
{
	// 注册时解析签名，热路径只核对预编译的类型。
	std::string m_Name, m_Signature, m_Permission, m_Doc;
	TwDescriptor m_Descriptor{};
	std::vector<uint32_t> m_vArgs;
	uint32_t m_Return = TW_NIL;
	std::vector<std::string_view> m_vObjectArgs;
	std::string_view m_ObjectResult;
	SListener m_Source{};
	std::vector<SListener> m_vSubscribers;
	bool Check(std::span<const TwValue> Args) const;
	bool Parse(const CRegistry &Registry);
};

struct SRuntime
{
	SInstance *m_pOwner;
	TwCreateScript m_pfnCreate;
	TwUnload m_pfnDestroy;
};

class CRegistry
{
	struct SObject
	{
		SInstance *m_pOwner;
		std::string m_Type;
		void *m_pPayload;
		TwUnload m_pfnRelease;
		SInstance *m_pClient = nullptr;
	};
	// 只传递单调编号，释放旧对象后，新对象不会复用它的能力。
	std::map<std::string, SInstance *, std::less<>> m_Instances;
	SDrawBudget m_DrawBudget;
	bool m_Profile = false;
	SModMetrics m_Summary;
	uint64_t m_Frames = 0;
	uintptr_t m_NextId = 0;
	std::map<uintptr_t, SObject> m_Objects;
	SObject *Lookup(TwValue Value);
	bool CheckObjects(const SBinding &Binding, std::span<const TwValue> Args);
	int Drop(SInstance &Mod, TwValue Value);
	std::map<std::string, SBinding, std::less<>> m_Entries;
	std::map<std::string, SRuntime, std::less<>> m_Runtimes;
	std::array<SInstance *, 16> m_apChain{};
	size_t m_Depth = 0;
	const std::thread::id m_Thread = std::this_thread::get_id();
	TwValue Call(SInstance &From, const char *pName, std::span<const TwValue> Args);
	int Subscribe(SInstance &Mod, const char *pName, TwFn Fn, void *pUser);
	bool Allowed(const SInstance &Mod, const char *pPermission) const;
	TwValue Invoke(SListener Listener, const TwCall &Call);
	void RegisterOptions();
	void Fail(SInstance &Owner, const std::string &Reason);
public:
	using FLog = std::function<void(std::string_view, const char *)>;
	CCatalog &m_Catalog;
	FLog m_Log;
	std::function<void(SInstance &, const std::string &)> m_OnFailure;
	CRegistry(CCatalog &Catalog, FLog Log);
	void Profile(bool Enabled);
	void DrawBudget(unsigned Microseconds);
	void NextFrame();
	SModMetrics Metrics(std::string_view Id) const;
	void Prepare(SInstance &Mod);
	void Remove(SInstance &Mod);
	bool Add(const char *pName, const char *pSignature, const char *pPermission, const char *pDoc, SListener Listener, bool Type = false);
	const SRuntime *Runtime(std::string_view Name) const;
	bool Listening(const char *pName, std::string_view Only = {}) const;
	bool Dispatch(const char *pName, std::span<const TwValue> Args, void *pInternal, std::string_view Only, SInstance *pFrom = nullptr, bool FreshOnly = false);
	void SortListeners();
	bool Idle() const { return !m_Depth; }
	const auto &Entries() const { return m_Entries; }
};
}
#endif
