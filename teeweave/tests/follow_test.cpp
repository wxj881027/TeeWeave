#include <game/follow.h>

#include <stdexcept>

namespace
{
void Check(bool Value)
{
	if(!Value)
		throw std::runtime_error("follow policy mismatch");
}

void NameAndClan()
{
	const tw::SFollowTarget Anyone{"foo", ""};
	const tw::SFollowTarget WithClan{"foo", "bar"};
	Check(Anyone.Matches("foo", "other"));
	Check(!Anyone.Matches("food", ""));
	Check(!Anyone.Matches("FOO", ""));
	Check(!WithClan.Matches("foo", "baz"));
	Check(WithClan.Matches("foo", "bar"));
}

void UnavailableAndAmbiguous()
{
	using namespace tw;
	CFollowSearch Results;
	Check(Results.Result().m_State == EFollow::WAITING);
	Results.Add(false, false, false, "A");
	Check(Results.Result().m_State == EFollow::READY);
	Results.Add(false, true, true, "B");
	Check(Results.Result().m_State == EFollow::AMBIGUOUS && Results.Result().m_Address.empty());
	Results.Add(false, false, false, "C");
	Check(Results.Result().m_State == EFollow::AMBIGUOUS);
	CFollowSearch Together, Full, Password, Invalid;
	Together.Add(true, false, false, "A");
	Full.Add(false, true, false, "B");
	Password.Add(false, false, true, "C");
	Invalid.Add(false, false, false, "");
	Check(Together.Result().m_State == EFollow::TOGETHER);
	Check(Full.Result().m_State == EFollow::FULL);
	Check(Password.Result().m_State == EFollow::LOCKED);
	Check(Invalid.Result().m_State == EFollow::WAITING);
}

void SwitchOnlyOnce()
{
	using namespace tw;
	CFollowSession Session;
	Session.Observe({EFollow::READY, "A"}, 10.);
	Check(Session.Age(13.) == 3.);
	Session.Observe({EFollow::READY, "A"}, 17.);
	Check(Session.Age(18.) == 8.);
	Session.Observe({EFollow::READY, "B"}, 19.);
	Check(Session.Age(20.) == 1.);
	Check(Session.Take(20., false, true).empty());
	Check(Session.Take(20., true, false).empty());
	Check(Session.Take(20., true, true) == "B");
	Check(Session.Take(20., true, true).empty());
}

void StaleAndCancelled()
{
	using namespace tw;
	CFollowSession Session;
	Session.Observe({EFollow::READY, "A"}, 1.);
	Check(Session.Take(13., true, true).empty());
	Session.Observe({EFollow::READY, "A"}, 15.);
	Check(Session.Age(16.) == 1.);
	Session.Observe({EFollow::TOGETHER, {}}, 17.);
	Check(Session.Take(17., true, true).empty());
	Session.Observe({EFollow::READY, "B"}, 20.);
	Session.Observe({}, 21.);
	Check(Session.Take(21., true, true).empty());
}
}

int main()
{
	NameAndClan();
	UnavailableAndAmbiguous();
	SwitchOnlyOnce();
	StaleAndCancelled();
}
