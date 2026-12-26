#include <core/bindings.h>

#include <stdexcept>
#include <vector>

namespace
{
using namespace tw;
void Check(bool Value)
{
	if(!Value)
		throw std::runtime_error("shortcut policy mismatch");
}

void RouteOnlyToTheOwner()
{
	CBindingMap Book;
	Book.Declare("one", "demo.flip", false);
	Check(Book.Declared("demo.flip") && !Book.Route("demo.flip"));
	Check(!Book.Declared("old.fire"));
	auto *pA = Book.Declare("two", "demo.flip", true);
	Check(pA && Book.Route("demo.flip") == pA);
	auto *pB = Book.Declare("three", "demo.flip", true);
	Check(pB && !Book.Route("demo.flip"));
	Check(Book.Find("two", "demo.flip") == pA && Book.Find("three", "demo.flip") == pB);
	Book.Restore("two", "demo.flip 6 0\n", 512, 32);
	Book.Restore("three", "demo.flip 7 0\n", 512, 32);
	Check(Book.Match({6, 0}) == pA && Book.Match({7, 0}) == pB);
	Book.Clear();
	Book.Declare("two", "demo.flip", false);
	Check(!Book.HasMappings() && !Book.Find("two", "demo.flip") && !Book.Route("demo.flip"));
	auto *pOnly = Book.Declare("three", "demo.flip", true);
	Check(Book.Route("demo.flip") == pOnly);
}

void RepeatedKeysAreNotDoublePresses()
{
	CShortcutStrokes Strokes;
	Check(Strokes.Command("qm.repeat", true));
	Check(!Strokes.Command("qm.repeat", true));
	Check(Strokes.Command("qm.repeat", false));
	Check(!Strokes.Command("qm.repeat", false));
	Check(Strokes.Command("qm.repeat", true));
	Strokes.Clear();
	Check(!Strokes.Command("qm.repeat", false));
	Check(Strokes.Command("qm.repeat", true));
}

void ReleaseAndFocus()
{
	CShortcutStrokes Strokes;
	Check(Strokes.Press({8, 2}, false));
	Check(!Strokes.Press({8, 2}, true));
	Check(!Strokes.Press({8, 0}, false));
	Check(Strokes.Press({9, 0}, false));
	std::vector<SShortcut> vReleased;
	const auto Release = [&](SShortcut Slot) { vReleased.push_back(Slot); };
	Strokes.Release(20, 2, Release);
	Check(vReleased.size() == 1 && vReleased[0] == SShortcut{8, 2});
	Check(Strokes.Held(8) && !Strokes.Press({8, 0}, true));
	Strokes.Release(8, 0, Release);
	Check(vReleased.size() == 1 && !Strokes.Held(8) && Strokes.Held(9));
	Strokes.Clear();
	Check(!Strokes.Held(9) && !Strokes.Press({9, 0}, true));
	Strokes.Release(9, 0, Release);
	Check(vReleased.size() == 1);
}

void RestoredConflictsStayInactive()
{
	CBindingMap Book;
	auto *pA = Book.Declare("one", "a", true);
	auto *pB = Book.Declare("two", "b", true);
	Book.Restore("one", "a 8 2\nunknown 12 0\n", 512, 32);
	Check(Book.Match({8, 2}) == pA && !Book.Match({8, 0}) && !Book.Match({12, 0}));
	Book.Restore("two", "b 8 2\n", 512, 32);
	Check(!Book.Match({8, 2}) && Book.Conflict(*pA) && Book.Conflict(*pB));
	Check(Book.Change(*pB, {}, "", [](const auto &, const auto &) { return true; }));
	Check(Book.Match({8, 2}) == pA && !Book.Conflict(*pA));
}

void InvalidStoredKeysAreIgnored()
{
	for(const auto *pData : {"a -1 0\n", "a 512 0\n", "a 41 0\n", "a 1 32\n", "a 5 1\n", "a 9 X\n", "a 6 4 fake\n", "a 6 2extra\n"})
	{
		CBindingMap Book;
		auto *pAction = Book.Declare("owner", "a", true);
		Book.Restore("owner", pData, 512, 32, 41);
		Check(!pAction->m_Slot.m_Key);
	}
}

void RestoringConsentRequiresTheSameCommand()
{
	CBindingMap Book;
	auto *pA = Book.Declare("one", "a", true);
	const std::string Consent(64, 'a');
	std::string Store;
	Check(Book.Change(*pA, {7, 4}, Consent, [&](const auto &, const auto &Value) {
		Store = Value;
		return true;
	}));
	CBindingMap Other;
	auto *pB = Other.Declare("one", "a", true);
	Other.Restore("one", Store, 512, 32);
	Check(pB->m_Slot == SShortcut{7, 4} && pB->Accepts(Consent));
	Check(!pB->Accepts(std::string(64, 'b')));
	Check(pB->Accepts(""));
}

void MigrationNeverTransfersOverrideApproval()
{
	const std::string Old = "gone 9 4\nnew 512 0\nkept 7 4 " + std::string(64, 'c') + "\n";
	Check(CBindingMap::Compatible(Old, {{"kept", "New title"}, {"new", "New"}}) == "kept 7 4\n");
	Check(CBindingMap::Compatible(Old, {{"new", "New"}}).empty());
	Check(CBindingMap::Compatible(Old, {}).empty());
}

void RebindingAfterConfirmationIsTransactional()
{
	CBindingMap Book;
	auto *pA = Book.Declare("one", "a", true);
	auto *pB = Book.Declare("two", "b", true);
	Book.Restore("one", "a 8 0\n", 512, 32);
	Book.Restore("two", "b 9 0\n", 512, 32);
	std::map<std::string, std::string> Stored;
	const auto Save = [&](const auto &Id, const auto &Contents) {
		Stored[Id] = Contents;
		return true;
	};
	Check(!Book.Change(*pB, {8, 0}, "", [&](const auto &Id, const auto &Contents) {
		return Id != "one" && Save(Id, Contents);
	}));
	Check(Stored["two"] == "b 9 0\n");
	Check(Book.Match({8, 0}) == pA && Book.Match({9, 0}) == pB);
	Check(Book.Change(*pB, {8, 0}, "", Save));
	Check(Stored["one"].empty() && Stored["two"] == "b 8 0\n");
	Check(Book.Match({8, 0}) == pB && !Book.Match({9, 0}));
}

void RebindingWithinOneModWritesOnce()
{
	CBindingMap Book;
	auto *pA = Book.Declare("owner", "a", true);
	auto *pB = Book.Declare("owner", "b", true);
	auto *pC = Book.Declare("owner", "c", true);
	const std::string Consent(64, 'b');
	Book.Restore("owner", "a 7 0 " + Consent + "\nb 9 0\nc 8 2\n", 512, 32);
	Check(Book.Other(*pB, {7, 0}) == pA);
	Check(!Book.Change(*pB, {7, 0}, "", [](const auto &, const auto &) { return false; }));
	Check(Book.Match({7, 0}) == pA && pA->Accepts(Consent) && Book.Match({9, 0}) == pB);
	int Writes = 0;
	Check(Book.Change(*pB, {7, 0}, "", [&](const auto &Id, const auto &Data) {
		++Writes;
		return Id == "owner" && Data == "b 7 0\nc 8 2\n";
	}));
	Check(Writes == 1 && !pA->m_Slot.m_Key && !pA->Accepts(Consent));
	Check(Book.Match({7, 0}) == pB && Book.Match({8, 2}) == pC);
}

void MultipleConflictsCannotSilentlyDisplaceSeveralPlayersKeys()
{
	CBindingMap Book;
	for(const auto *pId : {"owner", "other", "third"})
	{
		Book.Declare(pId, "move", true);
		Book.Restore(pId, "move 15 4\n", 512, 32);
	}
	auto *pAction = Book.Find("owner", "move");
	bool Written = false;
	Check(!Book.Change(*pAction, {15, 4}, "", [&](const auto &, const auto &) {
		Written = true;
		return true;
	}));
	Check(!Written && !Book.Match({15, 4}) && Book.Conflict(*pAction));
}
}

int main()
{
	RouteOnlyToTheOwner();
	RepeatedKeysAreNotDoublePresses();
	ReleaseAndFocus();
	RestoredConflictsStayInactive();
	InvalidStoredKeysAreIgnored();
	RestoringConsentRequiresTheSameCommand();
	MigrationNeverTransfersOverrideApproval();
	RebindingAfterConfirmationIsTransactional();
	RebindingWithinOneModWritesOnce();
	MultipleConflictsCannotSilentlyDisplaceSeveralPlayersKeys();
}
