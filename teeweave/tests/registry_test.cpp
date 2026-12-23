#include <core/registry.h>

#include <iostream>
#include <stdexcept>
#include <thread>

namespace
{
void Check(bool Ok, int Line)
{
	if(!Ok)
		throw std::runtime_error("registry assertion at line " + std::to_string(Line));
}
#define CHECK(Test) Check((Test), __LINE__)

struct CAgents
{
	tw::CCatalog m_Catalog{{}};
	tw::CRegistry m_Host{m_Catalog, [](std::string_view, const char *) {}};
	tw::SInstance m_Provider{};
	tw::SInstance m_Client{};
	int m_Releases = 0;
	int m_Calls = 0;

	CAgents()
	{
		m_Provider.m_pHost = &m_Host;
		m_Provider.m_Record.m_Id = "factory";
		m_Provider.m_Record.m_Native = true;
		m_Host.Prepare(m_Provider);
		m_Client.m_pHost = &m_Host;
		m_Client.m_Record.m_Id = "app";
		m_Client.m_Record.m_vRequires = {"factory"};
		m_Host.Prepare(m_Client);
	}
};

void ObjectLifetime()
{
	CAgents F;
	const auto &Api = F.m_Provider.m_Api;
	CHECK(!Api.object_type(Api.ctx, "factory.thing", ""));
	CHECK(!Api.provide(Api.ctx, "factory.create", "->factory.thing", "", "", [](void *pUser, const TwCall *) {
		auto &Fixture = *static_cast<CAgents *>(pUser);
		const auto &Source = Fixture.m_Provider.m_Api;
		return Source.object(Source.ctx, "factory.thing", &Fixture, [](void *p) { ++static_cast<CAgents *>(p)->m_Releases; });
	}, &F));
	const auto &Client = F.m_Client.m_Api;
	const TwValue First = Client.call(Client.ctx, "factory.create", nullptr, 0);
	const TwValue Second = Client.call(Client.ctx, "factory.create", nullptr, 0);
	CHECK(First.type == TW_OBJECT && Second.type == TW_OBJECT && First.data != Second.data);
	CHECK(!Client.unwrap(Client.ctx, First) && Client.drop(Client.ctx, First) != 0);
	CHECK(Api.unwrap(Api.ctx, First) == &F && !Api.drop(Api.ctx, First));
	CHECK(F.m_Releases == 1);
	F.m_Host.Remove(F.m_Client);
	CHECK(F.m_Releases == 2 && !Api.unwrap(Api.ctx, Second));
	F.m_Host.Remove(F.m_Provider);
	CHECK(F.m_Releases == 2);
}

TwValue Nested(void *p, const TwCall *)
{
	auto &F = *static_cast<CAgents *>(p);
	const auto &Api = F.m_Provider.m_Api;
	if(!Api.on(Api.ctx, "factory.signal", Nested, &F) || !Api.event(Api.ctx, "factory.nested", "", "", ""))
		return TwError("mutated subscriptions during dispatch");
	++F.m_Calls;
	return TwNil();
}

void StorageBudget()
{
	tw::SInstance First{}, Second{};
	const auto Start = std::chrono::steady_clock::time_point{};
	for(int i = 0; i < 32; ++i)
		CHECK(First.AllowWrite(Start));
	CHECK(!First.AllowWrite(Start + std::chrono::milliseconds(999)));
	CHECK(Second.AllowWrite(Start));
	CHECK(First.AllowWrite(Start + std::chrono::seconds(1)));
}

void RegistrationAndThread()
{
	CAgents F;
	const auto &Api = F.m_Provider.m_Api;
	CHECK(!Api.event(Api.ctx, "factory.signal", "", "", ""));
	CHECK(!Api.on(Api.ctx, "factory.signal", Nested, &F));
	CHECK(!Api.emit(Api.ctx, "factory.signal", nullptr, 0));
	CHECK(F.m_Calls == 1 && F.m_Provider.m_Active);
	CHECK(Api.event(Api.ctx, "somebody.signal", "", "", "") != 0);
	bool Denied = false;
	std::thread Other([&] {
		Denied = !Api.allowed(Api.ctx, "") && Api.emit(Api.ctx, "factory.signal", nullptr, 0) != 0 &&
			Api.on(Api.ctx, "factory.signal", Nested, &F) != 0;
	});
	Other.join();
	CHECK(Denied && F.m_Calls == 1);
	F.m_Provider.m_Loading = false;
	CHECK(Api.event(Api.ctx, "factory.late", "", "", "") != 0);
	F.m_Host.Remove(F.m_Client);
	F.m_Host.Remove(F.m_Provider);
}
}

int main()
{
	try
	{
		ObjectLifetime();
		StorageBudget();
		RegistrationAndThread();
		std::cout << "Registry tests passed\n";
		return 0;
	}
	catch(const std::exception &Error)
	{
		std::cerr << Error.what() << '\n';
		return 1;
	}
}
