// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

// The `async.sync` module provides channels (`chan T`, `<-`, `select`), `Semaphore` and `SpinLock`, atomics are in `async.atomic`.
// A program that uses `chan`, `<-` or `select` imports it implicitly.
$import time
$import async.atomic

libc :: $system_library 'libc'
$c libc {
	#include <pthread.h>
	#include <string.h>
	#include <errno.h>
	#include <semaphore.h>
}

// libpthread has the POSIX thread and semaphore functions, glibc < 2.34 does not have them in libc
libpthread :: $system_library 'libpthread'
$if @os.android {
	// bionic ship them in libc and has no `libpthread`
	$c libpthread {
		#include <pthread.h>
		#include <semaphore.h>
	}
} $else $if !@os.windows {
	$c libpthread {
		#include <pthread.h>
		#include <semaphore.h>
		$flag .ld -lpthread
	}
}

kernel32 :: $system_library 'kernel32'
$if @os.windows {
	$c kernel32 {
		#include <windows.h>
	}
}

fn c_pthread_mutex_init(m &void, attr &void) int $foreign libpthread 'pthread_mutex_init'

fn c_pthread_mutex_destroy(m &void) int $foreign libpthread 'pthread_mutex_destroy'

fn c_pthread_mutex_lock(m &void) int $foreign libpthread 'pthread_mutex_lock'

fn c_pthread_mutex_unlock(m &void) int $foreign libpthread 'pthread_mutex_unlock'

fn c_InitializeSRWLock(l &void) $foreign kernel32 'InitializeSRWLock'

fn c_AcquireSRWLockExclusive(l &void) $foreign kernel32 'AcquireSRWLockExclusive'

fn c_ReleaseSRWLockExclusive(l &void) $foreign kernel32 'ReleaseSRWLockExclusive'

fn c_strerror(errnum int) &u8 $foreign libc 'strerror'

fn c_errno_location() &int $foreign libc '__errno_location'

fn c_errno_bsd() &int $foreign libc '__error'

fn c_errno_android() &int $foreign libc '__errno'

fn c_errno_windows() &int $foreign libc '_errno'

fn errno() int {
	$if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return c_errno_bsd()[0]
	} $else $if @os.windows {
		return c_errno_windows()[0]
	} $else $if @os.android {
		return c_errno_android()[0]
	} $else {
		return c_errno_location()[0]
	}
}

// c_eintr is POSIX `EINTR`.
c_eintr :: 4

// c_eagain is POSIX `EAGAIN`.
c_eagain :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	35
} $else {
	11
}

// c_etimedout is POSIX `ETIMEDOUT`.
c_etimedout :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
	60
} $else $if @os.windows {
	138
} $else {
	110
}

// c_pthread_process_private is the macOS `PTHREAD_PROCESS_PRIVATE`.
c_pthread_process_private :: 2
c_wait_infinite :: u32(0xFFFFFFFF) // Win32 `INFINITE` timeout

fn c_sem_init(sem &void, pshared int, value u32) int $foreign libpthread 'sem_init'

fn c_sem_post(sem &void) int $foreign libpthread 'sem_post'

fn c_sem_wait(sem &void) int $foreign libpthread 'sem_wait'

fn c_sem_trywait(sem &void) int $foreign libpthread 'sem_trywait'

fn c_sem_timedwait(sem &void, abstime &void) int $foreign libpthread 'sem_timedwait'

fn c_sem_destroy(sem &void) int $foreign libpthread 'sem_destroy'

fn c_pthread_condattr_init(attr &void) int $foreign libpthread 'pthread_condattr_init'

fn c_pthread_condattr_setpshared(attr &void, pshared int) int $foreign libpthread 'pthread_condattr_setpshared'

fn c_pthread_condattr_destroy(attr &void) int $foreign libpthread 'pthread_condattr_destroy'

fn c_pthread_cond_init(cond &void, attr &void) int $foreign libpthread 'pthread_cond_init'

fn c_pthread_cond_signal(cond &void) int $foreign libpthread 'pthread_cond_signal'

fn c_pthread_cond_wait(cond &void, mutex &void) int $foreign libpthread 'pthread_cond_wait'

fn c_pthread_cond_timedwait(cond &void, mutex &void, abstime &void) int $foreign libpthread 'pthread_cond_timedwait'

fn c_pthread_cond_destroy(cond &void) int $foreign libpthread 'pthread_cond_destroy'

fn c_InitializeConditionVariable(cond &void) $foreign kernel32 'InitializeConditionVariable'

fn c_WakeConditionVariable(cond &void) $foreign kernel32 'WakeConditionVariable'

fn c_SleepConditionVariableSRW(cond &void, srw &void, millis u32, flags u32) i32 $foreign kernel32 'SleepConditionVariableSRW'

