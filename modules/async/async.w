// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `async` module provide OS threads and locking primitives.
//
// On Linux / macOS / the BSDs async uses POSIX threads (`pthread_*`).
// On Windows async uses Win32 thread + reader/writer lock API (`kernel32`).
//
// The `spawn <call>` language construct use this module.
//
// NOTE: only the C backend starts real threads. The bytecode VM runs a `spawn`ed call where it
// stands and hands back a finished `thread`, so nothing here ever blocks on it.
$import mem
$import time

libc :: $system_library 'libc'
$c libc {
	#include <pthread.h>
	#include <unistd.h>
	#include <sched.h>
	#include <stdatomic.h>
}

// libpthread has the POSIX thread and semaphore functions, glibc < 2.34 does not have them in libc
libpthread :: $system_library 'libpthread'
$if @os.android {
	// bionic ship them in libc and has no `libpthread`
	$c libpthread {
		#include <pthread.h>
	}
} $else $if !@os.windows {
	$c libpthread {
		#include <pthread.h>
		$flag .ld -lpthread
	}
}

kernel32 :: $system_library 'kernel32'
$if @os.windows {
	$c kernel32 {
		#include <windows.h>
		#include <stdatomic.h>
	}
}

// c_opaque_lock_size is a number of bytes reserved for the platform lock object
//
// The POSIX types are opaque and differ per libc/architecture:
// * `pthread_mutex_t`  is 40 bytes on Linux/x86_64, 48 on Linux/aarch64 and 64 on macOS
// * `pthread_rwlock_t` is 56 bytes on Linux/x86_64 and 200 on macOS
//
// Rather than tracking every combination we just allocate one sized big enough.
//
// On Windows an `SRWLOCK` is a single pointer, but the same block is used for uniformity.
c_opaque_lock_size :: u64(256)

// c_wait_infinite is the Win32 `INFINITE` timeout.
c_wait_infinite :: u32(0xFFFFFFFF)

// c_sc_nprocessors_onln is the POSIX `_SC_NPROCESSORS_ONLN` `sysconf` key (differs per libc).
c_sc_nprocessors_onln :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	58
} $else $if @os.android {
	0x61
} $else {
	84
}

// c_all_processor_groups is the Win32 `ALL_PROCESSOR_GROUPS` constant.
c_all_processor_groups :: u16(0xFFFF)

// ---------------------------------------------------------------------------
// POSIX (libc / pthreads)
// ---------------------------------------------------------------------------

fn c_pthread_create(thread &usize, attr &void, start &void, arg &void) int $foreign libpthread 'pthread_create'

$if @os.macos || @os.ios || @os.freebsd || @os.openbsd || @os.netbsd || @os.dragonfly || @os.wasm32_emcc {
	alias PthreadT = &void
} $else {
	alias PthreadT = usize
}

fn c_pthread_join(thread PthreadT, retval &ValueOut) int $foreign libpthread 'pthread_join'

fn c_pthread_detach(thread PthreadT) int $foreign libpthread 'pthread_detach'

fn c_pthread_self() PthreadT $foreign libpthread 'pthread_self'

fn c_pthread_mutex_init(m &void, attr &void) int $foreign libpthread 'pthread_mutex_init'

fn c_pthread_mutex_destroy(m &void) int $foreign libpthread 'pthread_mutex_destroy'

fn c_pthread_mutex_lock(m &void) int $foreign libpthread 'pthread_mutex_lock'

fn c_pthread_mutex_trylock(m &void) int $foreign libpthread 'pthread_mutex_trylock'

fn c_pthread_mutex_unlock(m &void) int $foreign libpthread 'pthread_mutex_unlock'

fn c_pthread_rwlock_init(l &void, attr &void) int $foreign libpthread 'pthread_rwlock_init'

fn c_pthread_rwlock_destroy(l &void) int $foreign libpthread 'pthread_rwlock_destroy'

fn c_pthread_rwlock_rdlock(l &void) int $foreign libpthread 'pthread_rwlock_rdlock'

fn c_pthread_rwlock_tryrdlock(l &void) int $foreign libpthread 'pthread_rwlock_tryrdlock'

fn c_pthread_rwlock_wrlock(l &void) int $foreign libpthread 'pthread_rwlock_wrlock'

fn c_pthread_rwlock_trywrlock(l &void) int $foreign libpthread 'pthread_rwlock_trywrlock'

fn c_pthread_rwlock_unlock(l &void) int $foreign libpthread 'pthread_rwlock_unlock'

