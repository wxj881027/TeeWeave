#include "registry.h"
#include <luau/runtime.h>
#include <teeweave/build.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace tw
{
namespace
{
constexpr uint32_t INVALID_TYPE = 255;

uint32_t Kind(std::string_view Type)
{
	if(Type == "nil" || Type == "void") return TW_NIL;
	if(Type == "bool") return TW_BOOL;
	if(Type == "number") return TW_NUMBER;
	if(Type == "string") return TW_STRING;
	if(Type == "numbers") return TW_NUMBERS;
	return INVALID_TYPE;
}

bool Valid(std::string_view Name)
{
	return !Name.empty() && Name.size() <= 128 && Name.front() != '.' && Name.back() != '.' &&
		Name.find("..") == Name.npos && Name.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-") == Name.npos;
}

bool ValidValue(const TwValue &Value)
{
	if(Value.type == TW_NUMBER)
		return std::isfinite(Value.number);
	if(Value.type == TW_NUMBERS)
		return Value.size <= 65536 && (!Value.size || Value.data);
	if(Value.type == TW_STRING || Value.type == TW_ERROR)
		return Value.size <= 262144 && (!Value.size || Value.data);
	return Value.type == TW_NIL || Value.type == TW_BOOL || (Value.type == TW_OBJECT && Value.data && !Value.size);
}
SInstance &Self(void *pCtx) { return *static_cast<SInstance *>(pCtx); }
}

bool SBinding::Parse(const CRegistry &Registry)
{
	if(m_Descriptor.event == 2)
		return true;
	auto Resolve = [&](std::string_view Name, std::string_view &ObjectName) -> uint32_t {
		const auto Primitive = Kind(Name);
		if(Primitive != INVALID_TYPE)
			return Primitive;
		const auto It = Registry.Entries().find(Name);
		if(It == Registry.Entries().end() || It->second.m_Descriptor.event != 2 ||
			!m_Source.m_pOwner || !m_Source.m_pOwner->CanSee(It->second.m_Source.m_pOwner))
			return INVALID_TYPE;
		ObjectName = Name;
		return TW_OBJECT;
	};
	std::string_view Args = m_Signature;
	if(!m_Descriptor.event)
	{
		const auto Arrow = Args.find("->");
		if(Arrow == Args.npos || (m_Return = Resolve(Args.substr(Arrow + 2), m_ObjectResult)) == INVALID_TYPE)
			return false;
		Args = Args.substr(0, Arrow);
	}
	if(Args.ends_with(','))
		return false;
	while(!Args.empty())
	{
		const auto Comma = Args.find(',');
		const uint32_t Type = Resolve(Args.substr(0, Comma), m_vObjectArgs.emplace_back());
		if(Type == INVALID_TYPE || m_vArgs.size() >= 32)
			return false;
		m_vArgs.push_back(Type);
		if(Comma == Args.npos)
			break;
		Args.remove_prefix(Comma + 1);
	}
	return true;
}

bool SBinding::Check(std::span<const TwValue> Args) const
{
	if(Args.size() != m_vArgs.size())
		return false;
	for(size_t i = 0; i < Args.size(); ++i)
		if(m_vArgs[i] != Args[i].type || !ValidValue(Args[i]))
			return false;
	return true;
}

bool SInstance::AllowWrite(std::chrono::steady_clock::time_point Now)
{
	// 阻止逐帧写盘。窗口独立计数，某个 Mod 用完配额不会阻止其他 Mod 保存设置。
	if(!m_Writes || Now - m_WriteStart >= std::chrono::seconds(1))
	{
		m_WriteStart = Now;
		m_Writes = 0;
	}
	if(m_Writes >= 32)
		return false;
	++m_Writes;
	return true;
}

bool SInstance::CanSee(const SInstance *pOther) const
{
	if(!pOther || pOther == this)
		return true;
	const auto &vDeps = m_pMod->m_vRequires;
	return pOther->m_Active && std::find(vDeps.begin(), vDeps.end(), pOther->Id()) != vDeps.end();
}

CRegistry::CRegistry(CCatalog &Catalog, FLog Log) :
	m_Catalog(Catalog), m_Log(std::move(Log))
{
	RegisterOptions();
	Add("storage.read", "string->string", "", "Read a private key. Missing keys return nil.", {nullptr,
		[](void *pUser, const TwCall *pCall) {
			auto &Host = *static_cast<CRegistry *>(pUser);
			auto &Owner = *Host.m_apChain[Host.m_Depth - 1];
			const auto &Key = pCall->args[0];
			const auto Name = std::string_view(static_cast<const char *>(Key.data), Key.size);
			if(Name == "tw.options" || Name == "tw.bindings" || !Host.m_Catalog.Read(Owner.Id(), Name, Owner.m_Storage))
				return TwNil();
			return TwText(Owner.m_Storage.data(), Owner.m_Storage.size());
		}, this});
	Add("storage.write", "string,string->bool", "", "Write a private key and UTF-8 value. Up to 32 attempts per second per mod. Returns false on quota or failure.", {nullptr,
		[](void *pUser, const TwCall *pCall) {
			auto &Host = *static_cast<CRegistry *>(pUser);
			const auto &Key = pCall->args[0];
			const auto &Value = pCall->args[1];
			auto &Owner = *Host.m_apChain[Host.m_Depth - 1];
			const auto Name = std::string_view(static_cast<const char *>(Key.data), Key.size);
			if(Name == "tw.options" || Name == "tw.bindings" || !Owner.AllowWrite(std::chrono::steady_clock::now()))
				return TwBool(false);
			return TwBool(Host.m_Catalog.Write(Owner.Id(), {static_cast<const char *>(Key.data), Key.size},
				{static_cast<const char *>(Value.data), Value.size}));
		}, this});
}

bool CRegistry::Add(const char *pName, const char *pSignature, const char *pPermission, const char *pDoc, SListener Listener, bool Type)
{
	if(std::this_thread::get_id() != m_Thread || !Idle() || !pName || !pSignature || !Valid(pName) || std::strlen(pSignature) > 512 || (pDoc && std::strlen(pDoc) > 2048) ||
		(pPermission && *pPermission && !Valid(pPermission)) || m_Entries.size() >= 4096)
		return false;
	if(const auto *pOwner = Listener.m_pOwner)
	{
		if(!pOwner->m_Loading || !std::string_view(pName).starts_with(pOwner->m_pMod->m_Id + "."))
			return false;
		// 内建服务使用独立的顶层名字，脚本不能给宿主的接口追加同名子项。
		const std::string_view Id = pOwner->m_pMod->m_Id;
		const std::string Root = std::string(Id.substr(0, Id.find('.'))) + ".";
		auto First = m_Entries.lower_bound(Root);
		if(First != m_Entries.end() && First->first.starts_with(Root) && !First->second.m_Source.m_pOwner)
			return false;
		// 不允许新注册的名字覆盖现有函数或截断其下级命名空间。
		const std::string Prefix = std::string(pName) + ".";
		auto It = m_Entries.lower_bound(Prefix);
		if(It != m_Entries.end() && It->first.starts_with(Prefix))
			return false;
		const std::string_view Name(pName);
		for(auto Pos = Name.find('.'); Pos != Name.npos; Pos = Name.find('.', Pos + 1))
			if(m_Entries.contains(Name.substr(0, Pos)))
				return false;
	}
	auto [It, Inserted] = m_Entries.try_emplace(pName);
	if(!Inserted)
		return false;
	auto &B = It->second;
	B.m_Name = pName;
	B.m_Signature = pSignature;
	B.m_Permission = pPermission ? pPermission : "";
	B.m_Doc = pDoc ? pDoc : "";
	B.m_Source = Listener;
	B.m_Descriptor = {sizeof(TwDescriptor), B.m_Name.c_str(), B.m_Signature.c_str(), B.m_Permission.c_str(), B.m_Doc.c_str(), Type ? 2 : !Listener.m_pfn};
	if(B.Parse(*this))
		return true;
	m_Entries.erase(It);
	return false;
}

bool CRegistry::Allowed(const SInstance &Mod, const char *pPermission) const
{
	if(std::this_thread::get_id() != m_Thread || !Mod.m_Active || !pPermission)
		return false;
	if(!*pPermission)
		return true;
	// 调用链各方都需获准，不能通过另一脚本间接借用它的权限。
	if(!Mod.m_pMod->Allows(pPermission))
		return false;
	for(size_t i = 0; i < m_Depth; ++i)
		if(!m_apChain[i]->m_pMod->Allows(pPermission))
			return false;
	return true;
}

int CRegistry::Subscribe(SInstance &Mod, const char *pName, TwFn Fn, void *pUser)
{
	if(std::this_thread::get_id() != m_Thread || !Idle() || !Mod.m_Loading || !pName || !Fn)
		return 1;
	auto It = m_Entries.find(pName);
	if(It == m_Entries.end())
		return 1;
	auto &B = It->second;
	if(B.m_Descriptor.event != 1 || !Mod.CanSee(B.m_Source.m_pOwner) || !Allowed(Mod, B.m_Permission.c_str()) || B.m_vSubscribers.size() >= 2048)
		return 1;
	B.m_vSubscribers.push_back({&Mod, Fn, pUser});
	return 0;
}

TwValue CRegistry::Invoke(SListener Listener, const TwCall &Call)
{
	if(m_Depth >= m_apChain.size())
		return TwError("nested call limit");
	m_apChain[m_Depth++] = Listener.m_pOwner;
	TwValue Result;
	try
	{
		Result = Listener.m_pfn(Listener.m_pUser, &Call);
	}
	catch(...)
	{
		Result = TwError("native callback threw");
	}
	--m_Depth;
	if(!ValidValue(Result))
		Result = TwError("invalid callback result");
	return Result;
}

void CRegistry::Fail(SInstance &Owner, const std::string &Reason)
{
	if(!Owner.m_Active)
		return;
	Owner.m_Active = false;
	m_Log(Owner.Id(), Reason.c_str());
	if(m_OnFailure)
		m_OnFailure(Owner, Reason);
}

TwValue CRegistry::Call(SInstance &From, const char *pName, std::span<const TwValue> Args)
{
	if(!pName || !Allowed(From, "") || m_Depth >= m_apChain.size() - 1)
		return TwError("inactive mod, wrong thread or call depth exceeded");
	auto It = m_Entries.find(pName);
	if(It == m_Entries.end() || It->second.m_Descriptor.event || !From.CanSee(It->second.m_Source.m_pOwner))
		return TwError("unknown service or missing dependency");
	auto &B = It->second;
	if(!Allowed(From, B.m_Permission.c_str()))
		return TwError("permission denied");
	if(!B.Check(Args) || !CheckObjects(B, Args))
		return TwError("argument type/count mismatch");
	auto Service = B.m_Source;
	if(!Service.m_pOwner)
		Service.m_pOwner = &From;
	const auto LastObject = m_NextId;
	m_apChain[m_Depth++] = &From;
	auto Result = Invoke(Service, {Args.data(), Args.size(), From.Id(), nullptr});
	--m_Depth;
	if(Result.type == TW_ERROR && B.m_Source.m_pOwner && !Service.m_pOwner->m_pMod->m_Native)
	{
		const std::string Reason = Result.data ? std::string(static_cast<const char *>(Result.data), std::min<size_t>(Result.size, 2048)) : "script service error";
		Fail(*Service.m_pOwner, std::string(pName) + ": disabled: " + Reason);
	}
	if(Result.type != TW_NIL && Result.type != TW_ERROR && Result.type != B.m_Return)
		return TwError("service result disagrees with signature");
	if(Result.type == TW_OBJECT)
	{
		auto *pObject = Lookup(Result);
		if(!pObject || pObject->m_Type != B.m_ObjectResult)
			return TwError("expired or incorrect object returned");
		// 工厂刚创建并交给调用者的对象随调用者销毁。转发已有句柄不转移它的所有权。
		if(reinterpret_cast<uintptr_t>(Result.data) > LastObject && pObject->m_pOwner == Service.m_pOwner &&
			pObject->m_pOwner != &From && !pObject->m_pClient)
			pObject->m_pClient = &From;
	}
	return Result;
}

void CRegistry::Profile(bool Enabled)
{
	m_Profile = Enabled;
	m_Summary = {};
	m_Frames = 0;
	for(auto &[Id, pOwner] : m_Instances)
		pOwner->m_Metrics = {};
}

void CRegistry::DrawBudget(unsigned Microseconds)
{
	m_DrawBudget = {uint64_t(Microseconds) * 1000, 0};
}

void CRegistry::NextFrame()
{
	if(m_Profile || m_DrawBudget.m_LimitNs)
		++m_Frames;
	m_DrawBudget.m_UsedNs = 0;
}

SModMetrics CRegistry::Metrics(std::string_view Id) const
{
	SModMetrics Result;
	if(Id.empty())
	{
		Result = m_Summary;
		for(const auto &[Name, pOwner] : m_Instances)
			if(pOwner->m_Active)
				Result.m_Heap += TwLuauHeap(pOwner->m_pState, pOwner->m_pfnUnload);
	}
	else if(const auto It = m_Instances.find(Id); It != m_Instances.end())
	{
		const auto *p = It->second;
		Result = p->m_Metrics;
		Result.m_Heap = TwLuauHeap(p->m_pState, p->m_pfnUnload);
	}
	Result.m_Frames = m_Frames;
	return Result;
}

bool CRegistry::Dispatch(const char *pName, std::span<const TwValue> Args, void *pInternal, std::string_view Only, SInstance *pFrom, bool FreshOnly)
{
	const auto It = m_Entries.find(pName);
	if(It == m_Entries.end() || m_Depth >= m_apChain.size() - 1)
		return false;
	const auto &B = It->second;
	if(B.m_Descriptor.event != 1 || B.m_Source.m_pOwner != pFrom || !B.Check(Args) || !CheckObjects(B, Args))
		return false;
	if(pFrom)
		m_apChain[m_Depth++] = pFrom;
	// 自选软预算只约束装饰层，不能截断按键松开、模拟、资源释放、管理页或接管者。
	const bool Outer = !pFrom && !m_Depth;
	const bool Limited = Outer && m_DrawBudget.m_LimitNs && (B.m_Name == "hud.draw" ||
		B.m_Name == "world.after_background" || B.m_Name == "world.before_players" ||
		B.m_Name == "world.after_players" || B.m_Name == "world.after_foreground" || B.m_Name == "world.after_names");
	const bool Measure = Outer && (m_Profile || Limited);
	bool Handled = false;
	for(const auto &L : B.m_vSubscribers)
	{
		auto &Owner = *L.m_pOwner;
		if(!Owner.m_Active || (FreshOnly && Owner.m_Retained) || (!Only.empty() && Owner.Id() != Only) || !Allowed(Owner, B.m_Permission.c_str()))
			continue;
		if(Limited && m_DrawBudget.Exhausted())
		{
			++Owner.m_Metrics.m_Skipped;
			++m_Summary.m_Skipped;
			continue;
		}
		using TClock = std::chrono::steady_clock;
		const auto Start = Measure ? TClock::now() : TClock::time_point{};
		TwValue Result = Invoke(L, {Args.data(), Args.size(), pFrom ? pFrom->Id() : "teeweave", Owner.Advanced() ? pInternal : nullptr});
		if(Measure)
		{
			const auto Duration = uint64_t(std::chrono::duration_cast<std::chrono::nanoseconds>(TClock::now() - Start).count());
			if(Limited)
				m_DrawBudget.m_UsedNs += Duration;
			if(m_Profile)
			{
				Owner.m_Metrics.Sample(m_Frames, Duration);
				m_Summary.Sample(m_Frames, Duration);
			}
		}
		if(Result.type == TW_ERROR)
		{
			const std::string Reason = Result.data ? std::string(static_cast<const char *>(Result.data), std::min<size_t>(Result.size, 2048)) : "invalid callback";
			Fail(Owner, std::string(pName) + ": disabled: " + Reason);
		}
		else if(Owner.m_Active && Result.type == TW_BOOL && Result.number != 0)
			Handled = true;
	}
	if(pFrom)
		--m_Depth;
	return pFrom || Handled;
}

void CRegistry::SortListeners()
{
	for(auto &[Name, Binding] : m_Entries)
		std::stable_sort(Binding.m_vSubscribers.begin(), Binding.m_vSubscribers.end(),
			[](const auto &A, const auto &B) { return A.m_pOwner->m_Order < B.m_pOwner->m_Order; });
}

bool CRegistry::Listening(const char *pName, std::string_view Only) const
{
	auto It = m_Entries.find(pName);
	if(It == m_Entries.end())
		return false;
	for(const auto &L : It->second.m_vSubscribers)
		if(L.m_pOwner->m_Active && (Only.empty() || L.m_pOwner->Id() == Only))
			return true;
	return false;
}

CRegistry::SObject *CRegistry::Lookup(TwValue Value)
{
	if(Value.type != TW_OBJECT)
		return nullptr;
	const auto It = m_Objects.find(reinterpret_cast<uintptr_t>(Value.data));
	return It == m_Objects.end() ? nullptr : &It->second;
}

bool CRegistry::CheckObjects(const SBinding &Binding, std::span<const TwValue> Args)
{
	for(size_t i = 0; i < Args.size(); ++i)
		if(Args[i].type == TW_OBJECT)
		{
			const auto *pObject = Lookup(Args[i]);
			if(!pObject || !pObject->m_pOwner->m_Active || pObject->m_Type != Binding.m_vObjectArgs[i])
				return false;
		}
	return true;
}

int CRegistry::Drop(SInstance &Mod, TwValue Value)
{
	const auto *pObject = Lookup(Value);
	if(!pObject || pObject->m_pOwner != &Mod)
		return 1;
	auto Node = m_Objects.extract(reinterpret_cast<uintptr_t>(Value.data));
	try { Node.mapped().m_pfnRelease(Node.mapped().m_pPayload); }
	catch(...) { return 1; }
	return 0;
}

void CRegistry::Prepare(SInstance &Mod)
{
	m_Instances.insert_or_assign(Mod.Id(), &Mod);
	Mod.m_Api = {sizeof(TwApi), TW_ABI_MAJOR, TW_ABI_MINOR, &Mod, Mod.Id(), TW_BUILD_ID,
		[](void *p, const char *s) {
			auto &M = Self(p);
			if(!s || std::this_thread::get_id() != M.m_pHost->m_Thread)
				return;
			if(M.m_Loading && !M.m_pMod->m_Native)
				M.m_LoadMessage.assign(s, std::min<size_t>(std::strlen(s), 2048));
			M.m_pHost->m_Log(M.Id(), s);
		},
		[](void *p, const char *n, TwFn f, void *u) { return Self(p).m_pHost->Subscribe(Self(p), n, f, u); },
		[](void *p, const char *n, const TwValue *a, size_t c) {
			if((c && !a) || c > 32) return TwError("invalid argument span");
			return Self(p).m_pHost->Call(Self(p), n, {a, c}); },
		[](void *p, const char *n, const char *s, const char *perm, const char *doc, TwFn f, void *u) {
			return f && Self(p).m_pHost->Add(n, s, perm, doc, {&Self(p), f, u}) ? 0 : 1; },
		[](void *p, const char *n, const char *s, const char *perm, const char *doc) {
			return Self(p).m_pHost->Add(n, s, perm, doc, {&Self(p), nullptr, nullptr}) ? 0 : 1; },
		[](void *p, const char *n, const TwValue *a, size_t c) {
			auto &M = Self(p);
			return n && (!c || a) && c <= 32 && M.m_pHost->Allowed(M, "") &&
				M.m_pHost->Dispatch(n, {a, c}, nullptr, {}, &M) ? 0 : 1; },
		[](void *p, size_t i) -> const TwDescriptor * {
			const auto &vVisible = Self(p).m_vVisible;
			return i < vVisible.size() ? vVisible[i] : nullptr; },
		[](void *p, const char *perm) { return Self(p).m_pHost->Allowed(Self(p), perm) ? 1 : 0; },
		[](void *p, const char *n, TwCreateScript create, TwUnload destroy) {
			auto &M = Self(p);
			if(!M.m_pHost->Allowed(M, "") || !M.m_pHost->Idle() || !M.m_Loading || !M.m_pMod->m_Native || !create || !destroy || !n || M.m_pMod->m_Id != n)
				return 1;
			return M.m_pHost->m_Runtimes.emplace(n, SRuntime{&M, create, destroy}).second ? 0 : 1; },
		[](void *p, const char *n, const char *doc) {
			auto &M = Self(p);
			return M.m_pMod->m_Native && M.m_pHost->Add(n, "", "", doc, {&M, nullptr, nullptr}, true) ? 0 : 1; },
		[](void *p, const char *n, void *payload, TwUnload release) {
			auto &M = Self(p);
			auto &H = *M.m_pHost;
			if(!n || !M.m_pMod->m_Native || !payload || !release || !H.Allowed(M, "") || H.m_Objects.size() >= 65536)
				return TwError("cannot allocate object");
			const auto It = H.m_Entries.find(n);
			if(It == H.m_Entries.end() || It->second.m_Descriptor.event != 2 || It->second.m_Source.m_pOwner != &M)
				return TwError("object type is not owned by this mod");
			H.m_Objects.emplace(++H.m_NextId, SObject{&M, n, payload, release});
			return TwValue{TW_OBJECT, 0, reinterpret_cast<const void *>(H.m_NextId), 0}; },
		[](void *p, TwValue v) -> void * {
			auto &M = Self(p);
			if(!M.m_pHost->Allowed(M, ""))
				return nullptr;
			auto *pObj = M.m_pHost->Lookup(v);
			return pObj && pObj->m_pOwner == &M ? pObj->m_pPayload : nullptr; },
		[](void *p, TwValue v) { auto &M = Self(p); return M.m_pHost->Allowed(M, "") ? M.m_pHost->Drop(M, v) : 1; }};
	for(const auto &[Name, B] : m_Entries)
		if(Mod.CanSee(B.m_Source.m_pOwner))
			Mod.m_vVisible.push_back(&B.m_Descriptor);
}

const SRuntime *CRegistry::Runtime(std::string_view Name) const
{
	const auto It = m_Runtimes.find(Name);
	return It != m_Runtimes.end() && It->second.m_pOwner->m_Active ? &It->second : nullptr;
}

void CRegistry::Remove(SInstance &Mod)
{
	m_Instances.erase(Mod.Id());
	Mod.m_Active = false;
	for(auto It = m_Objects.begin(); It != m_Objects.end();)
	{
		if(It->second.m_pOwner == &Mod || It->second.m_pClient == &Mod)
		{
			const auto Id = It->first;
			Drop(*It->second.m_pOwner, TwValue{TW_OBJECT, 0, reinterpret_cast<const void *>(Id), 0});
			It = m_Objects.upper_bound(Id);
		}
		else
			++It;
	}
	for(auto &[Name, B] : m_Entries)
		std::erase_if(B.m_vSubscribers, [&](const auto &L) { return L.m_pOwner == &Mod; });
	std::erase_if(m_Entries, [&](const auto &Pair) { return Pair.second.m_Source.m_pOwner == &Mod; });
	std::erase_if(m_Runtimes, [&](const auto &Pair) { return Pair.second.m_pOwner == &Mod; });
}
}
