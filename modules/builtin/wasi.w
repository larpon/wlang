// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$if @backend.wasm {
	// A module of the `wasm` backend calls `__wasi_<s>` for C fn `s`, see `ir.IRGen.shim`.
	wasi_preview1 :: $system_library 'wasi_snapshot_preview1'

	fn wasi_fd_write(fd int, iovs &void, iovs_len usize, nwritten &usize) int $foreign wasi_preview1 'fd_write'

	fn wasi_proc_exit(code int) $foreign wasi_preview1 'proc_exit'

	fn wasi_args_sizes_get(argc &usize, buf_size &usize) int $foreign wasi_preview1 'args_sizes_get'

	fn wasi_args_get(argv &void, buf &u8) int $foreign wasi_preview1 'args_get'

	fn wasi_environ_sizes_get(count &usize, buf_size &usize) int $foreign wasi_preview1 'environ_sizes_get'

	fn wasi_environ_get(environ &void, buf &u8) int $foreign wasi_preview1 'environ_get'

	fn wasi_clock_time_get(id u32, precision u64, time &u64) int $foreign wasi_preview1 'clock_time_get'

	fn wasi_poll_oneoff(subs &void, events &void, n usize, nevents &usize) int $foreign wasi_preview1 'poll_oneoff'

	// `wasm` backend generates these C fns as WebAssembly instructions.
	fn wasm_heap_base() usize $foreign libc '__wasm_heap_base'

	fn wasm_memory_size() usize $foreign libc '__wasm_memory_size'

	fn wasm_memory_grow(pages usize) isize $foreign libc '__wasm_memory_grow'

	fn wasm_memset(dest &void, c int, n isize) &void $foreign libc 'memset'

	fn wasm_memcpy(dest &void, src &void, n isize) &void $foreign libc 'memcpy'

	fn wasm_state() &WasiState $foreign libc '__wasm_state'

	c_wasi_page :: 65536 // bytes of a WebAssembly memory page
	c_wasi_classes :: 27 // number of block size classes, class `k` has blocks of `16 << k` bytes

	// WasiState is state of the C fns
	struct WasiState {
		heap_next  usize // address of free memory after all blocks, `0` before first block
		free_lists [27]usize // first free block of each size class, each free block contains address of next
		environ    &usize = nil // `NAME=value` strings of environment, ends with `0`
		errno      int
	}

	@[export: '__wasi_write']
	fn __wasi_write(fd int, buf &void, count usize) isize {
		done := usize(0)
		for done < count {
			iov := [2]usize{usize(buf) + done, count - done}
			n := usize(0)
			if wasi_fd_write(fd, &iov[0], 1, &n) != 0 {
				return -1
			}
			done += n
		}
		return isize(done)
	}

	@[export: '__wasi_puts']
	fn __wasi_puts(s &u8) int {
		__wasi_write(1, s, __wasi_strlen(s))
		nl := u8(10)
		__wasi_write(1, &nl, 1)
		return 0
	}

	@[export: '__wasi_exit']
	fn __wasi_exit(status int) {
		wasi_proc_exit(status)
	}

	// __wasi_wait waits `ns` nanoseconds of clock `CLOCK_MONOTONIC`.
	fn __wasi_wait(ns u64) {
		sub := [48]u8{}
		*&u32(&void(&sub[16])) = 1
		*&u64(&void(&sub[24])) = ns
		event := [32]u8{}
		n := usize(0)
		wasi_poll_oneoff(&sub[0], &event[0], 1, &n)
	}

	@[export: '__wasi_sleep']
	fn __wasi_sleep(seconds u32) u32 {
		__wasi_wait(u64(seconds) * 1000000000)
		return 0
	}

	// __wasi_nanosleep waits for time at `req`. `req` points to a `struct timespec` of two `isize`, like `time.timespec`.
	@[export: '__wasi_nanosleep']
	fn __wasi_nanosleep(req &isize, rem &isize) int {
		__wasi_wait(u64(req[0]) * 1000000000 + u64(req[1]))
		return 0
	}

	// __wasi_clock_gettime writes time of clock `clk` to `struct timespec` at `ts`. WASI uses Linux clock ids.
	@[export: '__wasi_clock_gettime']
	fn __wasi_clock_gettime(clk int, ts &isize) int {
		t := u64(0)
		if wasi_clock_time_get(u32(clk), 1, &t) != 0 {
			wasm_state().errno = 22
			return -1
		}
		ts[0] = isize(t / 1000000000)
		ts[1] = isize(t % 1000000000)
		return 0
	}

	@[export: '__wasi___errno_location']
	fn __wasi___errno_location() &int {
		return &wasm_state().errno
	}

	@[export: '__wasi_abs']
	fn __wasi_abs(x int) int {
		return if x < 0 { -x } else { x }
	}

	@[export: '__wasi_w_print_backtrace']
	fn __wasi_w_print_backtrace() {}

	@[export: '__wasi_w_mem_atomic_exchange_ptr']
	fn __wasi_w_mem_atomic_exchange_ptr(x &void, y &void) &void {
		old := *&usize(x)
		*&usize(x) = usize(y)
		return &void(old)
	}

	// __wasi_class returns size class of a block for `size` bytes and its 16 byte header.
	fn __wasi_class(size usize) int {
		k := 0
		for k < c_wasi_classes && (usize(16) << u32(k)) < size + 16 {
			k++
		}
		return k
	}

	// __wasi_heap_alloc returns `n` bytes of new memory at end of heap, or `0` if memory can not grow.
	fn __wasi_heap_alloc(n usize) usize {
		st := wasm_state()
		if st.heap_next == 0 {
			st.heap_next = wasm_heap_base()
		}
		p := (st.heap_next + 15) & ~usize(15)
		end := p + n
		have := wasm_memory_size() * c_wasi_page
		if end > have {
			if wasm_memory_grow((end - have + c_wasi_page - 1) / c_wasi_page) < 0 {
				return 0
			}
		}
		st.heap_next = end
		return p
	}

	// __wasi_malloc returns a block from free list of its size class, or from new memory. The 16 byte header of a
	// block contains its size class.
	@[export: '__wasi_malloc']
	fn __wasi_malloc(size usize) &void {
		k := __wasi_class(size)
		if k >= c_wasi_classes {
			return nil
		}
		st := wasm_state()
		p := st.free_lists[k]
		if p != 0 {
			st.free_lists[k] = *&usize(&void(p + 16))
		} else {
			p = __wasi_heap_alloc(usize(16) << u32(k))
			if p == 0 {
				return nil
			}
			*&u32(&void(p)) = u32(k)
		}
		return &void(p + 16)
	}

	@[export: '__wasi_free']
	fn __wasi_free(ptr &void) {
		if ptr == nil {
			return
		}
		p := usize(ptr) - 16
		k := int(*&u32(&void(p)))
		st := wasm_state()
		*&usize(ptr) = st.free_lists[k]
		st.free_lists[k] = p
	}

	@[export: '__wasi_calloc']
	fn __wasi_calloc(num usize, size usize) &void {
		p := __wasi_malloc(num * size)
		if p != nil {
			wasm_memset(p, 0, isize(num * size))
		}
		return p
	}

	@[export: '__wasi_realloc']
	fn __wasi_realloc(ptr &void, size usize) &void {
		if ptr == nil {
			return __wasi_malloc(size)
		}
		cap := (usize(16) << u32(*&u32(&void(usize(ptr) - 16)))) - 16
		if size <= cap {
			return ptr
		}
		q := __wasi_malloc(size)
		if q != nil {
			wasm_memcpy(q, ptr, isize(cap))
			__wasi_free(ptr)
		}
		return q
	}

	@[export: '__wasi_memcmp']
	fn __wasi_memcmp(a &void, b &void, n isize) int {
		pa := &u8(a)
		pb := &u8(b)
		for i := isize(0); i < n; i++ {
			if pa[i] != pb[i] {
				return int(pa[i]) - int(pb[i])
			}
		}
		return 0
	}

	@[export: '__wasi_memchr']
	fn __wasi_memchr(s &void, c int, n isize) &void {
		p := &u8(s)
		for i := isize(0); i < n; i++ {
			if p[i] == u8(c) {
				return &void(usize(s) + usize(i))
			}
		}
		return nil
	}

	@[export: '__wasi_strlen']
	fn __wasi_strlen(s &u8) usize {
		n := usize(0)
		for s[n] != 0 {
			n++
		}
		return n
	}

	@[export: '__wasi_getenv']
	fn __wasi_getenv(name &u8) &u8 {
		st := wasm_state()
		if st.environ == nil {
			count := usize(0)
			size := usize(0)
			if wasi_environ_sizes_get(&count, &size) != 0 {
				return nil
			}
			st.environ = &usize(__wasi_calloc(count + 1, 4))
			wasi_environ_get(st.environ, &u8(__wasi_malloc(size + 1)))
		}
		n := __wasi_strlen(name)
		for i := 0; st.environ[i] != 0; i++ {
			entry := &u8(&void(st.environ[i]))
			if __wasi_memcmp(entry, name, isize(n)) == 0 && entry[n] == `=` {
				return &u8(&void(usize(entry) + n + 1))
			}
		}
		return nil
	}

	// __wasi_args returns program arguments separated by `\n`, like `__program_args`.
	fn __wasi_args() string {
		argc := usize(0)
		size := usize(0)
		if wasi_args_sizes_get(&argc, &size) != 0 || argc == 0 || size == 0 {
			return ''
		}
		argv := __wasi_malloc(argc * 4)
		buf := &u8(__wasi_malloc(size))
		wasi_args_get(argv, buf)
		// each argument ends with a `0`
		for i in 0..size - 1 {
			if buf[i] == 0 {
				buf[i] = 10
			}
		}
		__wasi_free(argv)
		return string{
			str: buf
			len: u32(size - 1)
		}
	}
}
