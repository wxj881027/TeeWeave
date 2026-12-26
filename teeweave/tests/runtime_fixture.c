#define TW_PLUGIN_BUILD
#include <teeweave/sdk.h>

#include <stdlib.h>

// C 编译单元直接消费 ABI 1.0。测试语言只有一个数字字面量，其余行为通过公共接口接入。
typedef struct Program
{
	const TwApi *api;
	unsigned value;
} Program;

static TwValue Update(void *user, const TwCall *call)
{
	const Program *program = (const Program *)user;
	const TwValue delta = TwNumber(call->args[0].number + program->value);
	return program->api->call(program->api->ctx, "test.add", &delta, 1);
}

static int Create(const TwApi *api, const char *source, size_t size, void **state)
{
	unsigned value = 0;
	size_t i;
	int binding = 0;
	Program *program;
	*state = NULL;
	if(!api || !size || size > 4 || !api->allowed(api->ctx, "runtime.test.runtime"))
		return 1;
	// 测试语言还支持以零字节起始、后接 16 位小端数的二进制程序。
	if(size == 3 && source[0] == '\0')
		value = (unsigned char)source[1] | ((unsigned)(unsigned char)source[2] << 8);
	else
	{
		for(i = 0; i < size; ++i)
		{
			if(source[i] < '0' || source[i] > '9')
				return 1;
			value = value * 10 + (source[i] - '0');
		}
	}
	for(i = 0;; ++i)
	{
		const TwDescriptor *item = api->describe(api->ctx, i);
		if(!item)
			break;
		if(!item->event && !strcmp(item->name, "test.add") && !strcmp(item->signature, "number->nil"))
			binding = 1;
	}
	if(!binding)
		return 1;
	program = (Program *)malloc(sizeof(Program));
	if(!program)
		return 1;
	*state = program;
	program->api = api;
	program->value = value;
	return api->on(api->ctx, "update", Update, program);
}

static void Destroy(void *state)
{
	if(state)
	{
		const TwApi *api = ((Program *)state)->api;
		api->log(api->ctx, "program stopped");
		free(state);
	}
}

static int Load(const TwApi *api, void **state)
{
	*state = (void *)api;
	if(!api || api->size < offsetof(TwApi, runtime) + sizeof(api->runtime))
		return 1;
	return api->runtime(api->ctx, "test.runtime", Create, Destroy);
}

static void Unload(void *state)
{
	const TwApi *api = (const TwApi *)state;
	if(api)
		api->log(api->ctx, "runtime stopped");
}

TW_EXPORT const TwPlugin *TeeWeavePlugin(uint32_t major, uint32_t minor)
{
#ifdef TW_FUTURE_ABI
	static const TwPlugin plugin = {sizeof(TwPlugin), 1, 0xffff, "test.runtime", Load, Unload};
#else
	static const TwPlugin plugin = {sizeof(TwPlugin), 1, 0, "test.runtime", Load, Unload};
#endif
	(void)minor;
	return major == 1 ? &plugin : NULL;
}