fn c_GetSystemTimeAsFileTime(ft &FileTime) $foreign kernel32 'GetSystemTimeAsFileTime'

// FileTime is the Win32 `FILETIME`.
struct FileTime {
	dwLowDateTime  u32
	dwHighDateTime u32
}

fn c_ANNOTATE_RWLOCK_CREATE(lock &void) $foreign libc 'ANNOTATE_RWLOCK_CREATE'

fn c_ANNOTATE_RWLOCK_ACQUIRED(lock &void, is_w i32) $foreign libc 'ANNOTATE_RWLOCK_ACQUIRED'

fn c_ANNOTATE_RWLOCK_RELEASED(lock &void, is_w i32) $foreign libc 'ANNOTATE_RWLOCK_RELEASED'

fn c_ANNOTATE_RWLOCK_DESTROY(lock &void) $foreign libc 'ANNOTATE_RWLOCK_DESTROY'

fn cpanic(res int) {
	panic(cstring_to_wstring(c_strerror(res)))
}

fn cpanic_errno() {
	cpanic(errno())
}

fn should_be_zero(res int) {
	if res != 0 {
		cpanic(res)
	}
}

// SpinLock is a mutual exclusion lock that busy-waits (spins) when locked.
// When one thread holds the lock, any other thread attempting to acquire it
// will loop repeatedly until the lock becomes available.
pub struct SpinLock {
	locked  u8 // Lock state: 0 = unlocked, 1 = locked
	padding [63]u8 // Cache line padding (fills to 64 bytes total)
}

// new_spin_lock creates and returns a new SpinLock instance initialized to unlocked state.
pub fn new_spin_lock() &SpinLock {
	the_lock := &SpinLock{
		locked: 0
	}

	// Ensure initialization visibility across threads
	atomic.thread_fence(atomic.c_memory_order_release)
	$if @d.valgrind {
		c_ANNOTATE_RWLOCK_CREATE(&the_lock.locked)
	}
	return the_lock
}

// lock acquires the spin lock. If the lock is currently held by another thread,
// this function will spin (busy-wait) until the lock becomes available.
@[inline]
pub fn (s &SpinLock) lock() {
	// Expected value starts as unlocked (0)
	expected := u8(0)
	spin_count := 0
	max_spins := 100
	base_delay :: 100 // nanosecond
	max_delay := 10000 // nanoseconds (10μs)

	// Busy-wait until lock is acquired
	for {
		// Attempt atomic compare-and-swap:
		// Succeeds if current value matches expected (0),
		// then swaps to locked (1)
		if atomic.compare_exchange_weak_byte(&s.locked, &expected, 1) {
			$if @d.valgrind {
				c_ANNOTATE_RWLOCK_ACQUIRED(&s.locked, 1) // 1 = write lock
			}

			// Prevent critical section reordering
			atomic.thread_fence(atomic.c_memory_order_acquire)
			return
		}

		spin_count++
		// Exponential backoff after max_spins
		if spin_count > max_spins {
			// Calculate delay with cap: 100ns to 10μs
			exponent := int_min(spin_count / max_spins, 10)
			delay :: int_min(base_delay * (1 << exponent), max_delay)
			time.sleep(delay * time.nanosecond)
		} else {
			// Reduce power/bus contention during spinning
			atomic.cpu_relax()
		}

		expected = 0
	}
}

// try_lock try to lock the spin lock instance and return immediately.
// If the spin lock was already locked, it will return false.
@[inline]
pub fn (s &SpinLock) try_lock() bool {
	// First do a relaxed load to check if lock is free in order to prevent
	// unnecessary cache misses if someone does while(!try_lock())
	// TODO: make a `relaxed` load
	if atomic.load_byte(&s.locked) == 0 {
		expected := u8(0)
		if atomic.compare_exchange_weak_byte(&s.locked, &expected, 1) {
			$if @d.valgrind {
				c_ANNOTATE_RWLOCK_ACQUIRED(&s.locked, 1)
			}
			atomic.thread_fence(atomic.c_memory_order_acquire)
			return true
		}
	}
	return false
}

// unlock releases the spin lock, making it available to other threads.
// IMPORTANT: Must only be called by the thread that currently holds the lock.
@[inline]
pub fn (s &SpinLock) unlock() {
	$if @d.valgrind {
		c_ANNOTATE_RWLOCK_RELEASED(&s.locked, 1) // 1 = write lock
	}

	// Ensure critical section completes before release
	atomic.thread_fence(atomic.c_memory_order_release)

	// Atomically reset to unlocked state
	atomic.store_byte(&s.locked, 0)
}

// destroy frees the resources associated with the spin lock instance.
pub fn (s &SpinLock) destroy() {
	$if @d.valgrind {
		c_ANNOTATE_RWLOCK_DESTROY(&s.locked)
	}
}

