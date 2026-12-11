// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import dl
$import mem
$import os
$import strings
$import w.types
$import w.bytecode.vm
$import w.ir

$c libc {
	#define w_jit_call0(code) (((void (*)(void))(code))())
}

$if @backend.c {
	fn c_jit_call0(code &void) $foreign libc 'w_jit_call0'
} $else $if !@backend.jit {
	$import ffi
}

// JitEntryFn is the entry of a program on a `jit` host. The entry ignores the `context` of a W function call.
alias JitEntryFn = fn ()

c_stub_memory_size :: 4194304 // size in bytes of the memory for the code stubs

$if @arch.arm32 {
	fn syscall(n int, a usize, b usize, flags int) int $foreign libc
}

$if @os.windows {
	fn VirtualAlloc(addr &void, size usize, kind u32, protection u32) &void $foreign kernel32

	fn VirtualProtect(addr &void, size usize, protection u32, old &u32) int $foreign kernel32

	fn VirtualFree(addr &void, size usize, kind u32) int $foreign kernel32
}

c_win_mem_commit_reserve :: u32(0x3000) // `MEM_COMMIT | MEM_RESERVE`
c_win_mem_release :: u32(0x8000) // `MEM_RELEASE`
c_win_page_readwrite :: u32(0x04) // `PAGE_READWRITE`
c_win_page_execute_read :: u32(0x20) // `PAGE_EXECUTE_READ`
c_win_page_execute_readwrite :: u32(0x40) // `PAGE_EXECUTE_READWRITE`

// alloc_code returns new memory of `size` bytes. The memory is writable, and executable too if `is_exec`.
fn alloc_code(size usize, is_exec bool) &void {
	$if @os.windows {
		return VirtualAlloc(nil, size, c_win_mem_commit_reserve, if is_exec {
			c_win_page_execute_readwrite
		} else {
			c_win_page_readwrite
		})
	} $else {
		protection := if is_exec { mem.c_map_read | mem.c_map_write | mem.c_map_exec } else { mem.c_map_read | mem.c_map_write }
		return mem.map_pages(size, protection, mem.c_map_private | mem.c_map_anonymous, -1, i64(0))
	}
}

// free_code releases the `size` bytes of memory at `p` returned by `alloc_code`.
fn free_code(p &void, size usize) {
	$if @os.windows {
		VirtualFree(p, 0, c_win_mem_release)
	} $else {
		mem.unmap_pages(p, size)
	}
}

// protect_code makes the `size` bytes of memory at `p` executable and read only. It returns `false` on failure.
fn protect_code(p &void, size usize) bool {
	$if @os.windows {
		old := u32(0)
		return VirtualProtect(p, size, c_win_page_execute_read, &old) != 0
	} $else {
		return mem.protect_pages(p, size, mem.c_map_read | mem.c_map_exec)
	}
}

@[c_abi]
alias ClearCacheFn = fn (start &void, end &void)

$if @os.macos && @arch.arm64 {
	$c libc {
		#include <libkern/OSCacheControl.h>
	}

	fn sys_icache_invalidate(start &void, size usize) $foreign libc
}

// flush_code makes the instruction cache see the `size` bytes of new machine code at `p`.
fn flush_code(p &void, size usize) ! {
	$if @arch.arm32 {
		syscall(c_arm_cacheflush, usize(p), usize(p) + size, 0)
	} $else $if @arch.arm64 && @os.macos {
		sys_icache_invalidate(p, size)
	} $else $if @arch.arm64 {
		lib := dl.open('libgcc_s.so.1', dl.c_rtld_now)
		clear_cache := if lib == nil { &void(nil) } else { dl.sym(lib, '__clear_cache') }
		if clear_cache == nil {
			return error('jit: the arm64 code needs `__clear_cache` of `libgcc_s.so.1`'@error)
		}
		ClearCacheFn(clear_cache)(p, &void(usize(p) + size))
	}
}

// Program is a program compiled to machine code.
struct Program {
	code        &u8 = nil
	code_size   usize
	entry       &void = nil
	stubs       &void = nil
	globals     &u8 = nil
	data        &u8 = nil
	allocator   mem.Allocator // allocator of `globals` and `data`
	result_off  int // offset of the result of a compile time program in the globals
	result_size int
}

