#include <teeweave/sdk.hpp>

namespace
{
struct CCounter
{
	double m_Value;
};

class CCounterMod
{
	teeweave::Host m_Host;
public:
	explicit CCounterMod(teeweave::Host Host) : m_Host(Host) {}
	bool Load()
	{
		return !m_Host->object_type(m_Host.Context(), "counter.value", "Counter instance. Invoke counter.close to release.") &&
			m_Host.Event("counter.changed", "number", "Updated total.") &&
			m_Host.Provide("counter.open", "number->counter.value", "Create a counter with an initial value.", Open, this) &&
			m_Host.Provide("counter.add", "counter.value,number->number", "Add a delta and notify subscribers.", Add, this) &&
			m_Host.Provide("counter.close", "counter.value->bool", "Invalidate a counter.", Close, this);
	}
	static TwValue Open(void *p, const TwCall *pCall)
	{
		return static_cast<CCounterMod *>(p)->m_Host.Make<CCounter>("counter.value", pCall->args[0].number);
	}
	static TwValue Add(void *p, const TwCall *pCall)
	{
		const auto Host = static_cast<CCounterMod *>(p)->m_Host;
		auto *pCounter = static_cast<CCounter *>(Host->unwrap(Host.Context(), pCall->args[0]));
		if(!pCounter)
			return TwError("expired counter");
		const auto Value = TwNumber(pCounter->m_Value += pCall->args[1].number);
		Host.Emit("counter.changed", {Value});
		return Value;
	}
	static TwValue Close(void *p, const TwCall *pCall)
	{
		auto Host = static_cast<CCounterMod *>(p)->m_Host;
		return TwBool(!Host->drop(Host.Context(), pCall->args[0]));
	}
};
}

extern "C" TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t Major, uint32_t)
{
	return teeweave::Plugin<CCounterMod>(Major, "counter");
}
