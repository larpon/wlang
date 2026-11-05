// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

// The C backend uses the C11 `<stdatomic.h>` macros declared in the `$c libc` block below.
// The bytecode VM runs single threaded, so it reads and writes the memory directly.

$c libc {
	#include <stdatomic.h>
	#include <stdint.h>
	#define atomic_load_ptr(x) ((void*)atomic_load_explicit((_Atomic(uintptr_t)*)(x), memory_order_seq_cst))
	#define atomic_store_ptr(x, y) atomic_store_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t)(y), memory_order_seq_cst)
	#define atomic_compare_exchange_weak_ptr(x, expected, y) ((int)atomic_compare_exchange_weak_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t*)(expected), (uintptr_t)(y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_compare_exchange_strong_ptr(x, expected, y) ((int)atomic_compare_exchange_strong_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t*)(expected), (uintptr_t)(y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_exchange_ptr(x, y) ((void*)atomic_exchange_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t)(y), memory_order_seq_cst))
	#define atomic_fetch_add_ptr(x, y) ((void*)atomic_fetch_add_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t)(y), memory_order_seq_cst))
	#define atomic_fetch_sub_ptr(x, y) ((void*)atomic_fetch_sub_explicit((_Atomic(uintptr_t)*)(x), (uintptr_t)(y), memory_order_seq_cst))
	#define atomic_load_byte(x) atomic_load_explicit((_Atomic(unsigned char)*)(x), memory_order_seq_cst)
	#define atomic_store_byte(x, y) atomic_store_explicit((_Atomic(unsigned char)*)(x), (y), memory_order_seq_cst)
	#define atomic_compare_exchange_weak_byte(x, expected, y) ((int)atomic_compare_exchange_weak_explicit((_Atomic(unsigned char)*)(x), (unsigned char*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_compare_exchange_strong_byte(x, expected, y) ((int)atomic_compare_exchange_strong_explicit((_Atomic(unsigned char)*)(x), (unsigned char*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_exchange_byte(x, y) atomic_exchange_explicit((_Atomic(unsigned char)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_add_byte(x, y) atomic_fetch_add_explicit((_Atomic(unsigned char)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_sub_byte(x, y) atomic_fetch_sub_explicit((_Atomic(unsigned char)*)(x), (y), memory_order_seq_cst)
	#define atomic_load_u16(x) atomic_load_explicit((_Atomic(unsigned short)*)(x), memory_order_seq_cst)
	#define atomic_store_u16(x, y) atomic_store_explicit((_Atomic(unsigned short)*)(x), (y), memory_order_seq_cst)
	#define atomic_compare_exchange_weak_u16(x, expected, y) ((int)atomic_compare_exchange_weak_explicit((_Atomic(unsigned short)*)(x), (unsigned short*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_compare_exchange_strong_u16(x, expected, y) ((int)atomic_compare_exchange_strong_explicit((_Atomic(unsigned short)*)(x), (unsigned short*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_exchange_u16(x, y) atomic_exchange_explicit((_Atomic(unsigned short)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_add_u16(x, y) atomic_fetch_add_explicit((_Atomic(unsigned short)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_sub_u16(x, y) atomic_fetch_sub_explicit((_Atomic(unsigned short)*)(x), (y), memory_order_seq_cst)
	#define atomic_load_u32(x) atomic_load_explicit((_Atomic(unsigned)*)(x), memory_order_seq_cst)
	#define atomic_store_u32(x, y) atomic_store_explicit((_Atomic(unsigned)*)(x), (y), memory_order_seq_cst)
	#define atomic_compare_exchange_weak_u32(x, expected, y) ((int)atomic_compare_exchange_weak_explicit((_Atomic(unsigned)*)(x), (unsigned*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_compare_exchange_strong_u32(x, expected, y) ((int)atomic_compare_exchange_strong_explicit((_Atomic(unsigned)*)(x), (unsigned*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_exchange_u32(x, y) atomic_exchange_explicit((_Atomic(unsigned)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_add_u32(x, y) atomic_fetch_add_explicit((_Atomic(unsigned)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_sub_u32(x, y) atomic_fetch_sub_explicit((_Atomic(unsigned)*)(x), (y), memory_order_seq_cst)
	#define atomic_load_u64(x) atomic_load_explicit((_Atomic(uint64_t)*)(x), memory_order_seq_cst)
	#define atomic_store_u64(x, y) atomic_store_explicit((_Atomic(uint64_t)*)(x), (y), memory_order_seq_cst)
	#define atomic_compare_exchange_weak_u64(x, expected, y) ((int)atomic_compare_exchange_weak_explicit((_Atomic(uint64_t)*)(x), (uint64_t*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_compare_exchange_strong_u64(x, expected, y) ((int)atomic_compare_exchange_strong_explicit((_Atomic(uint64_t)*)(x), (uint64_t*)(expected), (y), memory_order_seq_cst, memory_order_seq_cst))
	#define atomic_exchange_u64(x, y) atomic_exchange_explicit((_Atomic(uint64_t)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_add_u64(x, y) atomic_fetch_add_explicit((_Atomic(uint64_t)*)(x), (y), memory_order_seq_cst)
	#define atomic_fetch_sub_u64(x, y) atomic_fetch_sub_explicit((_Atomic(uint64_t)*)(x), (y), memory_order_seq_cst)
	#if defined(__x86_64__) || defined(_M_X64) || defined(__i386__) || defined(_M_IX86) // cpu_relax: x86 architecture uses PAUSE instruction for efficient spinning
	#define cpu_relax() __asm__ __volatile__ ("pause")
	#elif (defined(__aarch64__) || defined(_M_ARM64) || defined(__arm__) || defined(_M_ARM)) && defined(__TINYC__) // cpu_relax: TCC compiler limitation, assembly not supported on ARM
	#define cpu_relax()
	#elif defined(__aarch64__) || defined(_M_ARM64) || defined(_M_ARM) || (defined(__arm__) && (__ARM_ARCH >= 7 || defined(__ARM_ARCH_6K__) || defined(__ARM_ARCH_6KZ__))) // cpu_relax: ARM uses YIELD (ARMv6K+) for power-efficient spinning
	#define cpu_relax() __asm__ __volatile__ ("yield" ::: "memory")
	#elif defined(__riscv) && __riscv_xlen == 64 // cpu_relax: RISC-V 64-bit has no dedicated pause instruction, using alternative sequence
	#define cpu_relax() __asm__ __volatile__ ("fence rw, rw\n\tandi a0, a0, 0\n\t" ::: "memory", "a0")
	#elif defined(__powerpc64__) || defined(__ppc64__) // cpu_relax: PowerPC 64-bit uses OR instruction for synchronization
	#define cpu_relax() __asm__ __volatile__ ("or 1,1,1\n\t" ::: "memory")
	#elif defined(__mips64) // cpu_relax: MIPS 64-bit uses series of super-scalar NOPs
	#define cpu_relax() __asm__ __volatile__ ("ssnop\n\tssnop\n\tssnop\n\t" ::: "memory")
	#else // cpu_relax: Fallback implementation for unsupported architectures
	#define cpu_relax() __asm__ __volatile__ ("nop\n\tnop\n\tnop\n\tnop\n\t" ::: "memory")
	#endif // cpu_relax
}