fn compile(g &ir.IRGen) !Program {
	entry := g.lower_program()!
	al := g.al
	globals := &u8(g.rt_al.alloc(u64(g.globals_size + 16)))
	mem.memset(globals, 0, isize(g.globals_size + 16))
	data := &u8(g.rt_al.alloc(u64(g.data.len + 16)))
	mem.memcpy(data, g.data.data, isize(g.data.len))
	$if @arch.arm32 {
		$if @d.jit_dump {
			for fe in g.fns {
				if fe.func != nil {
					eprintln(fe.func.dump())
				}
			}
		}
		ag := gen_arm32(g, data, globals)!
		return load_code(g, ag.out.code, ag.fn_offsets, entry, globals, data)
	}
	$if @arch.arm64 {
		$if @d.jit_dump {
			for fe in g.fns {
				if fe.func != nil {
					eprintln(fe.func.dump())
				}
			}
		}
		ag := gen_arm64(g, data, globals)!
		return load_code(g, ag.out.code, ag.fn_offsets, entry, globals, data)
	}
	cg := CodeGen{
		out:          new_asm(al)
		fn_offsets:   []int{len: g.fns.len, init: -1, @allocator: al}
		fixups:       []Fixup{@allocator: al}
		data_base:    u64(data)
		globals_base: u64(globals)
		allocator:    al
	}
	for i, fe in g.fns {
		if fe.func != nil {
			$if @d.jit_dump {
				eprintln(fe.func.dump())
			}
			cg.gen(fe.func, i)
		}
	}
	for fx in cg.fixups {
		to := cg.fn_offsets[fx.fn_index]
		if to < 0 {
			return error('jit: fn `${g.fns[fx.fn_index].key}` was not compiled'@error)
		}
		cg.out.patch_rel32(fx.at, to)
	}
	return load_code(g, cg.out.code, cg.fn_offsets, entry, globals, data)
}

fn load_code(g &ir.IRGen, code_bytes []u8, fn_offsets []int, entry int, globals &u8, data &u8) !Program {
	size := usize((code_bytes.len + 4095) & ~4095)
	code := alloc_code(size, false)
	if code == nil {
		return error('jit: no memory for the machine code'@error)
	}
	mem.memcpy(code, code_bytes.data, isize(code_bytes.len))
	flush_code(code, size)!
	if !protect_code(code, size) {
		return error('jit: the machine code can not be made executable'@error)
	}
	$if @d.jit_perf_map {
		write_perf_map(g, u64(code), fn_offsets, code_bytes.len)
	}
	$if @d.jit_dump {
		os.write_file('/tmp/w_jit_code.bin', string{
			str: code_bytes.data
			len: u32(code_bytes.len)
		}, g.al) or {}
		for i, fe in g.fns {
			if fn_offsets[i] >= 0 {
				eprintln('jit fn 0x${(u64(code) + u64(fn_offsets[i])).hex()} ${fe.key}')
			}
		}
	}

	// on arm64 the stub code is executable and read only and the data after it writable, so `new_stub` only writes data
	stubs := alloc_code(usize(c_stub_memory_size), !@arch.arm64)
	if stubs == nil {
		return error('jit: no memory for the code stubs'@error)
	}
	$if @arch.arm64 {
		for at := 0; at < c_stub_code_size; at += c_stub_size {
			pc := u64(stubs) + u64(at)
			for k, x in a64_stub_code(pc, pc + u64(c_stub_code_size)) {
				*&u32(&void(pc + u64(4 * k))) = x
			}
		}
		flush_code(stubs, usize(c_stub_code_size))!
		if !protect_code(stubs, usize(c_stub_code_size)) {
			return error('jit: the code stubs can not be made executable'@error)
		}
	}
	*&usize(&void(u64(globals) + u64(stub_next_off(g)))) = usize(stubs)
	*&usize(&void(u64(globals) + u64(stub_base_off(g)))) = usize(stubs)
	return Program{
		code:      &u8(code)
		code_size: size
		entry:     &void(u64(code) + u64(fn_offsets[entry]))
		stubs:     stubs
		globals:   globals
		data:      data
		allocator: g.rt_al
	}
}

