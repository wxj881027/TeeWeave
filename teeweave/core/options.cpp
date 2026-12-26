#include "registry.h"

#include <mods/files.h>

#include <algorithm>
#include <charconv>
#include <cmath>

namespace tw
{
namespace
{
std::string_view Text(const TwValue &Value)
{
	return Value.size ? std::string_view(static_cast<const char *>(Value.data), Value.size) : std::string_view{};
}

bool Label(std::string_view Value)
{
	return !Value.empty() && Value.size() <= 96 &&
		std::none_of(Value.begin(), Value.end(), [](unsigned char C) { return C < 32 || C == 127; }) &&
		MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, Value.data(), static_cast<int>(Value.size()), nullptr, 0) > 0;
}

bool Integer(double Value)
{
	return std::abs(Value) <= 1000000 && std::trunc(Value) == Value;
}

int ReadValue(const SOption &Option, std::string_view Saved)
{
	while(!Saved.empty())
	{
		const auto End = Saved.find('\n');
		const auto Line = Saved.substr(0, End);
		const auto Separator = Line.find('=');
		if(Separator != Line.npos && Line.substr(0, Separator) == Option.m_Key)
		{
			int Value = 0;
			const auto *pEnd = Line.data() + Line.size();
			const auto Parsed = std::from_chars(Line.data() + Separator + 1, pEnd, Value);
			if(Parsed.ec == std::errc{} && Parsed.ptr == pEnd && Value >= Option.m_Min && Value <= Option.m_Max)
				return Value;
			break;
		}
		if(End == Saved.npos)
			break;
		Saved.remove_prefix(End + 1);
	}
	return Option.m_Default;
}

TwValue Declare(CCatalog &Catalog, SInstance &Owner, const TwValue *pArgs, bool Choice)
{
	if(!Owner.m_Loading || Owner.m_vOptions.size() >= SOption::MAX_OPTIONS)
		return TwError("declare at most 128 options while loading the mod");
	const auto Key = Text(pArgs[0]);
	if(Key.empty() || Key.size() > 48 || Key.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_-") != Key.npos ||
		std::any_of(Owner.m_vOptions.begin(), Owner.m_vOptions.end(), [&](const auto &O) { return O.m_Key == Key; }))
		return TwError("expected a unique option key with 1..48 lowercase letters, digits, _ or -");
	if(!Label(Text(pArgs[1])) || !Integer(pArgs[2].number))
		return TwError("invalid option label or integer default");

	SOption Option{};
	Option.m_Key = Key;
	Option.m_Label = Text(pArgs[1]);
	Option.m_Default = int(pArgs[2].number);
	if(Choice)
	{
		auto Items = Text(pArgs[3]);
		while(true)
		{
			const auto Separator = Items.find('|');
			const auto Item = Items.substr(0, Separator);
			if(!Label(Item) || Option.m_vChoices.size() >= 8)
				return TwError("expected 2..8 non-empty choice labels separated by |");
			Option.m_vChoices.emplace_back(Item);
			if(Separator == Items.npos)
				break;
			Items.remove_prefix(Separator + 1);
		}
		Option.m_Min = 1;
		Option.m_Max = int(Option.m_vChoices.size());
	}
	else
	{
		if(!Integer(pArgs[3].number) || !Integer(pArgs[4].number))
			return TwError("slider limits must be integers in -1000000..1000000");
		Option.m_Min = int(pArgs[3].number);
		Option.m_Max = int(pArgs[4].number);
	}
	if(Option.m_Min >= Option.m_Max || Option.m_Default < Option.m_Min || Option.m_Default > Option.m_Max)
		return TwError("invalid option range or default");

	// 一组参数只读一次私有存储。即使 Mod 自己写入异常值，也不能把非法索引送进菜单。
	if(Owner.m_vOptions.empty())
		Catalog.Read(Owner.Id(), "tw.options", Owner.m_SavedOptions);
	Option.m_Value = ReadValue(Option, Owner.m_SavedOptions);
	Owner.m_vOptions.push_back(std::move(Option));
	return TwNumber(Owner.m_vOptions.back().m_Value);
}
}

bool SOption::Available(const SMod &Mod) const
{
	for(const auto &[Key, Permission] : Mod.m_vNeeds)
		if(Key == m_Key && !Mod.Allows(Permission))
			return false;
	return true;
}

void CRegistry::RegisterOptions()
{
	Add("options.slider", "string,string,number,number,number->number", "", "During load: key, label, integer default, min, max. Returns saved value or default. Up to 128 options.", {nullptr,
		[](void *pUser, const TwCall *pCall) {
			auto &Host = *static_cast<CRegistry *>(pUser);
			return Declare(Host.m_Catalog, *Host.m_apChain[Host.m_Depth - 1], pCall->args, false);
		}, this});
	Add("options.choice", "string,string,number,string->number", "", "During load: key, label, 1-based default, 2..8 labels separated by |. Returns saved index or default.", {nullptr,
		[](void *pUser, const TwCall *pCall) {
			auto &Host = *static_cast<CRegistry *>(pUser);
			return Declare(Host.m_Catalog, *Host.m_apChain[Host.m_Depth - 1], pCall->args, true);
		}, this});
	Add("options.get", "string->number", "", "Read a declared slider value or choice index by key for this mod.", {nullptr,
		[](void *pUser, const TwCall *pCall) {
			auto &Host = *static_cast<CRegistry *>(pUser);
			const auto &Owner = *Host.m_apChain[Host.m_Depth - 1];
			const auto Key = Text(pCall->args[0]);
			for(const auto &Option : Owner.m_vOptions)
				if(Option.m_Key == Key)
					return TwNumber(Option.m_Value);
			return TwError("unknown option key");
		}, this});
	Add("options.changed", "string,number", "", "Only the owner receives key, new value after a saved change or reset. Initial values are returned at declaration.", {});
}
}
