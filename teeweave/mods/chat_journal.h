#ifndef TEEWEAVE_MODS_CHAT_JOURNAL_H
#define TEEWEAVE_MODS_CHAT_JOURNAL_H

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <filesystem>
#include <mutex>
#include <string>
#include <thread>

namespace tw
{
// 只接收已经显示的聊天快照。脚本不能提供路径、作者或写入内容。
class CChatJournal
{
public:
	enum class EChannel
	{
		PUBLIC,
		TEAM,
		SENT,
		RECEIVED
	};
	struct SEntry
	{
		std::string m_Id, m_Digest;
		EChannel m_Channel;
		std::string m_Author, m_Text;
		int m_KeepDays;
		std::chrono::year_month_day m_Date;
		std::chrono::seconds m_SinceMidnight;
	};

	explicit CChatJournal(std::filesystem::path Root);
	~CChatJournal();
	bool Enqueue(SEntry Entry);
	void Stop();
	bool TakeError() { return m_Failed.load() && m_Failed.exchange(false); }

private:
	void Run();
	const std::filesystem::path m_Root;
	std::mutex m_Mutex;
	std::condition_variable m_Wakeup;
	std::deque<SEntry> m_Pending;
	std::thread m_Worker;
	std::atomic<bool> m_Failed{false};
	bool m_Stopping = false;
};
}

#endif