// free releases the machine code, the code stubs and the program memory.
fn (p &Program) free() {
	if p.code != nil {
		free_code(p.code, p.code_size)
	}
	if p.stubs != nil {
		free_code(p.stubs, usize(c_stub_memory_size))
	}
	if p.globals != nil {
		p.allocator.free(p.globals)
		p.allocator.free(p.data)
	}
}

fn (p &Program) call_entry() ! {
	$if @backend.c {
		c_jit_call0(p.entry)
	} $else $if @backend.jit {
		entry := $to.<JitEntryFn>(&p.entry)
		entry()
	} $else {
		// a VM host calls the machine code through libffi
		void_t := ffi.type_ref('ffi_type_void')
		cif := [ffi.c_cif_size]u8{}
		if void_t == nil || ffi.prep_cif(&cif[0], ffi.c_default_abi, u32(0), void_t, nil) != ffi.c_ok {
			return error('the `jit` backend can not call machine code via libffi'@error)
		}
		ffi.call(&cif[0], p.entry, nil, nil)
	}
}

// write_perf_map appends the address, size and name of all fns at `code` to `/tmp/perf-<pid>.map`.
// `perf` uses the file to name the machine code. It is for `-d jit_perf_map`.
fn write_perf_map(g &ir.IRGen, code u64, offsets []int, code_len int) {
	b := strings.new_builder(4096, g.al)
	for i, fe in g.fns {
		start := offsets[i]
		if start < 0 {
			continue
		}
		end := code_len
		for o in offsets {
			if o > start && o < end {
				end = o
			}
		}
		b.writeln('${(code + u64(start)).hex()} ${(end - start).hex()} jit:${fe.key}')
	}
	path := '/tmp/perf-${os.getpid()}.map'@(g.al)
	prev := os.read_file(path, g.al) or { '' }
	os.write_file(path, '${prev}${b.clone(g.al)}'@(g.al), g.al) or {}
}

c_stub_size :: $if @arch.arm64 { 16 } $else { 24 } // size in bytes of a code stub of a closure or a callback
c_stub_code_size :: $if @arch.arm64 { c_stub_memory_size / 2 } $else { c_stub_memory_size } // bytes of the stubs, on arm64 the env and code addresses follow

// rtld_default returns the `dlsym` handle that searches all loaded libraries.
fn rtld_default() &void {
	$if @os.macos {
		return &void(isize(-2))
	}
	return nil
}

// resolve_extern returns the address of the C symbol `sym` in the loaded libraries or the library of `foreign`.
// See also: `ir.ExternResolver`.
fn resolve_extern(g &ir.IRGen, sym string, foreign types.Foreign) u64 {
	// `dlsym` needs a name that ends in `0`, and an AST string can be a view
	csym := sym.clone(g.al)
	$if @os.windows {
		// Windows has no handle of all libraries. Like the VM, the code finds a symbol in its library or in libc,
		// also with a `_` prefix.
		libs := [2]types.Foreign{foreign, types.Foreign{lib: 'libc', is_system: true}}
		for lib in libs {
			if lib.lib == '' {
				continue
			}
			handle := open_lib(g, lib) or { continue }
			for name in [2]string{csym, '_${sym}'@(g.al)} {
				q := dl.sym(handle, name)
				if q != nil {
					return u64(q)
				}
			}
		}
		if foreign.lib != '' && g.lib_handles[foreign.lib] == nil {
			return g.missing_symbol(sym, lib_not_found(g, sym, foreign))
		}
		return g.missing_symbol(sym, 'jit: C symbol `${sym}` not found'@(g.al))
	}
	p := dl.sym(rtld_default(), csym)
	if p == nil && foreign.lib != '' {
		if handle := open_lib(g, foreign) {
			p = dl.sym(handle, csym)
		} else {
			return g.missing_symbol(sym, lib_not_found(g, sym, foreign))
		}
	}
	if p == nil {
		return g.missing_symbol(sym, 'jit: C symbol `${sym}` not found'@(g.al))
	}
	return u64(p)
}

fn lib_not_found(g &ir.IRGen, sym string, foreign types.Foreign) string {
	paths := lib_paths(g, foreign)
	return 'jit: could not load "${sym}" from ${foreign.lib}: could not open dynamic library.\nUsually this is because the library could not be found. The following list of locations was searched: ${paths}'@(g.al)
}