fn c_sched_yield() int $foreign libc 'sched_yield'

fn c_sysconf(name int) isize $foreign libc 'sysconf' // C `long`

// ---------------------------------------------------------------------------
// Win32 (kernel32)
// ---------------------------------------------------------------------------

fn c_CreateThread(attrs &void, stack_size usize, start &void, arg &void, flags u32, id_out &u32) &void $foreign kernel32 'CreateThread'

fn c_WaitForSingleObject(handle &void, millis u32) u32 $foreign kernel32 'WaitForSingleObject'

fn c_CloseHandle(handle &void) int $foreign kernel32 'CloseHandle'

fn c_GetCurrentThreadId() u32 $foreign kernel32 'GetCurrentThreadId'

fn c_InitializeSRWLock(l &void) $foreign kernel32 'InitializeSRWLock'

fn c_AcquireSRWLockExclusive(l &void) $foreign kernel32 'AcquireSRWLockExclusive'

fn c_TryAcquireSRWLockExclusive(l &void) u8 $foreign kernel32 'TryAcquireSRWLockExclusive'

fn c_ReleaseSRWLockExclusive(l &void) $foreign kernel32 'ReleaseSRWLockExclusive'

fn c_AcquireSRWLockShared(l &void) $foreign kernel32 'AcquireSRWLockShared'

fn c_TryAcquireSRWLockShared(l &void) u8 $foreign kernel32 'TryAcquireSRWLockShared'

fn c_ReleaseSRWLockShared(l &void) $foreign kernel32 'ReleaseSRWLockShared'

fn c_GetActiveProcessorCount(group u16) u32 $foreign kernel32 'GetActiveProcessorCount'

fn c_SwitchToThread() int $foreign kernel32 'SwitchToThread'

// ValueOut receives a C `void **` (out) parameter (`pthread_join` exit value).
struct ValueOut {
	p &void
}

// ThreadId identifies a running thread. It is unique among *live* threads.
// OSes can reuse the thread ids that has finished and been joined.
pub alias ThreadId = u64

// Handle is `pthread_t` on POSIX and a Win32 `HANDLE` on Windows, both of which fit in a `usize`.
// NOTE: a zero handle means "no thread".
pub struct Handle {
	h usize
}

// is_nil returns `true` when `h` refers to no thread at all.
pub fn (h Handle) is_nil() bool {
	return h.h == 0
}

// __thread_start starts an OS thread running `entry(arg)` and returns its handle.
//
// `entry` must be a pointer to a function taking one `&void` and returning a `&void`.
// `arg` is handed to `entry` unchanged and must stay alive until the thread finishes.
// __thread_start returns a "nil" `Handle` if the OS refused to create a thread
// NOTE: used by `spawn`.
pub fn __thread_start(entry &void, arg &void) Handle {
	$if @os.windows {
		handle :: c_CreateThread(nil, usize(0), entry, arg, u32(0), nil)
		return Handle{h: usize(handle)}
	} $else {
		tid := usize(0)
		if c_pthread_create(&tid, nil, entry, arg) != 0 {
			return Handle{h: usize(0)}
		}
		return Handle{h: tid}
	}
}

// __thread_join blocks until the thread `h` finishes and returns the pointer it exited with.
//
// On Windows the exit value is *not* carried by the OS handle (a Win32 thread procedure returns a 32 bit code)
// Callers are responsible for reading the result out of the argument block it passed to `__thread_start`
// (`spawn` handles this automatically on every platform)
pub fn __thread_join(h Handle) &void {
	if h.h == 0 {
		return nil
	}
	$if @os.windows {
		c_WaitForSingleObject(&void(h.h), c_wait_infinite)
		c_CloseHandle(&void(h.h))
		return nil
	} $else {
		out := ValueOut{}
		if c_pthread_join(PthreadT(h.h), &out) != 0 {
			return nil
		}
		return out.p
	}
}

// __thread_detach releases the OS resources of `h` when it is finished
//
// A detached thread can no longer be joined and return values are lost
pub fn __thread_detach(h Handle) {
	if h.h == 0 {
		return
	}
	$if @os.windows {
		c_CloseHandle(&void(h.h))
	} $else {
		c_pthread_detach(PthreadT(h.h))
	}
}

// thread_id returns the id of the *calling* thread.
pub fn thread_id() ThreadId {
	$if @os.windows {
		return ThreadId(c_GetCurrentThreadId())
	} $else {
		return ThreadId(u64(usize(c_pthread_self())))
	}
}

