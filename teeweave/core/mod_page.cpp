#include "mod_page.h"

#include "platform.h"

#include <mods/catalog.h>

#include <algorithm>
#include <cmath>
#include <utility>

namespace tw
{
namespace
{
std::string_view TextArg(const TwValue &Value)
{
	return Value.size ? std::string_view(static_cast<const char *>(Value.data), Value.size) : std::string_view{};
}

bool ValidIndex(double Index, size_t Count)
{
	return Index >= 1 && Index <= Count && std::trunc(Index) == Index;
}
}

CModPage::CModPage(CPlatform &Platform) :
	m_Platform(Platform)
{
	Platform.Event("manager.replace", "number,number,number,number,bool,bool,bool,number,bool,number,numbers,numbers,string,string",
		"ui.manager", "Selected manager page: width, height, x, y, click, held, release, wheel, Chinese, dt, matching row IDs, all states (0 off/1 running/2 stopped/3 pending/4 until restart), focus ID, feedback. Return true to present.");
	Platform.Register("manager.field", "number,string->string", "ui.manager",
		"Manager only. 1-based row and id, name, runtime, version, description, usage, parameters, category, author, tags or requires. No paths, storage, grants or private errors.",
		[](void *pUser, const TwCall *pCall) {
			auto &Page = *static_cast<CModPage *>(pUser);
			const auto *pMod = Page.Row(pCall);
			return pMod ? Page.Field(*pMod, TextArg(pCall->args[1])) : TwError("invalid manager row or context");
		}, this);
	Platform.Register("manager.info", "number->numbers", "ui.manager",
		"Manager only. Row -> enabled, standard option count, custom panel, direct toggle allowed, requested permission count.",
		[](void *pUser, const TwCall *pCall) {
			auto &Page = *static_cast<CModPage *>(pUser);
			const auto *pMod = Page.Row(pCall);
			if(!pMod)
				return TwError("invalid manager row or context");
			const auto &Id = pMod->m_Id;
			Page.m_aNumbers = {double(pMod->m_Enabled), double(Page.m_Platform.Options(Id).size()),
				double(!Id.empty() && Page.m_Platform.Listening("settings.draw", Id)), double(Page.CanToggle(*pMod)), double(pMod->m_vPermissions.size())};
			return TwNumbers(Page.m_aNumbers.data(), Page.m_aNumbers.size());
		}, this);
	Platform.Register("manager.option", "number,number->numbers", "ui.manager",
		"Manager only. 1-based row, option -> value, minimum, maximum, default, number of choices.",
		[](void *pUser, const TwCall *pCall) {
			auto &Page = *static_cast<CModPage *>(pUser);
			const auto *pMod = Page.Row(pCall);
			if(!pMod)
				return TwError("invalid manager row or context");
			const auto Options = Page.m_Platform.Options(pMod->m_Id);
			const double Index = pCall->args[1].number;
			if(!ValidIndex(Index, Options.size()))
				return TwError("invalid manager option");
			const auto &Item = Options[size_t(Index) - 1];
			Page.m_aNumbers = {double(Item.m_Value), double(Item.m_Min), double(Item.m_Max), double(Item.m_Default), double(Item.m_vChoices.size())};
			return TwNumbers(Page.m_aNumbers.data(), Page.m_aNumbers.size());
		}, this);
	Platform.Register("manager.label", "number,number,number->string", "ui.manager",
		"Manager only. 1-based row, option and choice. Choice 0 returns the option label.",
		[](void *pUser, const TwCall *pCall) {
			auto &Page = *static_cast<CModPage *>(pUser);
			const auto *pMod = Page.Row(pCall);
			if(!pMod)
				return TwError("invalid manager row or context");
			const auto Options = Page.m_Platform.Options(pMod->m_Id);
			const double Index = pCall->args[1].number;
			if(!ValidIndex(Index, Options.size()))
				return TwError("invalid manager option");
			const auto &Item = Options[size_t(Index) - 1];
			const double Choice = pCall->args[2].number;
			if(Choice == 0)
				return TwString(Item.m_Label.c_str());
			if(!ValidIndex(Choice, Item.m_vChoices.size()))
				return TwError("invalid manager choice");
			return TwString(Item.m_vChoices[size_t(Choice) - 1].c_str());
		}, this);
	Platform.Register("manager.request", "number,string,number,number->bool", "ui.manager",
		"Manager only. Row, action (toggle/set/reset/custom/details/review), option and value (0 when unused). Review only opens the host consent dialog. At most one request per physical release. Committed after a successful page callback.",
		[](void *pUser, const TwCall *pCall) {
			auto &Page = *static_cast<CModPage *>(pUser);
			const auto *pMod = Page.Row(pCall);
			return pMod ? Page.Request(*pMod, pCall->args) : TwBool(false);
		}, this);
}

const char *CModPage::Provider() const
{
	const auto &Catalog = m_Platform.Catalog();
	const auto Id = Catalog.Selected("manager");
	if(Id.empty())
		return nullptr;
	const auto *pMod = Catalog.Find(Id);
	return pMod && pMod->Allows("ui.manager") && m_Platform.Selected("manager", "manager.replace") ? pMod->m_Id.c_str() : nullptr;
}

bool CModPage::Render(const SPageFrame &Frame, SAction &Result)
{
	Result = {};
	const auto *pProvider = Provider();
	if(!pProvider || m_pFrame || Frame.m_States.size() != m_Platform.Catalog().Mods().size())
		return false;
	m_pFrame = &Frame;
	m_pOwner = pProvider;
	m_Action = {};
	struct SScope
	{
		CModPage &m_Page;
		~SScope()
		{
			m_Page.m_pOwner = nullptr;
			m_Page.m_pFrame = nullptr;
		}
	} Scope{*this};
	if(!m_Platform.Replace("manager", "manager.replace",
		{TwNumber(Frame.m_Width), TwNumber(Frame.m_Height), TwNumber(Frame.m_X), TwNumber(Frame.m_Y),
			TwBool(Frame.m_Clicked), TwBool(Frame.m_Held), TwBool(Frame.m_Released), TwNumber(Frame.m_Wheel),
			TwBool(Frame.m_Chinese), TwNumber(Frame.m_Delta), TwNumbers(Frame.m_Rows.data(), Frame.m_Rows.size()),
			TwNumbers(Frame.m_States.data(), Frame.m_States.size()), TwString(Frame.m_pFocus), TwString(Frame.m_pFeedback)}) ||
		!m_Platform.Active(pProvider))
		return false;
	Result = std::move(m_Action);
	return true;
}

const SMod *CModPage::Row(const TwCall *pCall) const
{
	if(!m_pFrame || !pCall->caller || std::string_view(m_pOwner) != pCall->caller)
		return nullptr;
	const double Row = pCall->args[0].number;
	const auto &vMods = m_Platform.Catalog().Mods();
	return ValidIndex(Row, vMods.size()) ? &vMods[size_t(Row) - 1] : nullptr;
}

TwValue CModPage::Field(const SMod &Mod, std::string_view Key)
{
	if(Key == "id")
		return TwString(Mod.m_Id.c_str());
	if(Key == "name")
		return TwString(Mod.m_Name.c_str());
	if(Key == "description")
		return TwString(Mod.m_Description.c_str());
	if(Key == "parameters")
		return TwString(Mod.m_Parameters.c_str());
	if(Key == "usage")
		return TwString(Mod.m_Usage.c_str());
	if(Key == "author")
		return TwString(Mod.m_Author.c_str());
	if(Key == "tags")
		return TwString(Mod.m_Tags.c_str());
	if(Key == "category")
		return TwString(Mod.m_Category.c_str());
	if(Key == "version")
		return TwString(Mod.m_Version.c_str());
	if(Key == "runtime")
		return TwString(Mod.m_Native ? "DLL" : Mod.m_Runtime == "luau" ? "Luau" : Mod.m_Runtime.c_str());
	if(Key == "requires")
	{
		m_Text.clear();
		for(const auto &Id : Mod.m_vRequires)
		{
			if(!m_Text.empty())
				m_Text += ", ";
			m_Text += Id;
		}
		return TwString(m_Text.c_str());
	}
	return TwError("unknown manager field");
}

bool CModPage::CanToggle(const SMod &Mod) const
{
	// 原生代码、有额外权限的脚本及其他管理器的启停仍需走宿主。当前页面可以停用自己。
	return m_Platform.Catalog().Find(Mod.m_Id) == &Mod && !Mod.m_Native &&
		((Mod.m_vPermissions.empty() && Mod.m_Runtime == "luau" && Mod.m_vReplaces.empty()) ||
			(Mod.m_Enabled && Mod.m_Id == m_pOwner));
}

TwValue CModPage::Request(const SMod &Mod, const TwValue *p)
{
	// 仅接收宿主本帧确认的松开动作。拒绝脚本模拟鼠标、后台写入、越过搜索结果和回调内重入卸载。
	const auto Rows = m_pFrame->m_Rows;
	if(!m_pFrame->m_Released || m_Action.m_Type != EAction::NONE ||
		std::find(Rows.begin(), Rows.end(), p[0].number) == Rows.end() || m_Platform.Catalog().Find(Mod.m_Id) != &Mod)
		return TwBool(false);
	const auto Cmd = TextArg(p[1]);
	SAction Next;
	Next.m_Id = Mod.m_Id;
	const auto Options = m_Platform.Options(Mod.m_Id);
	if(Cmd == "toggle" && CanToggle(Mod))
		Next.m_Type = EAction::TOGGLE;
	else if(Cmd == "review" && Mod.m_Valid && (!Mod.m_vPermissions.empty() || Mod.m_Native))
		Next.m_Type = EAction::REVIEW;
	else if(Cmd == "details")
		Next.m_Type = EAction::DETAILS;
	else if(Cmd == "custom" && m_Platform.Listening("settings.draw", Mod.m_Id))
		Next.m_Type = EAction::CUSTOM;
	else if(Cmd == "reset" && !Options.empty())
		Next.m_Type = EAction::RESET;
	else if(Cmd == "set" && ValidIndex(p[2].number, Options.size()))
	{
		const auto &Option = Options[size_t(p[2].number) - 1];
		const double Value = p[3].number;
		if(!Option.Available(Mod) || !(Value >= Option.m_Min && Value <= Option.m_Max && std::trunc(Value) == Value))
			return TwBool(false);
		Next.m_Type = EAction::SET;
		Next.m_Key = Option.m_Key;
		Next.m_Value = int(Value);
	}
	else
		return TwBool(false);
	m_Action = std::move(Next);
	return TwBool(true);
}
}