// lib_paths returns the paths to search the library of `foreign` at, like the VM does.
fn lib_paths(g &ir.IRGen, foreign types.Foreign) []string {
	if foreign.is_system {
		return vm.system_lib_candidates(foreign.lib, g.al)
	}
	return vm.user_lib_paths(foreign.lib, g.al)
}

fn open_lib(g &ir.IRGen, foreign types.Foreign) ?&void {
	if h := g.lib_handles[foreign.lib] {
		return h
	}
	for c in lib_paths(g, foreign) {
		h := dl.open(c.clone(g.al), dl.c_rtld_now | dl.c_rtld_global)
		if h != nil {
			g.lib_handles[foreign.lib] = h
			return h
		}
	}
	return none
}

// stub_next_off returns the offset of the global with the address of the next free code stub.
fn stub_next_off(g &ir.IRGen) int {
	return g.global_offset('__jit_stub_next', g.ts.with_refs(g.ts.tid_void(), 1))
}

// stub_base_off returns the offset of the global with the address of the stub memory.
fn stub_base_off(g &ir.IRGen) int {
	return g.global_offset('__jit_stub_base', g.ts.with_refs(g.ts.tid_void(), 1))
}

// free_stub frees the env of the code stub `p` and makes the stub jump to `trap`, see `ir.StubFreer`. A freed stub
// is not reused, so a call of a freed closure always panics. `p` is not in the stub memory for a fn without captures.
fn free_stub(g &ir.IRGen, p int, trap int) {
	f := g.f
	env_at := 2 // see `new_stub`
	code_at := 12
	$if @arch.arm32 {
		env_at = 8
	} $else $if @arch.arm64 {
		env_at = c_stub_code_size
		code_at = c_stub_code_size + 8
	}
	base := f.new_reg(.gp)
	f.emit(ir.Inst{
		op:  .global_addr
		dst: base
		imm: stub_base_off(g)
	})
	done := f.new_label()
	f.jz(f.setcc(.ult, f.binop(.sub, p, f.load(.gp, base, 0, g.ptr_size(), false)), f.iconst(c_stub_code_size)), done)
	env := f.load(.gp, p, env_at, g.ptr_size(), false)
	freed := f.new_label()
	f.jz(env, freed)
	g.extern_call('free', [env], .none)
	f.store(p, env_at, f.iconst(0), g.ptr_size())
	f.store(p, code_at, trap, g.ptr_size())
	f.jmp(done)
	f.label(freed)
	g.panic_msg('closure freed twice')
	f.label(done)
}

// new_stub returns a new code stub in the stub memory, see `ir.StubMaker`. On amd64 the stub is `mov r11, env`,
// `mov rax, code`, `jmp rax`. On arm32 it is `ldr ip, env` and `ldr pc, code`. On arm64 the stub loads `env` and
// `code` from `c_stub_code_size` bytes after it to `x16` and `x17` and branches to `x17`.
fn new_stub(g &ir.IRGen, env int, code int) int {
	f := g.f
	next := f.new_reg(.gp)
	f.emit(ir.Inst{
		op:  .global_addr
		dst: next
		imm: stub_next_off(g)
	})
	p := f.load(.gp, next, 0, g.ptr_size(), false)
	f.store(next, 0, f.binop(.add, p, f.iconst(c_stub_size)), g.ptr_size())
	$if @arch.arm32 {
		f.store(p, 0, f.iconst(0xe59fc000), 4) // ldr ip, [pc]
		f.store(p, 4, f.iconst(0xe59ff000), 4) // ldr pc, [pc]
		f.store(p, 8, env, 4)
		f.store(p, 12, code, 4)
		// the instruction cache does not see the new stub before the flush
		g.extern_call('syscall', [f.iconst(c_arm_cacheflush), p, f.binop(.add, p, f.iconst(16)), f.iconst(0)], .gp)
		return p
	}
	$if @arch.arm64 {
		f.store(p, c_stub_code_size, env, 8)
		f.store(p, c_stub_code_size + 8, code, 8)
		return p
	}
	f.store(p, 0, f.iconst(0xbb49), 2) // mov r11, imm64
	f.store(p, 2, env, 8)
	f.store(p, 10, f.iconst(0xb848), 2) // mov rax, imm64
	f.store(p, 12, code, 8)
	f.store(p, 20, f.iconst(0xe0ff), 2) // jmp rax
	return p
}
