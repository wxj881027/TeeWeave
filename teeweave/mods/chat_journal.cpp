#include "chat_journal.h"
#include "files.h"

#include <algorithm>
#include <cstdio>
#include <map>
#include <utility>

namespace tw
{
namespace
{
using namespace std::chrono;
using namespace files;

constexpr size_t MAX_BYTES = 4 * 1024 * 1024;
constexpr std::string_view MAGIC = "TeeWeave chat v1\r\n";

std::string Date(year_month_day Day)
{
	char aBuffer[32];
	std::snprintf(aBuffer, sizeof(aBuffer), "%04d-%02u-%02u", int(Day.year()), unsigned(Day.month()), unsigned(Day.day()));
	return aBuffer;
}

THandle Pin(const TPath &Path, bool Create)
{
	if(Create && !CreateDirectoryW(Path.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS)
		return {};
	HANDLE H = CreateFileW(Path.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING,
		FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, nullptr);
	if(H == INVALID_HANDLE_VALUE)
		return {};
	THandle Handle(H);
	BY_HANDLE_FILE_INFORMATION Info{};
	if(!GetFileInformationByHandle(H, &Info) || !(Info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || (Info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT))
		return {};
	return Handle;
}

// 已存在的文件必须是本功能创建的普通文件。附加和清理使用同一只已验证句柄。
THandle Log(const TPath &Path, bool Remove, size_t Extra)
{
	const DWORD Access = GENERIC_READ | (Remove ? DELETE : FILE_APPEND_DATA);
	HANDLE H = CreateFileW(Path.c_str(), Access, FILE_SHARE_READ, nullptr, Remove ? OPEN_EXISTING : OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
	const bool Existing = Remove || GetLastError() == ERROR_ALREADY_EXISTS;
	if(H == INVALID_HANDLE_VALUE)
		return {};
	THandle Handle(H);
	BY_HANDLE_FILE_INFORMATION Info{};
	if(GetFileType(H) != FILE_TYPE_DISK || !GetFileInformationByHandle(H, &Info) ||
		(Info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) || Info.nNumberOfLinks != 1 ||
		Info.nFileSizeHigh != 0 || Info.nFileSizeLow + Extra > MAX_BYTES)
		return {};
	DWORD Size = 0;
	if(Existing)
	{
		char aHeader[MAGIC.size()];
		if(!ReadFile(H, aHeader, sizeof(aHeader), &Size, nullptr) || Size != MAGIC.size() || std::string_view(aHeader, Size) != MAGIC)
			return {};
	}
	else if(!WriteFile(H, MAGIC.data(), DWORD(MAGIC.size()), &Size, nullptr) || Size != MAGIC.size())
		return {};
	return Handle;
}

void Expire(const TPath &Dir, year_month_day Today, int KeepDays)
{
	const auto Oldest = Date(year_month_day{sys_days(Today) - days(KeepDays - 1)});
	for(const auto &Entry : std::filesystem::directory_iterator(Dir))
	{
		const auto Name = Entry.path().filename().wstring();
		if(Name.size() != 14 || Name[4] != L'-' || Name[7] != L'-' || !Name.ends_with(L".log"))
			continue;
		const std::wstring_view Prefix(Name.data(), 10);
		if(Prefix.find_first_not_of(L"0123456789-") != std::wstring_view::npos)
			continue;
		std::string Day;
		for(wchar_t Ch : Prefix)
			Day.push_back(static_cast<char>(Ch));
		if(Day >= Oldest)
			continue;
		const auto Pair = [&](size_t At) { return (Day[At] - '0') * 10 + Day[At + 1] - '0'; };
		const auto Parsed = year(Pair(0) * 100 + Pair(2)) / month(unsigned(Pair(5))) / day(unsigned(Pair(8)));
		if(!Parsed.ok() || Day != Date(Parsed))
			continue;
		auto File = Log(Entry.path(), true, 0);
		if(!File)
			continue;
		FILE_DISPOSITION_INFO Disposition{TRUE};
		SetFileInformationByHandle(File.get(), FileDispositionInfo, &Disposition, sizeof(Disposition));
	}
}

void Sanitize(std::string &Text)
{
	for(char &Ch : Text)
		if(static_cast<unsigned char>(Ch) < 32 || Ch == 127)
			Ch = ' ';
}

bool Append(const TPath &Root, CChatJournal::SEntry &Entry, std::map<std::string, year_month_day> &Cleaned)
{
	auto Base = Pin(Root, false);
	if(!Base)
		return false;
	const auto Parent = Root / "chat-logs";
	auto Logs = Pin(Parent, true);
	if(!Logs)
		return false;
	const std::string Subdir = "mod-" + Entry.m_Id + "-" + Entry.m_Digest;
	const auto Dir = Parent / Subdir;
	auto Keep = Pin(Dir, true);
	if(!Keep)
		return false;
	const std::string Day = Date(Entry.m_Date);
	constexpr const char *apChannels[]{"public", "team", "whisper to", "whisper from"};
	const auto Time = Entry.m_SinceMidnight.count();
	char aStamp[48];
	std::snprintf(aStamp, sizeof(aStamp), "[%02d:%02d:%02d] [%s] ", int(Time / 3600), int(Time / 60 % 60), int(Time % 60), apChannels[int(Entry.m_Channel)]);
	Sanitize(Entry.m_Author);
	Sanitize(Entry.m_Text);
	const auto Line = aStamp + Entry.m_Author + ": " + Entry.m_Text + "\r\n";
	auto File = Log(Dir / (Day + ".log"), false, Line.size());
	DWORD Written = 0;
	if(!File || !WriteFile(File.get(), Line.data(), DWORD(Line.size()), &Written, nullptr) || Written != Line.size())
		return false;
	if(Entry.m_KeepDays && Cleaned[Subdir] != Entry.m_Date)
	{
		Expire(Dir, Entry.m_Date, Entry.m_KeepDays);
		if(Cleaned.size() > 512)
			Cleaned.clear();
		Cleaned[Subdir] = Entry.m_Date;
	}
	return true;
}
}

CChatJournal::CChatJournal(std::filesystem::path Root) :
	m_Root(std::move(Root))
{
}

CChatJournal::~CChatJournal()
{
	Stop();
}

bool CChatJournal::Enqueue(SEntry Entry)
{
	if(!m_Root.is_absolute() || Entry.m_Id.empty() || Entry.m_Id.size() > 96 ||
		Entry.m_Id.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789.-_") != std::string::npos ||
		Entry.m_Digest.size() != 64 || Entry.m_Digest.find_first_not_of("0123456789abcdef") != std::string::npos ||
		!Entry.m_Date.ok() || int(Entry.m_Date.year()) < 1970 || int(Entry.m_Date.year()) > 9999 ||
		Entry.m_SinceMidnight < seconds::zero() || Entry.m_SinceMidnight >= days(1) || int(Entry.m_Channel) < 0 || int(Entry.m_Channel) > 3 ||
		Entry.m_KeepDays < 0 || Entry.m_KeepDays > 3650 || Entry.m_Text.empty() || Entry.m_Text.size() > 4096 || Entry.m_Author.size() > 128)
		return false;
	try
	{
		std::lock_guard Guard(m_Mutex);
		if(m_Stopping || m_Pending.size() >= 256)
			return false;
		if(!m_Worker.joinable())
			m_Worker = std::thread(&CChatJournal::Run, this);
		m_Pending.push_back(std::move(Entry));
		m_Wakeup.notify_one();
		return true;
	}
	catch(...)
	{
		m_Failed = true;
		return false;
	}
}

void CChatJournal::Stop()
{
	{
		std::lock_guard Guard(m_Mutex);
		m_Stopping = true;
	}
	m_Wakeup.notify_one();
	if(m_Worker.joinable())
		m_Worker.join();
}

void CChatJournal::Run()
{
	std::map<std::string, year_month_day> Cleaned;
	for(;;)
	{
		SEntry Entry;
		{
			std::unique_lock Lock(m_Mutex);
			m_Wakeup.wait(Lock, [this] { return m_Stopping || !m_Pending.empty(); });
			if(m_Pending.empty())
				return;
			Entry = std::move(m_Pending.front());
			m_Pending.pop_front();
		}
		try
		{
			if(!Append(m_Root, Entry, Cleaned))
				m_Failed = true;
		}
		catch(...)
		{
			m_Failed = true;
		}
	}
}
}
