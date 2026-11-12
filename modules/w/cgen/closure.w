// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w.ast
$import w.types

// C implementations/code for closures over captured values.
// A closure is a C fn + heap copies of captured values (aka. "env")
// The function pointer is a thunk in an executable block. The thunk loads the env into an unused/scratch register
// and then jump to the C function that reads the  "env" block back with `__w_closure_data()`.
//
// The blocks are `W_CLOSURE_BLOCK` bytes of thunks followed by bytes of data.
// "env" and thunk function at offset `n` are at `n + W_CLOSURE_BLOCK`.
//
// Scratch registers are:
// `xmm15` (amd64)
// `xmm5` (amd64 Windows)
// `xmm7` (i386)
// `d31` (arm64)
// `s14` (arm32, so closures is limited to 14 `f32` or 7 `f64` params)

c_closure_new_fn :: '__w_closure_new'
c_closure_env_var :: '__w_env'
c_closure_env_prefix :: '__w_env_' // C struct of captured values

// c_closure_prologue_c is the C header part of the closure runtime.
c_closure_prologue_c :: '#if defined(__EMSCRIPTEN__)
#error "W: capturing closures are not supported on Emscripten"
#endif
#include <stdatomic.h>
#if defined(_WIN32)
#include <windows.h>
#else
#include <sys/mman.h>
#endif
#if defined(__arm__)
#define W_CLOSURE_BLOCK 4096
#else
#define W_CLOSURE_BLOCK 65536
#endif
#define W_CLOSURE_SLOT 32
#define __w_closure_data() (((void* (*)(void))__w_closure_get_data_code)())'

// c_closure_globals_c is the state of the closure runtime (no initializers, see `c_globals`).
c_closure_globals_c :: 'void* __w_closure_get_data_code; // machine code returning the env of the running closure
uint8_t* __w_closure_block; // block for new thunks
int32_t __w_closure_next; // next free thunk of `__w_closure_block`
uint8_t** __w_closure_blocks; // all blocks
int32_t __w_closure_blocks_len;
uint8_t* __w_closure_freed_first; // freed thunks (oldest first)
uint8_t* __w_closure_freed_last;
atomic_int __w_closure_lock;'

c_closure_protos_c :: 'uint8_t* __w_closure_block_new(void);
void* __w_closure_new(void* fn, const void* env, size_t env_size);
void __w_closure_free(void* f);
void __w_closure_freed(void);'

// c_closure_fns_c are fns of the closure runtime.
c_closure_fns_c :: 'uint8_t* __w_closure_block_new(void) {
#if defined(__x86_64__) || defined(_M_X64)
#if defined(_WIN32)
	// `endbr64`, `movq xmm5, [rip + data]`, `jmp [rip + fn]` and `endbr64`, `movq rax, xmm5`, `ret`
	static const uint8_t thunk[] = { 0xF3, 0x0F, 0x1E, 0xFA, 0xF3, 0x0F, 0x7E, 0x2D, 0, 0, 0, 0, 0xFF, 0x25, 0, 0, 0, 0 };
	static const uint8_t get_data[] = { 0xF3, 0x0F, 0x1E, 0xFA, 0x66, 0x48, 0x0F, 0x7E, 0xE8, 0xC3 };
	enum { data_at = 8, fn_at = 14 };
#else
	// `endbr64`, `movq xmm15, [rip + data]`, `jmp [rip + fn]` and `endbr64`, `movq rax, xmm15`, `ret`
	static const uint8_t thunk[] = { 0xF3, 0x0F, 0x1E, 0xFA, 0xF3, 0x44, 0x0F, 0x7E, 0x3D, 0, 0, 0, 0, 0xFF, 0x25, 0, 0, 0, 0 };
	static const uint8_t get_data[] = { 0xF3, 0x0F, 0x1E, 0xFA, 0x66, 0x4C, 0x0F, 0x7E, 0xF8, 0xC3 };
	enum { data_at = 9, fn_at = 15 };