memory_order_relaxed :: 0
memory_order_consume :: 1
memory_order_acquire :: 2
memory_order_release :: 3
memory_order_acq_rel :: 4
memory_order_seq_cst :: 5

// The following functions are actually generic in C

fn c_atomic_load_ptr(x &void) &void $foreign libc 'atomic_load_ptr'
fn c_atomic_store_ptr(x &void, y &void) $foreign libc 'atomic_store_ptr'
fn c_atomic_compare_exchange_weak_ptr(x &void, expected &void, y isize) bool $foreign libc 'atomic_compare_exchange_weak_ptr'
fn c_atomic_compare_exchange_strong_ptr(x &void, expected &void, y isize) bool $foreign libc 'atomic_compare_exchange_strong_ptr'
fn c_atomic_exchange_ptr(x &void, y &void) &void $foreign libc 'atomic_exchange_ptr'
fn c_atomic_fetch_add_ptr(x &void, y &void) &void $foreign libc 'atomic_fetch_add_ptr'
fn c_atomic_fetch_sub_ptr(x &void, y &void) &void $foreign libc 'atomic_fetch_sub_ptr'

fn atomic_load_ptr(x &void) &void {
	$if @backend.c {
		return c_atomic_load_ptr(x)
	} $else {
		return $to.<&void>(x)
	}
}

