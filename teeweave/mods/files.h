#ifndef TEEWEAVE_MODS_FILES_H
#define TEEWEAVE_MODS_FILES_H

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <bcrypt.h>

#include <array>
#include <filesystem>
#include <map>
#include <memory>
#include <string>
#include <string_view>

namespace tw::files
{
using TPath = std::filesystem::path;

struct SCloser
{
	void operator()(HANDLE File) const { CloseHandle(File); }
};
using THandle = std::unique_ptr<void, SCloser>;

inline bool Directory(const TPath &Dir)
{
	const DWORD Attr = GetFileAttributesW(Dir.c_str());
	return Attr != INVALID_FILE_ATTRIBUTES && (Attr & FILE_ATTRIBUTE_DIRECTORY) && !(Attr & FILE_ATTRIBUTE_REPARSE_POINT);
}

// 拒绝重解析点、设备、硬链接和过大的输入。加载 DLL 时一直持有该只读句柄。
inline THandle Open(const TPath &Path)
{
	const HANDLE File = CreateFileW(Path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
		FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
	if(File == INVALID_HANDLE_VALUE)
		return {};
	THandle Guard(File);
	BY_HANDLE_FILE_INFORMATION Info{};
	if(GetFileType(File) != FILE_TYPE_DISK || !GetFileInformationByHandle(File, &Info) ||
		(Info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) || Info.nNumberOfLinks != 1)
		return {};
	return Guard;
}

inline bool Read(const TPath &Path, size_t Limit, std::string &Data)
{
	auto File = Open(Path);
	LARGE_INTEGER Size{};
	if(!File || !GetFileSizeEx(File.get(), &Size) || Size.QuadPart < 0 || static_cast<uint64_t>(Size.QuadPart) > Limit)
		return false;
	Data.resize(static_cast<size_t>(Size.QuadPart));
	DWORD Got = 0;
	return Data.empty() || (ReadFile(File.get(), Data.data(), static_cast<DWORD>(Data.size()), &Got, nullptr) && Got == Data.size());
}

inline std::string Hex(std::string_view Data)
{
	constexpr char aHex[] = "0123456789abcdef";
	std::string Result;
	Result.reserve(Data.size() * 2);
	for(const unsigned char C : Data)
	{
		Result.push_back(aHex[C >> 4]);
		Result.push_back(aHex[C & 15]);
	}
	return Result;
}

inline std::string Sha256(std::string_view Data, HANDLE File = nullptr)
{
	BCRYPT_ALG_HANDLE Alg = nullptr;
	if(BCryptOpenAlgorithmProvider(&Alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) < 0)
		return {};
	BCRYPT_HASH_HANDLE Hash = nullptr;
	const bool Created = BCryptCreateHash(Alg, &Hash, nullptr, 0, nullptr, 0, 0) >= 0;
	bool Ok = Created;
	if(Ok && File)
	{
		// 流式计算 DLL 摘要，不按文件长度在进程内分配等量空间。
		std::array<UCHAR, 32 * 1024> aChunk;
		uint64_t Total = 0;
		while(Ok)
		{
			DWORD Got = 0;
			Ok = ReadFile(File, aChunk.data(), static_cast<DWORD>(aChunk.size()), &Got, nullptr) != 0;
			if(!Ok || !Got)
				break;
			Total += Got;
			Ok = Total <= 256 * 1024 * 1024 && BCryptHashData(Hash, aChunk.data(), Got, 0) >= 0;
		}
		Ok = Ok && Total != 0;
	}
	else if(Ok && !Data.empty())
		Ok = BCryptHashData(Hash, reinterpret_cast<PUCHAR>(const_cast<char *>(Data.data())), static_cast<ULONG>(Data.size()), 0) >= 0;
	std::array<UCHAR, 32> aDigest;
	Ok = Ok && BCryptFinishHash(Hash, aDigest.data(), static_cast<ULONG>(aDigest.size()), 0) >= 0;
	if(Created)
		BCryptDestroyHash(Hash);
	BCryptCloseAlgorithmProvider(Alg, 0);
	return Ok ? Hex({reinterpret_cast<const char *>(aDigest.data()), aDigest.size()}) : std::string{};
}

// 先写入同一目录下新建的临时文件，失败时旧策略和存储仍保持原样。
inline bool Replace(const TPath &Path, std::string_view Data)
{
	if(!Directory(Path.parent_path()))
		return false;
	const TPath Temp = Path.wstring() + L"." + std::to_wstring(GetCurrentProcessId()) + L".tmp";
	const HANDLE File = CreateFileW(Temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
	if(File == INVALID_HANDLE_VALUE)
		return false;
	DWORD Written = 0;
	const bool Ok = Data.empty() || (WriteFile(File, Data.data(), static_cast<DWORD>(Data.size()), &Written, nullptr) && Written == Data.size());
	CloseHandle(File);
	if(Ok && MoveFileExW(Temp.c_str(), Path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
		return true;
	DeleteFileW(Temp.c_str());
	return false;
}
}
#endif
