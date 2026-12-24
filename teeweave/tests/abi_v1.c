// 固定 Windows x64 ABI 1.0 的真实偏移。大版本内的扩展只能追加在已有前缀之后。
#include <stddef.h>
#pragma pack(push, 1)
#include <teeweave/sdk.h>
struct ClientPacking
{
	char prefix;
	double value;
};
#pragma pack(pop)

#define OFFSET(type, field, n) _Static_assert(offsetof(type, field) == n, #type "." #field " ABI mismatch")
_Static_assert(TW_ABI_MAJOR == 1 && sizeof(void *) == 8, "expected Windows x64 ABI v1");
_Static_assert(TW_NIL == 0 && TW_BOOL == 1 && TW_NUMBER == 2 && TW_STRING == 3 &&
	TW_NUMBERS == 4 && TW_ERROR == 5 && TW_OBJECT == 6, "value tags changed");
OFFSET(struct ClientPacking, value, 1);
_Static_assert(sizeof(TwValue) == 32, "TwValue is passed by value");
OFFSET(TwValue, type, 0);
OFFSET(TwValue, number, 8);
OFFSET(TwValue, data, 16);
OFFSET(TwValue, size, 24);
OFFSET(TwCall, args, 0);
OFFSET(TwCall, count, 8);
OFFSET(TwCall, caller, 16);
OFFSET(TwCall, internal, 24);
OFFSET(TwDescriptor, size, 0);
OFFSET(TwDescriptor, name, 8);
OFFSET(TwDescriptor, signature, 16);
OFFSET(TwDescriptor, permission, 24);
OFFSET(TwDescriptor, doc, 32);
OFFSET(TwDescriptor, event, 40);
OFFSET(TwPlugin, size, 0);
OFFSET(TwPlugin, major, 4);
OFFSET(TwPlugin, min_minor, 8);
OFFSET(TwPlugin, id, 16);
OFFSET(TwPlugin, load, 24);
OFFSET(TwPlugin, unload, 32);
OFFSET(TwApi, size, 0);
OFFSET(TwApi, major, 4);
OFFSET(TwApi, minor, 8);
OFFSET(TwApi, ctx, 16);
OFFSET(TwApi, id, 24);
OFFSET(TwApi, build, 32);
OFFSET(TwApi, log, 40);
OFFSET(TwApi, on, 48);
OFFSET(TwApi, call, 56);
OFFSET(TwApi, provide, 64);
OFFSET(TwApi, event, 72);
OFFSET(TwApi, emit, 80);
OFFSET(TwApi, describe, 88);
OFFSET(TwApi, allowed, 96);
OFFSET(TwApi, runtime, 104);
OFFSET(TwApi, object_type, 112);
OFFSET(TwApi, object, 120);
OFFSET(TwApi, unwrap, 128);
OFFSET(TwApi, drop, 136);
