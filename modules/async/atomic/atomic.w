// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

libc :: $system_library 'libc'

// libatomic has 64-bit atomics on 32-bit ARM Linux, gcc for ARMv6 (Raspberry Pi OSes) can not inline them
libatomic :: $system_library 'libatomic'
$if @os.linux && @arch.arm32 {
	$c libatomic {
		#include <stdatomic.h>
		$flag .ld -latomic
	}
} $else {
	$c libatomic {
		#include <stdatomic.h>
	}
}

// NOTE: all operations are (or should be) sequence consistent C11 atomics on the C backend using `<stdatomic.h>` macros declared below.
// W's bytecode VM runs single threaded so it does normal memory read and write...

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

pub c_memory_order_relaxed :: 0 // C `memory_order_relaxed`
pub c_memory_order_consume :: 1 // C `memory_order_consume`
pub c_memory_order_acquire :: 2 // C `memory_order_acquire`
pub c_memory_order_release :: 3 // C `memory_order_release`
pub c_memory_order_acq_rel :: 4 // C `memory_order_acq_rel`
pub c_memory_order_seq_cst :: 5 // C `memory_order_seq_cst`

// The following functions are actually generic in C

fn c_atomic_load_ptr(x &void) &void $foreign libc 'atomic_load_ptr'
fn c_atomic_store_ptr(x &void, y &void) $foreign libc 'atomic_store_ptr'
fn c_atomic_compare_exchange_weak_ptr(x &void, expected &void, y isize) bool $foreign libc 'atomic_compare_exchange_weak_ptr'
fn c_atomic_compare_exchange_strong_ptr(x &void, expected &void, y isize) bool $foreign libc 'atomic_compare_exchange_strong_ptr'
fn c_atomic_exchange_ptr(x &void, y &void) &void $foreign libc 'atomic_exchange_ptr'
fn c_atomic_fetch_add_ptr(x &void, y &void) &void $foreign libc 'atomic_fetch_add_ptr'
fn c_atomic_fetch_sub_ptr(x &void, y &void) &void $foreign libc 'atomic_fetch_sub_ptr'

// load_ptr returns the value at `x`.
pub fn load_ptr(x &void) &void {
	$if @backend.c {
		return c_atomic_load_ptr(x)
	} $else {
		return $to.<&void>(x)
	}
}

// store_ptr writes `y` to `x`.
pub fn store_ptr(x &void, y &void) {
	$if @backend.c {
		c_atomic_store_ptr(x, y)
	} $else {
		p := &&void(x)
		*p = y
	}
}

// compare_exchange_weak_ptr writes `y` to `x` if it equals the value at `expected`, else copies it to `expected` and returns `true`.
pub fn compare_exchange_weak_ptr(x &void, expected &void, y isize) bool {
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

// compare_exchange_strong_ptr writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_strong_ptr(x &void, expected &void, y isize) bool {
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

// exchange_ptr writes `y` to `x` and returns the previous value.
pub fn exchange_ptr(x &void, y &void) &void {
	$if @backend.c {
		return c_atomic_exchange_ptr(x, y)
	} $else {
		p := &&void(x)
		old :: *p
		*p = y
		return old
	}
}

// fetch_add_ptr adds `y` to the value at `x` and returns the previous value.
pub fn fetch_add_ptr(x &void, y &void) &void {
	$if @backend.c {
		return c_atomic_fetch_add_ptr(x, y)
	} $else {
		p := &usize(x)
		old := *p
		*p = old + usize(y)
		return &void(old)
	}
}

// fetch_sub_ptr subtracts `y` from the value at `x` and returns the previous value.
pub fn fetch_sub_ptr(x &void, y &void) &void {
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

// load_byte returns the value at `x`.
pub fn load_byte(x &void) u8 {
	$if @backend.c {
		return c_atomic_load_byte(x)
	} $else {
		return $to.<u8>(x)
	}
}

// store_byte writes `y` to `x`.
pub fn store_byte(x &void, y u8) {
	$if @backend.c {
		c_atomic_store_byte(x, y)
	} $else {
		p := &u8(x)
		*p = y
	}
}

// compare_exchange_weak_byte writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_weak_byte(x &void, expected &void, y u8) bool {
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

// compare_exchange_strong_byte writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_strong_byte(x &void, expected &void, y u8) bool {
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

// exchange_byte writes `y` to `x` and returns the previous value.
pub fn exchange_byte(x &void, y u8) u8 {
	$if @backend.c {
		return c_atomic_exchange_byte(x, y)
	} $else {
		p := &u8(x)
		old :: *p
		*p = y
		return old
	}
}

// fetch_add_byte adds `y` to the value at `x` and returns the previous value.
pub fn fetch_add_byte(x &void, y u8) u8 {
	$if @backend.c {
		return c_atomic_fetch_add_byte(x, y)
	} $else {
		p := &u8(x)
		old :: *p
		*p = old + y
		return old
	}
}

// fetch_sub_byte subtracts `y` from the value at `x` and returns the previous value.
pub fn fetch_sub_byte(x &void, y u8) u8 {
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

// load_u16 returns the value at `x`.
pub fn load_u16(x &void) u16 {
	$if @backend.c {
		return c_atomic_load_u16(x)
	} $else {
		return $to.<u16>(x)
	}
}

// store_u16 writes `y` to `x`.
pub fn store_u16(x &void, y u16) {
	$if @backend.c {
		c_atomic_store_u16(x, y)
	} $else {
		p := &u16(x)
		*p = y
	}
}

// compare_exchange_weak_u16 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_weak_u16(x &void, expected &void, y u16) bool {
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

// compare_exchange_strong_u16 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_strong_u16(x &void, expected &void, y u16) bool {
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

// exchange_u16 writes `y` to `x` and returns the previous value.
pub fn exchange_u16(x &void, y u16) u16 {
	$if @backend.c {
		return c_atomic_exchange_u16(x, y)
	} $else {
		p := &u16(x)
		old :: *p
		*p = y
		return old
	}
}

// fetch_add_u16 adds `y` to the value at `x` and returns the previous value.
pub fn fetch_add_u16(x &void, y u16) u16 {
	$if @backend.c {
		return c_atomic_fetch_add_u16(x, y)
	} $else {
		p := &u16(x)
		old :: *p
		*p = old + y
		return old
	}
}

// fetch_sub_u16 subtracts `y` from the value at `x` and returns the previous value.
pub fn fetch_sub_u16(x &void, y u16) u16 {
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

// load_u32 returns the value at `x`.
pub fn load_u32(x &void) u32 {
	$if @backend.c {
		return c_atomic_load_u32(x)
	} $else {
		return $to.<u32>(x)
	}
}

// store_u32 writes `y` to `x`.
pub fn store_u32(x &void, y u32) {
	$if @backend.c {
		c_atomic_store_u32(x, y)
	} $else {
		p := &u32(x)
		*p = y
	}
}

// compare_exchange_weak_u32 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_weak_u32(x &void, expected &void, y u32) bool {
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

// compare_exchange_strong_u32 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_strong_u32(x &void, expected &void, y u32) bool {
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

// exchange_u32 writes `y` to `x` and returns the previous value.
pub fn exchange_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_exchange_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = y
		return old
	}
}

// fetch_add_u32 adds `y` to the value at `x` and returns the previous value.
pub fn fetch_add_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_fetch_add_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = old + y
		return old
	}
}

