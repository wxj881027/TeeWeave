/* (c) Magnus Auvinen. See licence.txt in the root of the distribution for more information. */
/* If you are missing that file, acquire a complete release at teeworlds.com.                */

#ifndef BASE_DBG_H
#define BASE_DBG_H

#include <array>
#include <functional>
#include <string_view>

// 可分发构建的断言保留源码相对位置，避免嵌入开发机的用户目录。
#define DBG_SOURCE_FILE ([]() { \
	static constexpr auto s_File = []() consteval { \
		constexpr std::string_view Path(__FILE__); \
		constexpr auto Src = Path.rfind("\\src\\") != Path.npos ? Path.rfind("\\src\\") : Path.rfind("/src/"); \
		constexpr auto Rel = Path.substr(Src == Path.npos ? Path.find_last_of("/\\") + 1 : Src + 1); \
		std::array<char, Rel.size() + 1> Result{}; \
		for(size_t i = 0; i < Rel.size(); ++i) \
			Result[i] = Rel[i]; \
		return Result; \
	}(); \
	return s_File.data(); \
}())

/**
 * Utilities for debugging.
 *
 * @defgroup Debug Debugging
 */

/**
 * Breaks into the debugger based on a test.
 *
 * @ingroup Debug
 *
 * @param test Result of the test.
 * @param fmt A printf styled format message that should be printed if the test fails.
 *
 * @remark Also works in release mode.
 *
 * @see dbg_break
 */
#define dbg_assert(test, fmt, ...) \
	do \
	{ \
		if(!(test)) [[unlikely]] \
		{ \
			dbg_assert_imp(DBG_SOURCE_FILE, __LINE__, fmt, ##__VA_ARGS__); \
		} \
	} while(false)

/**
 * Breaks into the debugger with a message.
 *
 * @ingroup Debug
 * @param fmt A printf styled format message that should be printed in case the
 * code is reached.
 *
 * @remark Also works in release mode.
 *
 * @see dbg_break
 */
#define dbg_assert_failed(fmt, ...) [[unlikely]] dbg_assert_imp(DBG_SOURCE_FILE, __LINE__, fmt, ##__VA_ARGS__)

/**
 * Use the @link dbg_assert @endlink function instead!
 *
 * This is also used from Rust, if you modify the signature, also look into
 * src/base/dbg.rs.
 *
 * @ingroup Debug
 *
 * @see dbg_assert
 */
extern "C" [[gnu::format(printf, 3, 4)]] [[noreturn]] void
dbg_assert_imp(const char *filename, int line, const char *fmt, ...);

/**
 * Checks whether the program is currently shutting down due to a failed
 * assert.
 *
 * @ingroup Debug
 *
 * @return indication whether the program is currently shutting down due to a
 * failed assert.
 *
 * @see dbg_assert
 */
bool dbg_assert_has_failed();

/**
 * Breaks into the debugger.
 *
 * @ingroup Debug
 *
 * @remark Also works in release mode.
 *
 * @see dbg_assert
 */
[[noreturn]] void dbg_break();

/**
 * Callback function type for @link dbg_assert_set_handler @endlink.
 *
 * @ingroup Debug
 *
 * @param message The message that a @link dbg_assert @endlink is failing with.
 *
 * @see dbg_assert_set_handler
 */
typedef std::function<void(const char *message)> DBG_ASSERT_HANDLER;

/**
 * Sets a callback function that will be invoked before breaking into the
 * debugger in @link dbg_assert @endlink.
 *
 * @ingroup Debug
 *
 * @remark Also works in release mode.
 *
 * @see dbg_assert
 */
void dbg_assert_set_handler(DBG_ASSERT_HANDLER handler);

/**
 * Prints a debug message.
 *
 * @ingroup Debug
 *
 * @param sys A string that describes what system the message belongs to.
 * @param fmt A printf styled format string.
 *
 * @remark Also works in release mode.
 *
 * @deprecated Use `log_*` functions with appropriate severity instead.
 */
[[gnu::format(printf, 2, 3)]] void dbg_msg(const char *sys, const char *fmt, ...);

#endif