#endif
#elif defined(__i386__) || defined(_M_IX86)
	// `endbr32`, `movd xmm7, [data]`, `jmp [fn]` and `endbr32`, `movd eax, xmm7`, `ret`
	static const uint8_t thunk[] = { 0xF3, 0x0F, 0x1E, 0xFB, 0x66, 0x0F, 0x6E, 0x3D, 0, 0, 0, 0, 0xFF, 0x25, 0, 0, 0, 0 };
	static const uint8_t get_data[] = { 0xF3, 0x0F, 0x1E, 0xFB, 0x66, 0x0F, 0x7E, 0xF8, 0xC3 };
	enum { data_at = 8, fn_at = 14 };
#elif defined(__aarch64__) || defined(_M_ARM64)
	// `ldr d31, data`, `ldr x16, fn`, `br x16` and `fmov x0, d31`, `ret`
	static const uint32_t thunk[] = { 0x5C000000 | ((W_CLOSURE_BLOCK / 4) << 5) | 31, 0x58000000 | (((W_CLOSURE_BLOCK + 4) / 4) << 5) | 16, 0xD61F0200 };
	static const uint32_t get_data[] = { 0x9E6603E0, 0xD65F03C0 };
#elif defined(__arm__) && !defined(_WIN32)
	// A32 `ldr ip, data`, `vmov s14, ip`, `ldr pc, fn` and `vmov r0, s14`, `bx lr`
	static const uint32_t thunk[] = { 0xE59FC000 | (W_CLOSURE_BLOCK - 8), 0xEE07CA10, 0xE59FF000 | (W_CLOSURE_BLOCK - 12) };
	static const uint32_t get_data[] = { 0xEE170A10, 0xE12FFF1E };