// nr_cpus returns the number of processors currently available, or `1` it can not be determined.
pub fn nr_cpus() int {
	$if @os.windows {
		n :: int(c_GetActiveProcessorCount(c_all_processor_groups))
		return if n > 0 { n } else { 1 }
	} $else {
		n :: int(c_sysconf(c_sc_nprocessors_onln))
		return if n > 0 { n } else { 1 }
	}
}

// yield gives up the rest of the calling thread's time slice
pub fn yield() {
	$if @os.windows {
		c_SwitchToThread()
	} $else {
		c_sched_yield()
	}
}

// Thread is the returned value of `spawn <call>`
//
// `thread T` in W source code:
//
// ```w
// t := spawn compute(1, 2)   // `t` is of type `thread int` if `compute` returns an `int`
// sum := t.wait()            // blocks, then yields the `int`
// ```
//
// `thread` must be waited for or detached, otherwise the OS thread resource will leak
pub struct Thread.<$T> {
	h   usize // OS thread handle (`pthread_t` / Win32 `HANDLE`), 0 = no thread
	ret &$T // heap memory, the thread should write call return value into
}

// wait waits for the thread `t` to finish and returns the value the call returned.
// NOTE: waiting twice on the same thread is currently undefined behavior
pub fn (t Thread.<$T>) wait() $T {
	__thread_join(Handle{h: t.h})
	r :: *t.ret
	$if @backend.c {
		// The bytecode VM runs a `spawn`ed call at the `spawn` itself, so the result is in
		// VM memory and the VM releases it. Only the C backend allocated one here.
		mem.free(&void(t.ret))
	}
	return r
}

// detach detaches `t` and let it run to completion on its own
// NOTE: the return value is discarded and `thread` can no longer be waited for
pub fn (t Thread.<$T>) detach() {
	__thread_detach(Handle{h: t.h})
}

// id returns the `ThreadId` of the spawned thread.
pub fn (t Thread.<$T>) id() ThreadId {
	return ThreadId(u64(t.h))
}

// VoidThread is the handle of a `spawn <call>` if called function returns nothing/void.
//
// It is of type `thread` in W source:
//
// ```w
// t := spawn log_line('hi')  // `log_line` returns nothing, so `t` is a `thread`
// t.wait()                   // blocks until it is done
// ```
pub struct VoidThread {
	h usize // the OS thread handle (`pthread_t` / Win32 `HANDLE`), 0 = no thread
}

// wait waits for the thread `t` to finish.
pub fn (t VoidThread) wait() {
	__thread_join(Handle{h: t.h})
}

// detach detaches `t` and let it run to completion on its own
// NOTE: `thread` can no longer be waited for
pub fn (t VoidThread) detach() {
	__thread_detach(Handle{h: t.h})
}

// id returns the `ThreadId` of the spawned thread.
pub fn (t VoidThread) id() ThreadId {
	return ThreadId(u64(t.h))
}

// wait waits for every thread in the array, in order, and returns their values:
//
// ```w
// ts := []thread int{}
// for i in 0 .. 4 {
//   ts << spawn compute(i)
// }
// sums := ts.wait()
// ```
pub fn (ts []Thread.<$T>) wait() []$T {
	out := []$T{cap: ts.len}
	for i in 0..ts.len {
		out << ts[i].wait()
	}
	return out
}

// wait waits for every thread in `ts` to finish, in order.
pub fn (ts []VoidThread) wait() {
	for i in 0..ts.len {
		ts[i].wait()
	}
}

// detach detaches every thread in `ts`.
pub fn (ts []Thread.<$T>) detach() {
	for i in 0..ts.len {
		ts[i].detach()
	}
}

// detach detaches every thread in `ts`.
pub fn (ts []VoidThread) detach() {
	for i in 0..ts.len {
		ts[i].detach()
	}
}

// Mutex is a mutual exclusion lock
//
// `pthread_mutex_t` on POSIX
// `SRWLOCK` on Windows
//
// A `Mutex` must be created with `make_mutex()` and released with `destroy()`:
//
// ```w
// m := async.make_mutex()
// m.lock()
// // ... mutex protected code here ...
// m.unlock()
// m.destroy()
// ```
//
// NOTE: a POSIX mutex that is locked twice from the same thread will deadlock :/
pub struct Mutex {
	ptr       &void
	allocator mem.Allocator // `ptr` is allocated via this, so `destroy()` can free via the same allocator
}