// Semaphore is a counting semaphore.
//
// `sem_t` (`sem`) on Linux and the BSDs.
//
// MacOSX has no unnamed semaphores and no `timed_wait()` at all
// so we emulate the behaviour with other devices: `pthread_mutex_t` (`mtx`), `pthread_cond_t` (`cond`) and `count`.
//
// Windows uses an `SRWLOCK` (`mtx`), a `CONDITION_VARIABLE` (`cond`) and `count`.
//
// NOTE: the C types are opaque, their storage is sized to hold them on every supported platform
pub struct Semaphore {
	sem   [4]u64 // C `sem_t`
	mtx   [8]u64 // C `pthread_mutex_t` / `SRWLOCK`
	cond  [6]u64 // C `pthread_cond_t` / `CONDITION_VARIABLE`
	count u32
}

// CondAttr is the macOS `pthread_condattr_t` storage of `Semaphore.init`.
struct CondAttr {
	attr [8]u64
}

// new_semaphore creates a new initialised Semaphore instance on the heap, and returns a pointer to it.
// The initial counter value of the semaphore is 0.
@[inline]
pub fn new_semaphore() &Semaphore {
	return new_semaphore_init(0)
}

// new_semaphore_init creates a new initialised Semaphore instance on the heap, and returns a pointer to it.
// The `n` parameter can be used to set the initial counter value of the semaphore.
pub fn new_semaphore_init(n u32) &Semaphore {
	sem := &Semaphore{}
	sem.init(n)
	return sem
}

// init initialises the Semaphore instance with `n` as its initial counter value.
// It should be called once before the semaphore is used, since it creates the associated
// resources needed for the semaphore to work properly.
@[inline]
pub fn (sem &Semaphore) init(n u32) {
	$if @os.macos || @os.ios {
		atomic.store_u32(&sem.count, n)
		should_be_zero(c_pthread_mutex_init(&sem.mtx, nil))
		attr := CondAttr{}
		should_be_zero(c_pthread_condattr_init(&attr.attr))
		c_pthread_condattr_setpshared(&attr.attr, c_pthread_process_private)
		c_pthread_cond_init(&sem.cond, &attr.attr)
		c_pthread_condattr_destroy(&attr.attr)
	} $else $if @os.windows {
		atomic.store_u32(&sem.count, n)
		c_InitializeSRWLock(&sem.mtx)
		c_InitializeConditionVariable(&sem.cond)
	} $else {
		c_sem_init(&sem.sem, 0, n)
	}
}

// post increases/unlocks the counter of the semaphore by 1.
// If the resulting counter value is > 0, and if there is another thread waiting
// on the semaphore, the waiting thread will decrement the counter by 1
// (locking the semaphore), and then will continue running. See also .wait().
@[inline]
pub fn (sem &Semaphore) post() {
	$if @os.macos || @os.ios {
		c := atomic.load_u32(&sem.count)
		for c > 1 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c + 1) {
				return
			}
		}

		c_pthread_mutex_lock(&sem.mtx)
		c = atomic.fetch_add_u32(&sem.count, 1)
		if c == 0 {
			c_pthread_cond_signal(&sem.cond)
		}
		c_pthread_mutex_unlock(&sem.mtx)
	} $else $if @os.windows {
		c := atomic.load_u32(&sem.count)
		for c > 1 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c + 1) {
				return
			}
		}
		c_AcquireSRWLockExclusive(&sem.mtx)
		c = atomic.fetch_add_u32(&sem.count, 1)
		if c == 0 {
			c_WakeConditionVariable(&sem.cond)
		}
		c_ReleaseSRWLockExclusive(&sem.mtx)
	} $else {
		c_sem_post(&sem.sem)
	}
}

// wait will just decrement the semaphore count, if it was positive.
// It it was not positive, it will waits for the semaphore count to reach a positive number.
// When that happens, it will decrease the semaphore count (lock the semaphore), and will return.
// In effect, it allows you to block threads, until the semaphore, is posted by another thread.
// See also .post().
pub fn (sem &Semaphore) wait() {
	$if @os.macos || @os.ios {
		c := atomic.load_u32(&sem.count)
		for c > 0 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
				return
			}
		}

		c_pthread_mutex_lock(&sem.mtx)
		c = atomic.load_u32(&sem.count)
		outer: for {
			if c == 0 {
				c_pthread_cond_wait(&sem.cond, &sem.mtx)
				c = atomic.load_u32(&sem.count)
			}
			for c > 0 {
				if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
					if c > 1 {
						c_pthread_cond_signal(&sem.cond)
					}
					break outer
				}
			}
		}
		c_pthread_mutex_unlock(&sem.mtx)
	} $else $if @os.windows {
		c := atomic.load_u32(&sem.count)
		for c > 0 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
				return
			}
		}
		c_AcquireSRWLockExclusive(&sem.mtx)
		c = atomic.load_u32(&sem.count)
		outer: for {
			if c == 0 {
				c_SleepConditionVariableSRW(&sem.cond, &sem.mtx, c_wait_infinite, 0)
				c = atomic.load_u32(&sem.count)
			}
			for c > 0 {
				if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
					if c > 1 {
						c_WakeConditionVariable(&sem.cond)
					}
					break outer
				}
			}
		}
		c_ReleaseSRWLockExclusive(&sem.mtx)
	} $else {
		for {
			if c_sem_wait(&sem.sem) == 0 {
				return
			}
			e :: errno()
			match e {
				c_eintr {
					continue // interrupted by signal
				}
				else {
					cpanic_errno()
				}
			}
		}
	}
}

