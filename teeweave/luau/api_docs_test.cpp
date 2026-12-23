#include <core/api_docs.h>
#include <core/registry.h>

#include <Luau/Allocator.h>
#include <Luau/Parser.h>

#include <cstdio>
#include <fstream>
#include <iterator>
#include <stdexcept>

namespace
{
void Check(bool Ok, const char *pReason)
{
	if(!Ok)
		throw std::runtime_error(pReason);
}

Luau::AstType *Field(Luau::AstType *pType, std::string_view Name)
{
	auto *pTable = pType->as<Luau::AstTypeTable>();
	Check(pTable != nullptr, "expected namespace");
	for(const auto &Field : pTable->props)
		if(Field.name.value == Name)
			return Field.type;
	throw std::runtime_error("missing field " + std::string(Name));
}

void Validate(const tw::CRegistry &Registry, bool WithExtension)
{
	const auto Source = tw::LuauTypes(Registry);
	Luau::Allocator Allocator;
	Luau::AstNameTable Names(Allocator);
	Luau::ParseOptions Options;
	Options.allowDeclarationSyntax = true;
	const auto Result = Luau::Parser::parse(Source.data(), Source.size(), Names, Allocator, Options);
	if(!Result.errors.empty())
		throw std::runtime_error(Result.errors.front().what());
	Check(Result.root && Result.root->body.size == size_t(WithExtension ? 2 : 1), "unexpected declaration from metadata");
	auto *pGlobal = Result.root->body.data[WithExtension ? 1 : 0]->as<Luau::AstStatDeclareGlobal>();
	Check(pGlobal && std::string_view(pGlobal->name.value) == "weave", "global");
	Check(Field(pGlobal->type, "on")->is<Luau::AstTypeIntersection>(), "event overloads");
	Check(Field(pGlobal->type, "call")->is<Luau::AstTypeIntersection>(), "service overloads");
	if(WithExtension)
	{
		auto *pType = Result.root->body.data[0]->as<Luau::AstStatDeclareExternType>();
		Check(pType != nullptr, "opaque type");
		auto *pMethod = Field(Field(pGlobal->type, "clock-ui"), "end")->as<Luau::AstTypeFunction>();
		Check(pMethod && pMethod->argTypes.types.size == 2, "typed method");
		auto *pArg = pMethod->argTypes.types.data[0]->as<Luau::AstTypeReference>();
		Check(pArg && pArg->name == pType->name, "type identity");
	}
}
}

int main(int argc, char **argv)
{
	try
	{
		tw::CCatalog Catalog(std::filesystem::path{});
		tw::CRegistry Registry(Catalog, [](std::string_view, const char *) {});
		for(int i = 0; i < 130; ++i)
			Check(Registry.Add(("frame.tick" + std::to_string(i)).c_str(), "bool,number", "", "", {}), "register events");
		tw::SMod Mod;
		Mod.m_Id = "clock-ui";
		Mod.m_Native = true;
		tw::SInstance Provider{};
		Provider.m_pHost = &Registry;
		Provider.m_pMod = &Mod;
		Registry.Prepare(Provider);
		const auto &Api = Provider.m_Api;
		Check(Api.object_type(Api.ctx, "clock-ui.timer", "Clock\r\ndeclare unintended: boolean") == 0, "object type registration");
		Check(Api.provide(Api.ctx, "clock-ui.end", "clock-ui.timer,numbers->bool", "clock.read", "Try\n}\ndeclare other: number",
			[](void *, const TwCall *) { return TwBool(true); }, nullptr) == 0, "function registration");
		Validate(Registry, true);
		Registry.Remove(Provider);
		Validate(Registry, false);
		// 允许在打包后直接解析真实客户端导出的声明文件。
		for(int i = 1; i < argc; ++i)
		{
			std::ifstream File(argv[i], std::ios::binary);
			Check(File.good(), "cannot open declaration file");
			const std::string Source(std::istreambuf_iterator<char>{File}, {});
			Luau::Allocator Allocator;
			Luau::AstNameTable Names(Allocator);
			Luau::ParseOptions Options;
			Options.allowDeclarationSyntax = true;
			const auto Parsed = Luau::Parser::parse(Source.data(), Source.size(), Names, Allocator, Options);
			if(!Parsed.errors.empty())
				throw std::runtime_error(Parsed.errors.front().what());
			Check(Parsed.root && Parsed.root->body.size > 0, "empty declaration");
			const auto *pGlobal = Parsed.root->body.data[Parsed.root->body.size - 1]->as<Luau::AstStatDeclareGlobal>();
			Check(pGlobal && pGlobal->name == "weave", "no global weave table");
			Check(Field(Field(pGlobal->type, "game"), "player")->is<Luau::AstTypeFunction>(), "missing game binding");
		}
		std::puts("Luau declaration tests passed");
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::fprintf(stderr, "Luau declaration test failed: %s\n", Error.what());
		return 1;
	}
}
