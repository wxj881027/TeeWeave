#include "discovery.h"

#include <algorithm>

namespace tw
{
namespace
{
void LowerCase(std::string &Text)
{
	for(char &C : Text)
		if(C >= 'A' && C <= 'Z')
			C += 'a' - 'A';
}

void Normalize(std::string &Text)
{
	LowerCase(Text);
	// 与离线目录一致，插件 ID、旧配置名和动作名可以混用点、横线和下划线。
	// 保留纯分隔符查询，避免空字符串意外匹配所有插件。
	if(Text.find_first_not_of("._-") != std::string::npos)
		std::erase_if(Text, [](char C) { return C == '.' || C == '_' || C == '-'; });
}
}

SListing::SListing(const SMod &Mod, std::span<const SOption> Options)
{
	m_Source = Mod.m_Id.substr(0, Mod.m_Id.find('.'));
	// 保留发布者书写的大小写。没有来源前缀的独立脚本按作者或运行时归类。
	if(Mod.m_Id.find('.') == std::string::npos)
		m_Source = !Mod.m_Author.empty() ? Mod.m_Author : (Mod.m_Native ? "DLL" : Mod.m_Runtime);
	else if(Mod.m_Name.find(' ') == m_Source.size())
	{
		auto Prefix = Mod.m_Name.substr(0, m_Source.size());
		LowerCase(Prefix);
		if(Prefix == m_Source)
			m_Source = Mod.m_Name.substr(0, m_Source.size());
	}
	m_Category = Mod.m_Category;
	auto Add = [this](std::string_view Value) {
		m_Index.append(Value);
		m_Index += '\n';
	};
	Add(Mod.m_Id);
	Add(Mod.m_Name);
	Add(Mod.m_Description);
	Add(Mod.m_Usage);
	Add(Mod.m_Parameters);
	Add(Mod.m_Author);
	Add(Mod.m_Tags);
	Add(m_Category);
	for(const auto &Id : Mod.m_vConflicts)
		Add(Id);
	Add(Mod.m_Native ? "DLL" : Mod.m_Runtime);
	for(const auto &Permission : Mod.m_vPermissions)
		Add(Permission);
	for(const auto *pFields : {&Mod.m_vActions, &Mod.m_vTexts, &Mod.m_vGroups})
		for(const auto &[Key, Label] : *pFields)
		{
			Add(Key);
			Add(Label);
		}
	for(const auto &Option : Options)
	{
		Add(Option.m_Key);
		Add(Option.m_Label);
		for(const auto &Choice : Option.m_vChoices)
			Add(Choice);
	}
	Normalize(m_Index);
}

std::vector<std::string> SListing::Terms(std::string_view Query)
{
	std::vector<std::string> vTerms;
	for(size_t Begin = Query.find_first_not_of(" \t"); Begin != Query.npos;)
	{
		const size_t End = Query.find_first_of(" \t", Begin);
		vTerms.emplace_back(Query.substr(Begin, End - Begin));
		Normalize(vTerms.back());
		Begin = Query.find_first_not_of(" \t", End);
	}
	return vTerms;
}

bool SListing::Matches(const std::vector<std::string> &vTerms) const
{
	return std::all_of(vTerms.begin(), vTerms.end(), [&](const auto &Term) { return m_Index.find(Term) != m_Index.npos; });
}

void SGrantSelection::Start(const SMod &Mod, bool Enable)
{
	m_vGranted.clear();
	m_Enabling = Enable;
	for(const auto &Name : Mod.m_vPermissions)
		if(Mod.Allows(Name) || (Enable && Mod.Required(Name)))
			m_vGranted.push_back(Name);
}

bool SGrantSelection::Contains(const std::string &Name) const
{
	return std::find(m_vGranted.begin(), m_vGranted.end(), Name) != m_vGranted.end();
}

bool SGrantSelection::Toggle(const SMod &Mod, const std::string &Name)
{
	if((m_Enabling && Mod.Required(Name)) ||
		std::find(Mod.m_vPermissions.begin(), Mod.m_vPermissions.end(), Name) == Mod.m_vPermissions.end())
		return false;
	if(!std::erase(m_vGranted, Name))
		m_vGranted.push_back(Name);
	return true;
}

bool SGrantSelection::NeedsReview(const SMod &Mod) const
{
	return Mod.m_Native ? !Mod.m_Trusted :
		std::any_of(Mod.m_vPermissions.begin(), Mod.m_vPermissions.end(), [&](const auto &Name) { return !Mod.Allows(Name); });
}
}