// fetch_sub_u32 subtracts `y` from the value at `x` and returns the previous value.
pub fn fetch_sub_u32(x &void, y u32) u32 {
	$if @backend.c {
		return c_atomic_fetch_sub_u32(x, y)
	} $else {
		p := &u32(x)
		old :: *p
		*p = old - y
		return old
	}
}

fn c_atomic_load_u64(x &void) u64 $foreign libatomic 'atomic_load_u64'
fn c_atomic_store_u64(x &void, y u64) $foreign libatomic 'atomic_store_u64'
fn c_atomic_compare_exchange_weak_u64(x &void, expected &void, y u64) bool $foreign libatomic 'atomic_compare_exchange_weak_u64'
fn c_atomic_compare_exchange_strong_u64(x &void, expected &void, y u64) bool $foreign libatomic 'atomic_compare_exchange_strong_u64'
fn c_atomic_exchange_u64(x &void, y u64) u64 $foreign libatomic 'atomic_exchange_u64'
fn c_atomic_fetch_add_u64(x &void, y u64) u64 $foreign libatomic 'atomic_fetch_add_u64'
fn c_atomic_fetch_sub_u64(x &void, y u64) u64 $foreign libatomic 'atomic_fetch_sub_u64'

// load_u64 returns the value at `x`.
pub fn load_u64(x &void) u64 {
	$if @backend.c {
		return c_atomic_load_u64(x)
	} $else {
		return $to.<u64>(x)
	}
}

// store_u64 writes `y` to `x`.
pub fn store_u64(x &void, y u64) {
	$if @backend.c {
		c_atomic_store_u64(x, y)
	} $else {
		p := &u64(x)
		*p = y
	}
}

// compare_exchange_weak_u64 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_weak_u64(x &void, expected &void, y u64) bool {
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

// compare_exchange_strong_u64 writes `y` to `x` if it equals the value at `expected`, else copies it to `expected`.
pub fn compare_exchange_strong_u64(x &void, expected &void, y u64) bool {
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

// exchange_u64 writes `y` to `x` and returns the previous value.
pub fn exchange_u64(x &void, y u64) u64 {
	$if @backend.c {
		return c_atomic_exchange_u64(x, y)
	} $else {
		p := &u64(x)
		old :: *p
		*p = y
		return old
	}
}

// fetch_add_u64 adds `y` to the value at `x` and returns the previous value.
pub fn fetch_add_u64(x &void, y u64) u64 {
	$if @backend.c {
		return c_atomic_fetch_add_u64(x, y)
	} $else {
		p := &u64(x)
		old :: *p
		*p = old + y
		return old
	}
}

// fetch_sub_u64 subtracts `y` from the value at `x` and returns the previous value.
pub fn fetch_sub_u64(x &void, y u64) u64 {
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

// thread_fence fences memory accesses of the thread with memory order `order`.
pub fn thread_fence(order int) {
	$if @backend.c {
		c_atomic_thread_fence(order)
	}
}

// cpu_relax relaxes the CPU while the thread waits in a spin loop.
pub fn cpu_relax() {
	$if @backend.c {
		c_cpu_relax()
	}
}

// load_i64 returns the value at `x`.
pub fn load_i64(x &i64) i64 {
	return i64(load_u64(x))
}

// store_i64 writes `value` to `x`.
pub fn store_i64(x &i64, value i64) {
	store_u64(x, u64(value))
}

// fetch_add_i64 adds `delta` to the value at `x` and returns the previous value.
pub fn fetch_add_i64(x &i64, delta i64) i64 {
	return i64(fetch_add_u64(x, u64(delta)))
}

// compare_exchange_i64 writes `desired` to `x` if it equals `expected`.
pub fn compare_exchange_i64(x &i64, expected i64, desired i64) bool {
	want := u64(expected)
	return compare_exchange_strong_u64(x, &want, u64(desired))
}