// make_mutex makes an unlocked `Mutex`. The `Mutex` itself is stack allocated. internals are allocated with `a` (or `context.@allocator`).
pub fn make_mutex(a mem.Allocator) Mutex {
	alloc :: __pick_allocator(a, context.@allocator)
	p :: alloc.alloc(c_opaque_lock_size)
	$if @os.windows {
		c_InitializeSRWLock(p)
	} $else {
		c_pthread_mutex_init(p, nil)
	}
	return Mutex{
		ptr:       p
		allocator: alloc
	}
}

// lock locks `m`. lock will block until the thread owns the mutex
pub fn (m Mutex) lock() {
	$if @os.windows {
		c_AcquireSRWLockExclusive(m.ptr)
	} $else {
		c_pthread_mutex_lock(m.ptr)
	}
}

// try_lock tries to lock the mutex *without* blocking.
// try_lock returns `true` if the lock was acquired.
pub fn (m Mutex) try_lock() bool {
	$if @os.windows {
		return c_TryAcquireSRWLockExclusive(m.ptr) != u8(0)
	} $else {
		return c_pthread_mutex_trylock(m.ptr) == 0
	}
}

// unlock unlocks mutex `m`.
// NOTE: Only the owning thread should unlock it
pub fn (m Mutex) unlock() {
	$if @os.windows {
		c_ReleaseSRWLockExclusive(m.ptr)
	} $else {
		c_pthread_mutex_unlock(m.ptr)
	}
}

// destroy destorys the mutex `m` and free up the memory it occupies.
// NOTE: a destroyed mutex must not be locked, and must not be used afterwards
pub fn (m Mutex) destroy() {
	if m.ptr == nil {
		return
	}
	$if !@os.windows {
		c_pthread_mutex_destroy(m.ptr)
	}
	m.allocator.free(m.ptr)
}

// RwMutex is a reader/writer lock for any number of concurrent readers, or a single writer.
//
// Uses `pthread_rwlock_t` on POSIX
// Uses `SRWLOCK` on Windows
pub struct RwMutex {
	ptr       &void
	allocator mem.Allocator // `ptr` is allocated via this, so `destroy()` can free via the same allocator
}

// make_rwmutex makes an unlocked `RwMutex`. `RwMutex` itself is stack allocated, internals are allocated with `a` (or `context.@allocator`).
pub fn make_rwmutex(a mem.Allocator) RwMutex {
	alloc :: __pick_allocator(a, context.@allocator)
	p :: alloc.alloc(c_opaque_lock_size)
	$if @os.windows {
		c_InitializeSRWLock(p)
	} $else {
		c_pthread_rwlock_init(p, nil)
	}
	return RwMutex{
		ptr:       p
		allocator: alloc
	}
}

// rlock locks `l` for reading. rlock will block if a writer has already locked it
pub fn (l RwMutex) rlock() {
	$if @os.windows {
		c_AcquireSRWLockShared(l.ptr)
	} $else {
		c_pthread_rwlock_rdlock(l.ptr)
	}
}

// try_rlock tries to lock `l` for reading *without* blocking.
// try_rlock returns `true` if the lock was acquired.
pub fn (l RwMutex) try_rlock() bool {
	$if @os.windows {
		return c_TryAcquireSRWLockShared(l.ptr) != u8(0)
	} $else {
		return c_pthread_rwlock_tryrdlock(l.ptr) == 0
	}
}

// runlock unlocks the *read* lock on `l`.
pub fn (l RwMutex) runlock() {
	$if @os.windows {
		c_ReleaseSRWLockShared(l.ptr)
	} $else {
		c_pthread_rwlock_unlock(l.ptr)
	}
}

// wlock locks `l` for writing. wlock will block until no readers or writers hold any locks to `l`
pub fn (l RwMutex) wlock() {
	$if @os.windows {
		c_AcquireSRWLockExclusive(l.ptr)
	} $else {
		c_pthread_rwlock_wrlock(l.ptr)
	}
}

// try_wlock tries to lock `l` for writing *without* blocking.
// try_wlock returns `true` if the lock was acquired.
pub fn (l RwMutex) try_wlock() bool {
	$if @os.windows {
		return c_TryAcquireSRWLockExclusive(l.ptr) != u8(0)
	} $else {
		return c_pthread_rwlock_trywrlock(l.ptr) == 0
	}
}

// wunlock unlocks the *write* lock on `l`.
pub fn (l RwMutex) wunlock() {
	$if @os.windows {
		c_ReleaseSRWLockExclusive(l.ptr)
	} $else {
		c_pthread_rwlock_unlock(l.ptr)
	}
}

