#ifndef TEEWEAVE_SDK_H
#define TEEWEAVE_SDK_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#ifdef __cplusplus
extern "C" {
#endif
#pragma pack(push, 8)
#define TW_ABI_MAJOR 1u
#define TW_ABI_MINOR 0u
#define TW_EXPORT __declspec(dllexport)

enum TwKind { TW_NIL, TW_BOOL, TW_NUMBER, TW_STRING, TW_NUMBERS, TW_ERROR, TW_OBJECT };
typedef struct TwValue
{
	uint32_t type;
	double number;
	const void *data;
	size_t size;
} TwValue;
static inline TwValue TwNil(void) { TwValue v = {TW_NIL, 0, NULL, 0}; return v; }
static inline TwValue TwNumber(double n) { TwValue v = {TW_NUMBER, n, NULL, 0}; return v; }
static inline TwValue TwBool(int b) { TwValue v = {TW_BOOL, b ? 1.0 : 0.0, NULL, 0}; return v; }
static inline TwValue TwText(const char *p, size_t n) { TwValue v = {TW_STRING, 0, p, n}; return v; }
static inline TwValue TwString(const char *s) { return TwText(s, strlen(s)); }
static inline TwValue TwNumbers(const double *p, size_t n) { TwValue v = {TW_NUMBERS, 0, p, n}; return v; }
static inline TwValue TwError(const char *s) { TwValue v = {TW_ERROR, 0, s, strlen(s)}; return v; }

// 参数只在回调内借用，返回的缓冲区由提供方保留至下一次调用。
typedef struct TwCall
{
	const TwValue *args;
	size_t count;
	const char *caller;
	void *internal;
} TwCall;
typedef TwValue (*TwFn)(void *user, const TwCall *call);
typedef struct TwApi TwApi;
typedef int (*TwLoad)(const TwApi *api, void **state);
typedef int (*TwCreateScript)(const TwApi *api, const char *source, size_t size, void **state);
typedef void (*TwUnload)(void *state);
typedef struct TwDescriptor
{
	uint32_t size;
	const char *name;
	const char *signature;
	const char *permission;
	const char *doc;
	int event; // 0 函数，1 事件，2 不透明对象类型。
} TwDescriptor;

// 同一 ABI 大版本只在表尾增加字段。所有注册仅限加载期，宿主调用仅限客户端主线程。
struct TwApi
{
	uint32_t size, major, minor;
	void *ctx;
	const char *id;
	const char *build;
	void (*log)(void *ctx, const char *text);
	int (*on)(void *ctx, const char *event, TwFn fn, void *user);
	TwValue (*call)(void *ctx, const char *name, const TwValue *args, size_t count);
	int (*provide)(void *ctx, const char *name, const char *signature, const char *permission, const char *doc, TwFn fn, void *user);
	int (*event)(void *ctx, const char *name, const char *signature, const char *permission, const char *doc);
	int (*emit)(void *ctx, const char *name, const TwValue *args, size_t count);
	const TwDescriptor *(*describe)(void *ctx, size_t index);
	int (*allowed)(void *ctx, const char *permission);
	int (*runtime)(void *ctx, const char *name, TwCreateScript create, TwUnload destroy);
	int (*object_type)(void *ctx, const char *name, const char *doc);
	TwValue (*object)(void *ctx, const char *type, void *payload, TwUnload release);
	void *(*unwrap)(void *ctx, TwValue object);
	int (*drop)(void *ctx, TwValue object);
};
typedef struct TwPlugin
{
	uint32_t size, major, min_minor;
	const char *id;
	TwLoad load;
	TwUnload unload;
} TwPlugin;
typedef const TwPlugin *(*TwQuery)(uint32_t major, uint32_t minor);
#ifdef TW_PLUGIN_BUILD
TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t major, uint32_t minor);
#endif
#pragma pack(pop)
#ifdef __cplusplus
}
#endif
#endif
