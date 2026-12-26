#include <mods/chat_journal.h>
#include <mods/files.h>

#include <chrono>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace
{
using namespace std::chrono;
using TLog = tw::CChatJournal;
using TPath = std::filesystem::path;

void Check(bool Passed, int Line)
{
	if(!Passed)
		throw std::runtime_error("chat journal check failed at line " + std::to_string(Line));
}
#define CHECK(Expr) Check((Expr), __LINE__)

TLog::SEntry Line(year_month_day Day)
{
	return {"test.log", std::string(64, 'a'), TLog::EChannel::TEAM, "Willow\r\n", "你好\n测试", 3, Day, 1h + 12min + 15s};
}

std::string Read(const TPath &File)
{
	// 验证时也要能看到硬链接指向的文件，因此不复用会拒绝它的生产读取函数。
	std::ifstream Input(File, std::ios::binary);
	CHECK(Input.is_open());
	return {std::istreambuf_iterator<char>(Input), std::istreambuf_iterator<char>()};
}

void WriteAndExpire(const TPath &Root, const TPath &Dir)
{
	{
		TLog Log(Root);
		CHECK(Log.Enqueue(Line(2024y / February / 27)));
		CHECK(Log.Enqueue(Line(2024y / February / 28)));
		CHECK(Log.Enqueue(Line(2024y / February / 29)));
		CHECK(Log.Enqueue(Line(2024y / February / 29)));
		Log.Stop();
		CHECK(!Log.TakeError());
		CHECK(!Log.Enqueue(Line(2024y / February / 29)));
	}
	const std::string Row = "[01:12:15] [team] Willow  : 你好 测试\r\n";
	CHECK(Read(Dir / "2024-02-29.log") == "TeeWeave chat v1\r\n" + Row + Row);
	CHECK(std::filesystem::exists(Dir / "2024-02-27.log"));
	std::ofstream(Dir / "2023-01-01.log") << "foreign";
	std::ofstream(Dir / "notes.log") << "notes";
	{
		TLog Log(Root);
		auto Msg = Line(2024y / March / 1);
		Msg.m_Digest[0] = 'b';
		CHECK(Log.Enqueue(Msg));
	}
	CHECK(std::filesystem::exists(Dir / "2024-02-27.log"));
	{
		TLog Log(Root);
		CHECK(Log.Enqueue(Line(2024y / March / 1)));
	}
	CHECK(!std::filesystem::exists(Dir / "2024-02-27.log"));
	CHECK(std::filesystem::exists(Dir / "2024-02-28.log"));
	CHECK(Read(Dir / "2023-01-01.log") == "foreign" && Read(Dir / "notes.log") == "notes");
}

void RefuseUnsafePaths(const TPath &Root, const TPath &Dir)
{
	TLog Log(Root);
	auto Msg = Line(2024y / March / 2);
	Msg.m_Id = "../wrong";
	CHECK(!Log.Enqueue(Msg));
	Msg = Line(2024y / March / 2);
	Msg.m_Digest[0] = '/';
	CHECK(!Log.Enqueue(Msg));
	CHECK(!Log.Enqueue(Line(2024y / February / 30)));
	std::ofstream(Root / "other.log", std::ios::binary) << "TeeWeave chat v1\r\n";
	std::filesystem::create_hard_link(Root / "other.log", Dir / "2024-03-02.log");
	CHECK(Log.Enqueue(Line(2024y / March / 2)));
	CHECK(Log.Enqueue(Line(2023y / January / 1)));
	Log.Stop();
	CHECK(Log.TakeError() && !Log.TakeError());
	CHECK(Read(Root / "other.log") == "TeeWeave chat v1\r\n");
	CHECK(Read(Dir / "2023-01-01.log") == "foreign");
}
}

int main()
try
{
	const auto Root = std::filesystem::current_path() / "tmp" / "tests" / ("chat-" + std::to_string(GetCurrentProcessId()) + "-" + std::to_string(GetTickCount64()));
	CHECK(std::filesystem::create_directories(Root));
	const auto Dir = Root / "chat-logs" / ("mod-test.log-" + std::string(64, 'a'));
	WriteAndExpire(Root, Dir);
	RefuseUnsafePaths(Root, Dir);
	return 0;
}
catch(const std::exception &Ex)
{
	std::cerr << Ex.what() << '\n';
	return 1;
}