#else
#error "W: capturing closures are not supported on this architecture"
#endif
#if defined(_WIN32)
	uint8_t* p = (uint8_t*)VirtualAlloc(NULL, 2 * W_CLOSURE_BLOCK, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
#else
	uint8_t* p = (uint8_t*)mmap(NULL, 2 * W_CLOSURE_BLOCK, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (p == (uint8_t*)MAP_FAILED) {
		p = NULL;
	}
#endif
	if (p == NULL) {
		fprintf(stderr, "--- W panic ---\\nout of memory for closures\\n");
		exit(1);
	}
	memcpy(p, get_data, sizeof(get_data));
	for (int32_t i = 1; i < W_CLOSURE_BLOCK / W_CLOSURE_SLOT; i++) {
		uint8_t* t = p + i * W_CLOSURE_SLOT;
		memcpy(t, thunk, sizeof(thunk));
#if defined(__x86_64__) || defined(_M_X64)
		int32_t d = W_CLOSURE_BLOCK - (data_at + 4);
		int32_t f = W_CLOSURE_BLOCK + 8 - (fn_at + 4);
		memcpy(t + data_at, &d, 4);
		memcpy(t + fn_at, &f, 4);
#elif defined(__i386__) || defined(_M_IX86)
		uint32_t d = (uint32_t)(uintptr_t)(t + W_CLOSURE_BLOCK);
		uint32_t f = d + 4;
		memcpy(t + data_at, &d, 4);
		memcpy(t + fn_at, &f, 4);
#endif
	}
#if defined(_WIN32)
	DWORD old;
	if (!VirtualProtect(p, W_CLOSURE_BLOCK, PAGE_EXECUTE_READ, &old)) {
		p = NULL;
	} else {
		FlushInstructionCache(GetCurrentProcess(), p, W_CLOSURE_BLOCK);
	}
#else
	if (mprotect(p, W_CLOSURE_BLOCK, PROT_READ | PROT_EXEC) != 0) {
		p = NULL;
	} else {
#if defined(__TINYC__) && defined(__arm__)
		extern long syscall(long, ...);
		syscall(0xf0002, p, p + W_CLOSURE_BLOCK, 0); // `cacheflush`
#elif defined(__TINYC__) && defined(__aarch64__)
		extern void __clear_cache(void*, void*);
		__clear_cache(p, p + W_CLOSURE_BLOCK);
#elif defined(__arm__) || defined(__aarch64__)
		__builtin___clear_cache((char*)p, (char*)p + W_CLOSURE_BLOCK);
#endif
	}
#endif
	if (p == NULL) {
		fprintf(stderr, "--- W panic ---\\ncan not make the code of closures executable\\n");
		exit(1);
	}
	if (__w_closure_get_data_code == NULL) {
		__w_closure_get_data_code = p;
	}
	return p;
}
void* __w_closure_new(void* fn, const void* env, size_t env_size) {
	void* data = malloc(env_size);
	if (data == NULL) {
		fprintf(stderr, "--- W panic ---\\nout of memory for closures\\n");
		exit(1);
	}
	memcpy(data, env, env_size);
	while (atomic_exchange_explicit(&__w_closure_lock, 1, memory_order_acquire)) {
	}
	uint8_t* thunk;
	if (__w_closure_block != NULL && __w_closure_next < W_CLOSURE_BLOCK / W_CLOSURE_SLOT) {
		thunk = __w_closure_block + __w_closure_next * W_CLOSURE_SLOT;
		__w_closure_next++;
	} else if (__w_closure_freed_first != NULL) {
		// a freed thunk is reused when a block is full, so a call of a freed closure most likely panics
		thunk = __w_closure_freed_first;
		__w_closure_freed_first = ((uint8_t**)(thunk + W_CLOSURE_BLOCK))[2];
		if (__w_closure_freed_first == NULL) {
			__w_closure_freed_last = NULL;
		}
	} else {
		uint8_t** blocks = (uint8_t**)realloc(__w_closure_blocks, (__w_closure_blocks_len + 1) * sizeof(uint8_t*));
		if (blocks == NULL) {
			fprintf(stderr, "--- W panic ---\\nout of memory for closures\\n");
			exit(1);
		}
		__w_closure_block = __w_closure_block_new();
		__w_closure_blocks = blocks;
		__w_closure_blocks[__w_closure_blocks_len++] = __w_closure_block;
		__w_closure_next = 2;
		thunk = __w_closure_block + W_CLOSURE_SLOT;
	}
	void** slot = (void**)(thunk + W_CLOSURE_BLOCK);
	slot[0] = data;
	slot[1] = fn;
	slot[2] = NULL;
	atomic_store_explicit(&__w_closure_lock, 0, memory_order_release);
	return thunk;
}
void __w_closure_free(void* f) {
	uint8_t* thunk = (uint8_t*)f;
	void* env = NULL;
	while (atomic_exchange_explicit(&__w_closure_lock, 1, memory_order_acquire)) {
	}
	for (int32_t i = 0; i < __w_closure_blocks_len; i++) {
		uint8_t* block = __w_closure_blocks[i];
		if (thunk <= block || thunk >= block + W_CLOSURE_BLOCK || (thunk - block) % W_CLOSURE_SLOT != 0) {
			continue;
		}
		void** slot = (void**)(thunk + W_CLOSURE_BLOCK);
		if (slot[1] == (void*)__w_closure_freed) {
			atomic_store_explicit(&__w_closure_lock, 0, memory_order_release);
			fprintf(stderr, "--- W panic ---\\nclosure freed twice\\n");
			exit(1);
		}
		env = slot[0];
		slot[0] = NULL;
		slot[1] = (void*)__w_closure_freed;
		slot[2] = NULL;
		if (__w_closure_freed_last != NULL) {
			((uint8_t**)(__w_closure_freed_last + W_CLOSURE_BLOCK))[2] = thunk;
		} else {
			__w_closure_freed_first = thunk;
		}
		__w_closure_freed_last = thunk;
		break;
	}
	atomic_store_explicit(&__w_closure_lock, 0, memory_order_release);
	free(env);
}
void __w_closure_freed(void) {
	fprintf(stderr, "--- W panic ---\\nclosure called after it was freed\\n");
	exit(1);
}'

fn (g &Gen) emit_closure_runtime() {
	g.globals.writeln(c_closure_globals_c)
	g.protos.writeln(c_closure_protos_c)
	g.fns.writeln(c_closure_fns_c)
}

fn (g &Gen) gen_fn_value(e &ast.Expr) string {
	al := g.allocator
	f := g.a.fn_data(*e)
	name := g.unique_fn_c_name(ast.fn_scope_id(g.types_reg, f))
	if f.captures.len == 0 {
		return name
	}
	env := g.closure_env(name, f)
	values := strings.new_builder(64, al)
	for i, capture in f.captures {
		if i > 0 {
			values.write_string(', ')
		}
		if capture.by_ref {
			values.write_string('&(')
		}
		if capture.ident in g.cur_captures {
			values.write_string(g.capture_access(capture.ident))
		} else {
			if g.ref_params[capture.ident] {
				values.write_string('*')
			}
			values.write_string(g.mangled_var(capture.ident))
		}
		if capture.by_ref {
			values.write_string(')')
		}
	}
	ft := g.types_reg.unwrap_alias(g.resolve_type(ast.fn_expr_type(g.types_reg, f)))
	return '((${g.fnptr_type(ft, '')})${c_closure_new_fn}((void*)${name}, &(struct ${env}){ ${values.clone(al)} }, sizeof(struct ${env})))'@(al)
}

fn (g &Gen) gen_closure_free(f ast.ExprId) string {
	if !g.has_closures {
		return '((void)(${g.gen_expr(f)}))'@(g.allocator)
	}
	return '__w_closure_free((void*)(${g.gen_expr(f)}))'@(g.allocator)
}

fn (g &Gen) closure_env(name string, f &ast.FnExprData) string {
	al := g.allocator
	env := '${c_closure_env_prefix}${name}'@(al)
	if name in g.closure_envs {
		return env
	}
	tids := []types.TypeId{cap: f.captures.len, @allocator: al}
	b := strings.new_builder(128, al)
	b.write_string('struct ${env} {'@(al))
	for capture in f.captures {
		t := g.local_types[capture.ident] or {
			panic('(${@code.file}:${@code.line}) unknown type of the captured variable `${capture.ident}` of `${name}`')
		}
		tids << t
		field_t := if capture.by_ref { g.types_reg.ref_up(t) } else { t }
		b.write_string(' ${g.c_decl(field_t, g.mangled_var(capture.ident))};'@(al))
	}
	b.write_string(' };')
	g.protos.writeln(b.clone(al))
	g.closure_envs[name] = tids
	return env
}

fn (g &Gen) closure_env_load(name string) string {
	if name !in g.closure_envs {
		panic('(${@code.file}:${@code.line}) closure `${name}` is emitted before it is created')
	}
	env := '${c_closure_env_prefix}${name}'@(g.allocator)
	return '\tstruct ${env}* ${c_closure_env_var} = (struct ${env}*)__w_closure_data();\n'@(g.allocator)
}

fn (g &Gen) capture_access(ident string) string {
	if g.cur_captures[ident] {
		return '(*${c_closure_env_var}->${g.mangled_var(ident)})'@(g.allocator)
	}
	return '(${c_closure_env_var}->${g.mangled_var(ident)})'@(g.allocator)
}

fn (g &Gen) emit_nested_fns() {
	al := g.allocator
	done := []bool{len: g.nested_fns.len, @allocator: al}
	for {
		progress := false
		for i, nf in g.nested_fns {
			if done[i] {
				continue
			}
			g.set_ai(nf.ai)
			fe := g.a.expr(nf.fe)
			f := g.a.fn_data(fe)
			if f.captures.len > 0 && g.unique_fn_c_name(ast.fn_scope_id(g.types_reg, f)) !in g.closure_envs {
				continue
			}
			g.emit_fn(fe)
			done[i] = true
			progress = true
		}
		if !progress {
			break
		}
	}
}