fn atomic_store_ptr(x &void, y &void) {
	$if @backend.c {
		c_atomic_store_ptr(x, y)
	} $else {
		p := &&void(x)
		*p = y
	}
}

fn atomic_compare_exchange_weak_ptr(x &void, expected &void, y isize) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_weak_ptr(x, expected, y)
	} $else {
		p := &&void(x)
		e := &&void(expected)
		if *p == *e {
			*p = &void(y)
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_compare_exchange_strong_ptr(x &void, expected &void, y isize) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_strong_ptr(x, expected, y)
	} $else {
		p := &&void(x)
		e := &&void(expected)
		if *p == *e {
			*p = &void(y)
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_exchange_ptr(x &void, y &void) &void {
	$if @backend.c {
		return c_atomic_exchange_ptr(x, y)
	} $else {
		p := &&void(x)
		old :: *p
		*p = y
		return old
	}
}

fn atomic_fetch_add_ptr(x &void, y &void) &void {
	$if @backend.c {
		return c_atomic_fetch_add_ptr(x, y)
	} $else {
		p := &usize(x)
		old := *p
		*p = old + usize(y)
		return &void(old)
	}
}

fn atomic_fetch_sub_ptr(x &void, y &void) &void {
	$if @backend.c {
		return c_atomic_fetch_sub_ptr(x, y)
	} $else {
		p := &usize(x)
		old := *p
		*p = old - usize(y)
		return &void(old)
	}
}

fn c_atomic_load_byte(x &void) u8 $foreign libc 'atomic_load_byte'
fn c_atomic_store_byte(x &void, y u8) $foreign libc 'atomic_store_byte'
fn c_atomic_compare_exchange_weak_byte(x &void, expected &void, y u8) bool $foreign libc 'atomic_compare_exchange_weak_byte'
fn c_atomic_compare_exchange_strong_byte(x &void, expected &void, y u8) bool $foreign libc 'atomic_compare_exchange_strong_byte'
fn c_atomic_exchange_byte(x &void, y u8) u8 $foreign libc 'atomic_exchange_byte'
fn c_atomic_fetch_add_byte(x &void, y u8) u8 $foreign libc 'atomic_fetch_add_byte'
fn c_atomic_fetch_sub_byte(x &void, y u8) u8 $foreign libc 'atomic_fetch_sub_byte'

fn atomic_load_byte(x &void) u8 {
	$if @backend.c {
		return c_atomic_load_byte(x)
	} $else {
		return $to.<u8>(x)
	}
}

fn atomic_store_byte(x &void, y u8) {
	$if @backend.c {
		c_atomic_store_byte(x, y)
	} $else {
		p := &u8(x)
		*p = y
	}
}

fn atomic_compare_exchange_weak_byte(x &void, expected &void, y u8) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_weak_byte(x, expected, y)
	} $else {
		p := &u8(x)
		e := &u8(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_compare_exchange_strong_byte(x &void, expected &void, y u8) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_strong_byte(x, expected, y)
	} $else {
		p := &u8(x)
		e := &u8(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_exchange_byte(x &void, y u8) u8 {
	$if @backend.c {
		return c_atomic_exchange_byte(x, y)
	} $else {
		p := &u8(x)
		old :: *p
		*p = y
		return old
	}
}

fn atomic_fetch_add_byte(x &void, y u8) u8 {
	$if @backend.c {
		return c_atomic_fetch_add_byte(x, y)
	} $else {
		p := &u8(x)
		old :: *p
		*p = old + y
		return old
	}
}

fn atomic_fetch_sub_byte(x &void, y u8) u8 {
	$if @backend.c {
		return c_atomic_fetch_sub_byte(x, y)
	} $else {
		p := &u8(x)
		old :: *p
		*p = old - y
		return old
	}
}

fn c_atomic_load_u16(x &void) u16 $foreign libc 'atomic_load_u16'
fn c_atomic_store_u16(x &void, y u16) $foreign libc 'atomic_store_u16'
fn c_atomic_compare_exchange_weak_u16(x &void, expected &void, y u16) bool $foreign libc 'atomic_compare_exchange_weak_u16'
fn c_atomic_compare_exchange_strong_u16(x &void, expected &void, y u16) bool $foreign libc 'atomic_compare_exchange_strong_u16'
fn c_atomic_exchange_u16(x &void, y u16) u16 $foreign libc 'atomic_exchange_u16'
fn c_atomic_fetch_add_u16(x &void, y u16) u16 $foreign libc 'atomic_fetch_add_u16'
fn c_atomic_fetch_sub_u16(x &void, y u16) u16 $foreign libc 'atomic_fetch_sub_u16'

fn atomic_load_u16(x &void) u16 {
	$if @backend.c {
		return c_atomic_load_u16(x)
	} $else {
		return $to.<u16>(x)
	}
}

fn atomic_store_u16(x &void, y u16) {
	$if @backend.c {
		c_atomic_store_u16(x, y)
	} $else {
		p := &u16(x)
		*p = y
	}
}

fn atomic_compare_exchange_weak_u16(x &void, expected &void, y u16) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_weak_u16(x, expected, y)
	} $else {
		p := &u16(x)
		e := &u16(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_compare_exchange_strong_u16(x &void, expected &void, y u16) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_strong_u16(x, expected, y)
	} $else {
		p := &u16(x)
		e := &u16(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_exchange_u16(x &void, y u16) u16 {
	$if @backend.c {
		return c_atomic_exchange_u16(x, y)
	} $else {
		p := &u16(x)
		old :: *p
		*p = y
		return old
	}
}

fn atomic_fetch_add_u16(x &void, y u16) u16 {
	$if @backend.c {
		return c_atomic_fetch_add_u16(x, y)
	} $else {
		p := &u16(x)
		old :: *p
		*p = old + y
		return old
	}
}

fn atomic_fetch_sub_u16(x &void, y u16) u16 {
	$if @backend.c {
		return c_atomic_fetch_sub_u16(x, y)
	} $else {
		p := &u16(x)
		old :: *p
		*p = old - y
		return old
	}
}

fn c_atomic_load_u32(x &void) u32 $foreign libc 'atomic_load_u32'
fn c_atomic_store_u32(x &void, y u32) $foreign libc 'atomic_store_u32'
fn c_atomic_compare_exchange_weak_u32(x &void, expected &void, y u32) bool $foreign libc 'atomic_compare_exchange_weak_u32'
fn c_atomic_compare_exchange_strong_u32(x &void, expected &void, y u32) bool $foreign libc 'atomic_compare_exchange_strong_u32'
fn c_atomic_exchange_u32(x &void, y u32) u32 $foreign libc 'atomic_exchange_u32'
fn c_atomic_fetch_add_u32(x &void, y u32) u32 $foreign libc 'atomic_fetch_add_u32'
fn c_atomic_fetch_sub_u32(x &void, y u32) u32 $foreign libc 'atomic_fetch_sub_u32'

fn atomic_load_u32(x &void) u32 {
	$if @backend.c {
		return c_atomic_load_u32(x)
	} $else {
		return $to.<u32>(x)
	}
}

fn atomic_store_u32(x &void, y u32) {
	$if @backend.c {
		c_atomic_store_u32(x, y)
	} $else {
		p := &u32(x)
		*p = y
	}
}

fn atomic_compare_exchange_weak_u32(x &void, expected &void, y u32) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_weak_u32(x, expected, y)
	} $else {
		p := &u32(x)
		e := &u32(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_compare_exchange_strong_u32(x &void, expected &void, y u32) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_strong_u32(x, expected, y)
	} $else {
		p := &u32(x)
		e := &u32(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_exchange_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_exchange_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = y
		return old
	}
}

fn atomic_fetch_add_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_fetch_add_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = old + y
		return old
	}
}

fn atomic_fetch_sub_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_fetch_sub_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = old - y
		return old
	}
}

fn c_atomic_load_u64(x &void) u64 $foreign libc 'atomic_load_u64'
fn c_atomic_store_u64(x &void, y u64) $foreign libc 'atomic_store_u64'
fn c_atomic_compare_exchange_weak_u64(x &void, expected &void, y u64) bool $foreign libc 'atomic_compare_exchange_weak_u64'
fn c_atomic_compare_exchange_strong_u64(x &void, expected &void, y u64) bool $foreign libc 'atomic_compare_exchange_strong_u64'
fn c_atomic_exchange_u64(x &void, y u64) u64 $foreign libc 'atomic_exchange_u64'
fn c_atomic_fetch_add_u64(x &void, y u64) u64 $foreign libc 'atomic_fetch_add_u64'
fn c_atomic_fetch_sub_u64(x &void, y u64) u64 $foreign libc 'atomic_fetch_sub_u64'

fn atomic_load_u64(x &void) u64 {
	$if @backend.c {
		return c_atomic_load_u64(x)
	} $else {
		return $to.<u64>(x)
	}
}

fn atomic_store_u64(x &void, y u64) {
	$if @backend.c {
		c_atomic_store_u64(x, y)
	} $else {
		p := &u64(x)
		*p = y
	}
}

fn atomic_compare_exchange_weak_u64(x &void, expected &void, y u64) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_weak_u64(x, expected, y)
	} $else {
		p := &u64(x)
		e := &u64(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_compare_exchange_strong_u64(x &void, expected &void, y u64) bool {
	$if @backend.c {
		return c_atomic_compare_exchange_strong_u64(x, expected, y)
	} $else {
		p := &u64(x)
		e := &u64(expected)
		if *p == *e {
			*p = y
			return true
		}
		*e = *p
		return false
	}
}

fn atomic_exchange_u64(x &void, y u64) u64 {
	$if @backend.c {
		return c_atomic_exchange_u64(x, y)
	} $else {
		p := &u64(x)
		old :: *p
		*p = y
		return old
	}
}

fn atomic_fetch_add_u64(x &void, y u64) u64 {
	$if @backend.c {
		return c_atomic_fetch_add_u64(x, y)
	} $else {
		p := &u64(x)
		old :: *p
		*p = old + y
		return old
	}
}

fn atomic_fetch_sub_u64(x &void, y u64) u64 {
	$if @backend.c {
		return c_atomic_fetch_sub_u64(x, y)
	} $else {
		p := &u64(x)
		old :: *p
		*p = old - y
		return old
	}
}

fn c_atomic_thread_fence(order int) $foreign libc 'atomic_thread_fence'

fn c_cpu_relax() $foreign libc 'cpu_relax'

fn atomic_thread_fence(order int) {
	$if @backend.c {
		c_atomic_thread_fence(order)
	}
}

fn cpu_relax() {
	$if @backend.c {
		c_cpu_relax()
	}
}
