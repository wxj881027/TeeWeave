#include "api_docs.h"

#include "registry.h"

#include <map>
#include <sstream>
#include <string_view>

namespace tw
{
namespace
{
struct SNamespace
{
	std::map<std::string_view, SNamespace> m_Children;
	const SBinding *m_pFunction = nullptr;

	void Add(const SBinding &B)
	{
		std::string_view Name = B.m_Name;
		auto *pParent = this;
		while(true)
		{
			const size_t Dot = Name.find('.');
			const auto Part = Name.substr(0, Dot);
			// 与运行时一致，保留已占用的入口；冲突的函数仍可通过 weave.call 调用。
			if(pParent == this && (Part == "on" || Part == "provide" || Part == "event" ||
				Part == "emit" || Part == "call" || Part == "id" || Part == "allowed" || Part == "log" ||
				Part == "player" || Part == "players" || Part == "localPlayer"))
				return;
			pParent = &pParent->m_Children[Part];
			if(Dot == Name.npos)
			{
				pParent->m_pFunction = &B;
				return;
			}
			Name.remove_prefix(Dot + 1);
		}
	}
};

std::string TypeName(std::string_view Name)
{
	if(Name == "bool") return "boolean";
	if(Name == "number" || Name == "string") return std::string(Name);
	if(Name == "numbers") return "{number}";
	if(Name == "nil" || Name == "void") return "nil";
	// 点号、连字符和下划线使用不同转义，防止两个扩展生成同名类型。
	std::string Result = "Tw_";
	for(const char C : Name)
	{
		if(C == '.') Result += "_d";
		else if(C == '-') Result += "_h";
		else if(C == '_') Result += "__";
		else Result += C;
	}
	return Result;
}

std::string InputType(std::string_view Name)
{
	return Name == "numbers" ? "({number} | buffer)" : TypeName(Name);
}

std::string Parameters(const SBinding &B, bool IsInput)
{
	std::string_view Args = B.m_Signature;
	Args = Args.substr(0, Args.find("->"));
	std::string Result;
	int Index = 0;
	while(!Args.empty())
	{
		const size_t Comma = Args.find(',');
		if(Index)
			Result += ", ";
		const auto Name = Args.substr(0, Comma);
		Result += "arg" + std::to_string(++Index) + ": " + (IsInput ? InputType(Name) : TypeName(Name));
		if(Comma == Args.npos)
			break;
		Args.remove_prefix(Comma + 1);
	}
	return Result;
}

std::string Returns(const SBinding &B)
{
	const std::string_view Signature(B.m_Signature);
	auto Result = TypeName(Signature.substr(Signature.find("->") + 2));
	if(B.m_Name == "storage.read")
		Result += '?';
	return Result;
}

void Comment(std::ostream &Out, const SBinding &B)
{
	Out << "--- " << B.m_Name;
	if(B.m_Source.m_pOwner)
		Out << " [requires=" << B.m_Source.m_pOwner->Id() << ']';
	if(!B.m_Permission.empty())
		Out << " [permission=" << B.m_Permission << ']';
	Out << ' ';
	// 外部文档只能进入当前行注释。清除换行及终端控制符，避免拼接额外声明。
	for(const unsigned char C : B.m_Doc)
		Out << (C < 32 || C == 127 ? ' ' : static_cast<char>(C));
	Out << '\n';
}

void Namespace(std::ostream &Out, const SNamespace &Node, const std::string &Indent)
{
	for(const auto &[Name, Child] : Node.m_Children)
	{
		if(Child.m_pFunction)
		{
			Out << Indent;
			Comment(Out, *Child.m_pFunction);
		}
		// 注册表只接受字母、数字、下划线、点和连字符。字符串键也覆盖关键字和数字开头的名字。
		Out << Indent << "[\"" << Name << "\"]: ";
		if(Child.m_pFunction)
			Out << '(' << Parameters(*Child.m_pFunction, true) << ") -> " << Returns(*Child.m_pFunction) << ",\n";
		else
		{
			Out << "{\n";
			Namespace(Out, Child, Indent + '\t');
			Out << Indent << "},\n";
		}
	}
}

void Overloads(std::ostream &Out, const CRegistry &Registry, bool Events)
{
	Out << (Events ? "\ton:\n" : "\tcall:\n");
	size_t Count = 0;
	for(const auto &[Name, B] : Registry.Entries())
	{
		if(B.m_Descriptor.event != int(Events) || (B.m_Source.m_pOwner && !B.m_Source.m_pOwner->m_Active))
			continue;
		// 分组避免大型整合包触发 Luau 单个交集的类型长度上限。
		if(Count % 128 == 0)
			Out << (Count ? "\t\t) & (\n" : "\t\t(\n");
		Out << "\t\t\t";
		Comment(Out, B);
		Out << "\t\t\t" << (Count % 128 ? "& " : "");
		const std::string Args = Parameters(B, !Events);
		if(Events)
			Out << "((event: \"" << Name << "\", callback: (" << Args << ") -> ...any) -> ())\n";
		else
			Out << "((name: \"" << Name << '"' << (Args.empty() ? "" : ", ") << Args << ") -> " << Returns(B) << ")\n";
		++Count;
	}
	if(Count)
		Out << "\t\t) &\n";
	if(Events)
		Out << "\t\t((event: string, callback: (...any) -> ...any) -> ()),\n";
	else
		Out << "\t\t((name: string, ...any) -> any),\n";
}
}

std::string LuauTypes(const CRegistry &Registry)
{
	std::ostringstream Out;
	Out << "-- TeeWeave: generated from the active registry. Third-party descriptions are untrusted metadata.\n";
	SNamespace Root;
	for(const auto &[Name, B] : Registry.Entries())
	{
		if(B.m_Source.m_pOwner && !B.m_Source.m_pOwner->m_Active)
			continue;
		if(B.m_Descriptor.event == 2)
		{
			Comment(Out, B);
			Out << "declare extern type " << TypeName(Name) << " with\nend\n";
		}
		else if(B.m_Descriptor.event == 0)
			Root.Add(B);
	}
	Out << R"(declare weave: {
	id: string,
	--- Visible player snapshots. Absent players return nil. Use world.actors for packed data.
	player: (id: number) -> {id: number, position: {x: number, y: number}, velocity: {x: number, y: number}, angle: number, direction: number, weapon: number, attackTick: number, jumped: number, hookState: number, hookEnd: {x: number, y: number}, hookedId: number, team: number, freezeEnd: number, flags: number, freezeStart: number, frozen: boolean, deepFrozen: boolean, liveFrozen: boolean, solo: boolean}?,
	localPlayer: () -> {id: number, position: {x: number, y: number}, velocity: {x: number, y: number}, angle: number, direction: number, weapon: number, attackTick: number, jumped: number, hookState: number, hookEnd: {x: number, y: number}, hookedId: number, team: number, freezeEnd: number, flags: number, freezeStart: number, frozen: boolean, deepFrozen: boolean, liveFrozen: boolean, solo: boolean}?,
	players: () -> {{id: number, position: {x: number, y: number}, velocity: {x: number, y: number}, angle: number, direction: number, weapon: number, attackTick: number, jumped: number, hookState: number, hookEnd: {x: number, y: number}, hookedId: number, team: number, freezeEnd: number, flags: number, freezeStart: number, frozen: boolean, deepFrozen: boolean, liveFrozen: boolean, solo: boolean}},
	allowed: (permission: string) -> boolean,
	log: (...any) -> (),
	provide: (name: string, signature: string, callback: (...any) -> ...any, doc: string?, permission: string?) -> (),
	event: (name: string, signature: string, doc: string?, permission: string?) -> (),
	emit: (name: string, ...any) -> (),
)";
	Overloads(Out, Registry, true);
	Overloads(Out, Registry, false);
	Namespace(Out, Root, "\t");
	Out << "}\n";
	return Out.str();
}
}