// destroy destroys the lock `l` and free up the memory it occupies.
// NOTE: a destroyed lock must not be held, and must not be used afterwards
pub fn (l RwMutex) destroy() {
	if l.ptr == nil {
		return
	}
	$if !@os.windows {
		c_pthread_rwlock_destroy(l.ptr)
	}
	l.allocator.free(l.ptr)
}

// c_waitgroup_counter_size is size in bytes of the shared `WaitGroup` counter (an `i64`).
c_waitgroup_counter_size :: u64(8)

// WaitGroup waits for, a number of, threads to finish.
//
// Call `add(n)` to add to the group *before* `spawn`ing.
// Call `done()` from each thread on completion
// Call `wait()` to block until the counter reaches zero:
//
// ```w
// wg := async.make_waitgroup()
// wg.add(2)
// t1 := spawn worker(wg)
// t2 := spawn worker(wg)
// wg.wait()
// t1.wait()
// t2.wait()
// wg.destroy()
// ```
//
// NOTE: `wait()` currently poll with a short `time.sleep` instead of using a condition variable.
// For now it keep the module free of `pthread_cond_t` / layout assumptions etc. this may change at some point.
pub struct WaitGroup {
	mu      Mutex
	counter &void
}

// make_waitgroup makes a `WaitGroup` with a counter of zero. The `WaitGroup` itself is stack allocated, internals are allocated with `a` (or `context.@allocator`).
pub fn make_waitgroup(a mem.Allocator) WaitGroup {
	mu :: make_mutex(a)
	counter :: mu.allocator.alloc(c_waitgroup_counter_size)
	mem.memset(counter, 0, isize(c_waitgroup_counter_size))
	return WaitGroup{
		mu:      mu
		counter: counter
	}
}

// count returns the number of tasks `wg` has ongoing tasks/work.
pub fn (wg WaitGroup) count() i64 {
	wg.mu.lock()
	n :: $to.<i64>(wg.counter)
	wg.mu.unlock()
	return n
}

// add adds `delta`, which may be negative, to `wg`'s task count.
// NOTE: the count never goes below zero
pub fn (wg WaitGroup) add(delta i64) {
	wg.mu.lock()
	n := $to.<i64>(wg.counter) + delta
	if n < 0 {
		n = 0
	}
	p := &i64(wg.counter)
	*p = n
	wg.mu.unlock()
}

// done marks one of `wg`'s tasks as finished.
pub fn (wg WaitGroup) done() {
	wg.add(i64(-1))
}

// wait waits for `wg`'s task count to reach zero.
pub fn (wg WaitGroup) wait() {
	for {
		if wg.count() <= i64(0) {
			return
		}
		time.sleep(time.millisecond)
	}
}

// destroy destroys `wg` and free up the memory it occupies.
// NOTE: a destroyed `WaitGroup` must not be used afterwards
pub fn (wg WaitGroup) destroy() {
	if wg.counter != nil {
		wg.mu.allocator.free(wg.counter)
	}
	wg.mu.destroy()
}

// c_once_flag_size is size in bytes of the shared `Once` flag (an `int`).
c_once_flag_size :: u64(4)

// Once run a piece of work *exactly once*
//
// ```w
// o := async.make_once()
// if o.enter() {
//   // ... runs on exactly one thread ...
// }
// ```
pub struct Once {
	mu   Mutex
	flag &void
}

// make_once makes an unfired `Once`. The `Once` itself is stack allocated, internals are allocated with `a` (or `context.@allocator`).
pub fn make_once(a mem.Allocator) Once {
	mu :: make_mutex(a)
	flag :: mu.allocator.alloc(c_once_flag_size)
	mem.memset(flag, 0, isize(c_once_flag_size))
	return Once{
		mu:   mu
		flag: flag
	}
}

// enter returns `true` on the first call only. enter returns `false` on every later call
pub fn (o Once) enter() bool {
	o.mu.lock()
	first :: $to.<int>(o.flag) == 0
	if first {
		p := &int(o.flag)
		*p = 1
	}
	o.mu.unlock()
	return first
}

// done returns `true` once `enter()` has been called on `o`.
pub fn (o Once) done() bool {
	o.mu.lock()
	fired :: $to.<int>(o.flag) != 0
	o.mu.unlock()
	return fired
}

// destroy destroys `o` and free up the memory it occupies.
// NOTE: a destroyed `Once` must not be used afterwards
pub fn (o Once) destroy() {
	if o.flag != nil {
		o.mu.allocator.free(o.flag)
	}
	o.mu.destroy()
}