// try_wait tries to decrease the semaphore count by 1, if it was positive.
// If it succeeds in that, it returns true, otherwise it returns false.
// try_wait should return as fast as possible so error handling is only
// done when debugging.
pub fn (sem &Semaphore) try_wait() bool {
	$if @os.macos || @os.ios || @os.windows {
		c := atomic.load_u32(&sem.count)
		for c > 0 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
				return true
			}
		}
		return false
	} $else {
		$if !@d.debug {
			return c_sem_trywait(&sem.sem) == 0
		} $else {
			if c_sem_trywait(&sem.sem) != 0 {
				e :: errno()
				match e {
					c_eagain {
						return false
					}
					else {
						cpanic_errno()
					}
				}
			}
			return true
		}
	}
}

// timed_wait is similar to .wait(), but it also accepts a timeout duration,
// thus it can return false early, if the timeout passed before the semaphore was posted.
pub fn (sem &Semaphore) timed_wait(timeout time.Duration) bool {
	$if @os.macos || @os.ios {
		c := atomic.load_u32(&sem.count)
		for c > 0 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
				return true
			}
		}
		c_pthread_mutex_lock(&sem.mtx)
		t_spec := timeout.timespec()
		res := 0
		c = atomic.load_u32(&sem.count)
		outer: for {
			if c == 0 {
				res = c_pthread_cond_timedwait(&sem.cond, &sem.mtx, &t_spec)
				if res == c_etimedout {
					break outer
				}
				c = atomic.load_u32(&sem.count)
			}
			for c > 0 {
				if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
					if c > 1 {
						c_pthread_cond_signal(&sem.cond)
					}
					break outer
				}
			}
		}
		c_pthread_mutex_unlock(&sem.mtx)
		return res == 0
	} $else $if @os.windows {
		c := atomic.load_u32(&sem.count)
		for c > 0 {
			if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
				return true
			}
		}
		ft_start := FileTime{}
		c_GetSystemTimeAsFileTime(&ft_start)
		time_end :: ((u64(ft_start.dwHighDateTime) << 32) | ft_start.dwLowDateTime) + u64(timeout / (100 * time.nanosecond))
		t_ms := u32(timeout.sys_milliseconds())
		c_AcquireSRWLockExclusive(&sem.mtx)
		res := i32(0)
		c = atomic.load_u32(&sem.count)
		outer: for {
			if c == 0 {
				res = c_SleepConditionVariableSRW(&sem.cond, &sem.mtx, t_ms, 0)
				if res == 0 {
					break outer
				}
				c = atomic.load_u32(&sem.count)
			}
			for c > 0 {
				if atomic.compare_exchange_weak_u32(&sem.count, &c, c - 1) {
					if c > 1 {
						c_WakeConditionVariable(&sem.cond)
					}
					break outer
				}
			}
			c_GetSystemTimeAsFileTime(&ft_start)
			time_now := ((u64(ft_start.dwHighDateTime) << 32) | ft_start.dwLowDateTime) // in 100ns
			if time_now > time_end {
				break outer // timeout exceeded
			}
			t_ms = u32((time_end - time_now) / 10000)
		}
		c_ReleaseSRWLockExclusive(&sem.mtx)
		return res != 0
	} $else {
		t_spec := timeout.timespec()
		for {
			if c_sem_timedwait(&sem.sem, &t_spec) == 0 {
				return true
			}
			e := errno()
			match e {
				c_eintr {
					continue // interrupted by signal
				}
				c_etimedout {
					break
				}
				else {
					cpanic(e)
				}
			}
		}
		return false
	}
}

// destroy frees the resources associated with the Semaphore instance.
// NOTE: the semaphore instance itself is not freed.
pub fn (sem &Semaphore) destroy() {
	$if @os.macos || @os.ios {
		should_be_zero(c_pthread_cond_destroy(&sem.cond))
		should_be_zero(c_pthread_mutex_destroy(&sem.mtx))
	} $else $if @os.windows {
		// nothing to do
	} $else {
		should_be_zero(c_sem_destroy(&sem.sem))
	}
}

$load './channels.w'
