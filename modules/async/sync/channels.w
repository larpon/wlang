// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module originally contributed by Uwe Krûger see examples/ports/v/LICENSE

$import async.atomic
$import mem
$import rand
$import time

spinloops :: u32(750)
spinloops_sem :: u32(4000)

enum BufferElemStat {
	unused = 0
	writing
	written
	reading
}

struct Subscription {
	sem  &Semaphore = nil
	prev &&Subscription = nil
	nxt  &Subscription = nil
}

pub enum Direction {
	pop
	push
}

pub struct Channel {
	ringbuf            &u8 = nil // queue for buffered channels
	statusbuf          &u8 = nil // flags to synchronize write/read in ringbuf
	objsize            u32
	// atomic
	writesem           Semaphore // to wake thread that wanted to write, but buffer was full
	readsem            Semaphore // to wake thread that wanted to read, but buffer was empty
	writesem_im        Semaphore
	readsem_im         Semaphore
	write_adr          &void // if != NULL the next obj can be written here without wait
	read_adr           &void // if != NULL an obj can be read from here without wait
	adr_read           &void // used to identify origin of writesem
	adr_written        &void // used to identify origin of readsem
	write_free         u32 // for queue state
	read_avail         u32
	buf_elem_write_idx u32
	buf_elem_read_idx  u32
	// for select
	write_subscriber   &Subscription = nil
	read_subscriber    &Subscription = nil
	write_sub_mtx      &SpinLock
	read_sub_mtx       &SpinLock
	closed_            u16
	cap                u32 // queue length in #objects
}

pub fn new_channel.<$T>(n u32) &Channel {
	st := if $sizeof(T) > 0 { u32($sizeof(T)) } else { u32(1) }
	return new_channel_st(n, st)
}

fn new_channel_st(n u32, st u32) &Channel {
	wsem := if n > 0 { n } else { 1 }
	rsem := if n > 0 { u32(0) } else { 1 }
	rbuf :: if n > 0 { &u8(mem.malloc(usize(n * st))) } else { &u8(nil) }
	sbuf :: if n > 0 { &u8(mem.calloc(usize(n * 2), usize(1))) } else { &u8(nil) }
	ch := &Channel{
		objsize:          st
		cap:              n
		write_free:       n
		read_avail:       0
		ringbuf:          rbuf
		statusbuf:        sbuf
		write_subscriber: nil
		read_subscriber:  nil
		write_sub_mtx:    new_spin_lock()
		read_sub_mtx:     new_spin_lock()
	}
	ch.writesem.init(wsem)
	ch.readsem.init(rsem)
	ch.writesem_im.init(0)
	ch.readsem_im.init(0)
	return ch
}

pub fn (ch &Channel) close() {
	open_val := u16(0)
	if !atomic.compare_exchange_strong_u16(&ch.closed_, &open_val, 1) {
		return
	}
	nulladr := &void(nil)
	for !atomic.compare_exchange_weak_ptr(&ch.adr_written, &nulladr, isize(-1)) {
		nulladr = nil
	}
	ch.readsem_im.post()
	ch.readsem.post()
	ch.read_sub_mtx.lock()
	if ch.read_subscriber != nil {
		ch.read_subscriber.sem.post()
	}
	ch.read_sub_mtx.unlock()
	ch.write_sub_mtx.lock()
	if ch.write_subscriber != nil {
		ch.write_subscriber.sem.post()
	}
	ch.write_sub_mtx.unlock()
	ch.writesem.post()
	if ch.cap == 0 {
		atomic.store_ptr(&ch.read_adr, nil)
	}
	ch.writesem_im.post()

	// TODO: memory management here what to do in W?:
	// Do not destroy `read_sub_mtx` and `write_sub_mtx` here,
	// because we can read from a closed channel later.
}

// free frees `ch`. `ch` can not be used after a call to this method.
pub fn (ch &Channel) free() {
	ch.writesem.destroy()
	ch.readsem.destroy()
	ch.writesem_im.destroy()
	ch.readsem_im.destroy()
	ch.write_sub_mtx.destroy()
	ch.read_sub_mtx.destroy()
	context.@allocator.free(ch.write_sub_mtx)
	context.@allocator.free(ch.read_sub_mtx)
	if ch.ringbuf != nil {
		mem.free(ch.ringbuf)
		mem.free(ch.statusbuf)
	}
	context.@allocator.free(ch)
}

@[inline]
pub fn (ch &Channel) len() int {
	return int(atomic.load_u32(&ch.read_avail))
}

@[inline]
pub fn (ch &Channel) closed() bool {
	return atomic.load_u16(&ch.closed_) != 0
}

@[inline]
pub fn (ch &Channel) push(src &void) {
	if ch.try_push_priv(src, false) == .closed {
		panic('push on closed channel')
	}
}

@[inline]
pub fn (ch &Channel) try_push(src &void) ChanState {
	return ch.try_push_priv(src, true)
}

fn (ch &Channel) try_push_priv(src &void, no_block bool) ChanState {
	if atomic.load_u16(&ch.closed_) != 0 {
		return .closed
	}
	spinloops_sem_ :: if no_block { u32(1) } else { spinloops }
	spinloops_ :: if no_block { u32(1) } else { spinloops_sem }
	have_swapped := false
	for {
		got_sem := false
		wradr := atomic.load_ptr(&ch.write_adr)
		for wradr != nil {
			if atomic.compare_exchange_strong_ptr(&ch.write_adr, &wradr, isize(0)) {
				// there is a reader waiting for us
				mem.memcpy(wradr, src, isize(ch.objsize))
				nulladr := &void(nil)
				for !atomic.compare_exchange_weak_ptr(&ch.adr_written, &nulladr, isize(wradr)) {
					nulladr = nil
				}
				ch.readsem_im.post()
				return .success
			}
		}
		if no_block && ch.cap == 0 {
			return .not_ready
		}
		// get token to read
		for _ in 0..spinloops_sem_ {
			if got_sem {
				break
			}
			got_sem = ch.writesem.try_wait()
		}
		if !got_sem {
			if no_block {
				return .not_ready
			}
			ch.writesem.wait()
		}
		if atomic.load_u16(&ch.closed_) != 0 {
			ch.writesem.post()
			return .closed
		}
		if ch.cap == 0 {
			// try to advertise current object as readable
			read_in_progress := false
			atomic.store_ptr(&ch.read_adr, src)
			wradr = atomic.load_ptr(&ch.write_adr)
			if wradr != nil {
				src2 := src
				if atomic.compare_exchange_strong_ptr(&ch.read_adr, &src2, isize(0)) {
					ch.writesem.post()
					continue
				} else {
					read_in_progress = true
				}
			}
			if !read_in_progress {
				ch.read_sub_mtx.lock()
				if ch.read_subscriber != nil {
					ch.read_subscriber.sem.post()
				}
				ch.read_sub_mtx.unlock()
			}
			src2 := src
			for sp := u32(0); sp < spinloops_ || read_in_progress; sp++ {
				if atomic.compare_exchange_strong_ptr(&ch.adr_read, &src2, isize(0)) {
					have_swapped = true
					read_in_progress = true
					break
				}
				src2 = src
			}
			got_im_sem := false
			for sp := u32(0); sp < spinloops_sem_ || read_in_progress; sp++ {
				got_im_sem = ch.writesem_im.try_wait()
				if got_im_sem {
					break
				}
			}
			for {
				if got_im_sem {
					got_im_sem = false
				} else {
					ch.writesem_im.wait()
				}
				if atomic.load_u16(&ch.closed_) != 0 {
					if have_swapped || atomic.compare_exchange_strong_ptr(&ch.adr_read, &src2, isize(0)) {
						ch.writesem.post()
						return .success
					} else {
						return .closed
					}
				}
				if have_swapped || atomic.compare_exchange_strong_ptr(&ch.adr_read, &src2, isize(0)) {
					ch.writesem.post()
					break
				} else {
					// this semaphore was not for us - repost in
					ch.writesem_im.post()
					if src2 == &void(isize(-1)) {
						ch.readsem.post()
						return .closed
					}
					src2 = src
				}
			}
			return .success
		} else {
			// buffered channel
			space_in_queue := false
			wr_free := atomic.load_u32(&ch.write_free)
			for wr_free > 0 {
				space_in_queue = atomic.compare_exchange_weak_u32(&ch.write_free, &wr_free, wr_free - 1)
				if space_in_queue {
					break
				}
			}
			if space_in_queue {
				wr_idx := atomic.load_u32(&ch.buf_elem_write_idx)
				for {
					new_wr_idx := wr_idx + 1
					for new_wr_idx >= ch.cap {
						new_wr_idx -= ch.cap
					}
					if atomic.compare_exchange_strong_u32(&ch.buf_elem_write_idx, &wr_idx, new_wr_idx) {
						break
					}
				}
				wr_ptr := ch.ringbuf
				status_adr := ch.statusbuf
				wr_ptr += (wr_idx * ch.objsize)
				status_adr += wr_idx * u32($sizeof(u16))
				expected_status := u16(BufferElemStat.unused)
				for !atomic.compare_exchange_weak_u16(status_adr, &expected_status, u16(BufferElemStat.writing)) {
					expected_status = u16(BufferElemStat.unused)
				}
				mem.memcpy(wr_ptr, src, isize(ch.objsize))
				atomic.store_u16(&u16(status_adr), u16(BufferElemStat.written))
				atomic.fetch_add_u32(&ch.read_avail, 1)
				ch.readsem.post()
				ch.read_sub_mtx.lock()
				if ch.read_subscriber != nil {
					ch.read_subscriber.sem.post()
				}
				ch.read_sub_mtx.unlock()
				return .success
			} else {
				if no_block {
					return .not_ready
				}
				ch.writesem.post()
			}
		}
	}
	// we should not get here but the V compiler want's to see a return statement
	panic('unknown `try_push_priv` state')
}

@[inline]
pub fn (ch &Channel) pop(dest &void) bool {
	return ch.try_pop_priv(dest, false) == .success
}

@[inline]
pub fn (ch &Channel) try_pop(dest &void) ChanState {
	return ch.try_pop_priv(dest, true)
}

fn (ch &Channel) try_pop_priv(dest &void, no_block bool) ChanState {
	spinloops_sem_ :: if no_block { u32(1) } else { spinloops }
	spinloops_ :: if no_block { u32(1) } else { spinloops_sem }
	have_swapped := false
	write_in_progress := false
	for {
		got_sem := false
		if ch.cap == 0 {
			// unbuffered channel - first see if a `push()` has adversized
			rdadr := atomic.load_ptr(&ch.read_adr)
			for rdadr != nil {
				if atomic.compare_exchange_strong_ptr(&ch.read_adr, &rdadr, isize(0)) {
					// there is a writer waiting for us
					mem.memcpy(dest, rdadr, isize(ch.objsize))
					nulladr := &void(nil)
					for !atomic.compare_exchange_weak_ptr(&ch.adr_read, &nulladr, isize(rdadr)) {
						nulladr = nil
					}
					ch.writesem_im.post()
					return .success
				}
			}
			if no_block {
				if atomic.load_u16(&ch.closed_) == 0 {
					return .not_ready
				} else {
					return .closed
				}
			}
		}
		// get token to read
		for _ in 0..spinloops_sem_ {
			if got_sem {
				break
			}
			got_sem = ch.readsem.try_wait()
		}
		if !got_sem {
			if no_block {
				if atomic.load_u16(&ch.closed_) == 0 {
					return .not_ready
				} else {
					return .closed
				}
			}
			ch.readsem.wait()
		}
		if ch.cap > 0 {
			// try to get buffer token
			obj_in_queue := false
			rd_avail := atomic.load_u32(&ch.read_avail)
			for rd_avail > 0 {
				obj_in_queue = atomic.compare_exchange_weak_u32(&ch.read_avail, &rd_avail, rd_avail - 1)
				if obj_in_queue {
					break
				}
			}
			if obj_in_queue {
				rd_idx := atomic.load_u32(&ch.buf_elem_read_idx)
				for {
					new_rd_idx := rd_idx + 1
					for new_rd_idx >= ch.cap {
						new_rd_idx -= ch.cap
					}
					if atomic.compare_exchange_weak_u32(&ch.buf_elem_read_idx, &rd_idx, new_rd_idx) {
						break
					}
				}
				rd_ptr := ch.ringbuf
				status_adr := ch.statusbuf
				rd_ptr += rd_idx * ch.objsize
				status_adr += rd_idx * u32($sizeof(u16))
				expected_status := u16(BufferElemStat.written)
				for !atomic.compare_exchange_weak_u16(status_adr, &expected_status, u16(BufferElemStat.reading)) {
					expected_status = u16(BufferElemStat.written)
				}
				mem.memcpy(dest, rd_ptr, isize(ch.objsize))
				atomic.store_u16(&u16(status_adr), u16(BufferElemStat.unused))
				atomic.fetch_add_u32(&ch.write_free, 1)
				ch.writesem.post()
				ch.write_sub_mtx.lock()
				if ch.write_subscriber != nil {
					ch.write_subscriber.sem.post()
				}
				ch.write_sub_mtx.unlock()
				return .success
			}
		}
		// try to advertise `dest` as writable
		atomic.store_ptr(&ch.write_adr, dest)
		if ch.cap == 0 {
			rdadr :: atomic.load_ptr(&ch.read_adr)
			if rdadr != nil {
				dest2 := dest
				if atomic.compare_exchange_strong_ptr(&ch.write_adr, &dest2, isize(0)) {
					ch.readsem.post()
					continue
				} else {
					write_in_progress = true
				}
			}
		}
		if ch.cap == 0 && !write_in_progress {
			ch.write_sub_mtx.lock()
			if ch.write_subscriber != nil {
				ch.write_subscriber.sem.post()
			}
			ch.write_sub_mtx.unlock()
		}
		dest2 := dest
		for sp := u32(0); sp < spinloops_ || write_in_progress; sp++ {
			if atomic.compare_exchange_strong_ptr(&ch.adr_written, &dest2, isize(0)) {
				have_swapped = true
				break
			} else if dest2 == &void(isize(-1)) {
				ch.readsem.post()
				return .closed
			}
			dest2 = dest
		}
		got_im_sem := false
		for sp := u32(0); sp < spinloops_sem_ || write_in_progress; sp++ {
			got_im_sem = ch.readsem_im.try_wait()
			if got_im_sem {
				break
			}
		}
		for {
			if got_im_sem {
				got_im_sem = false
			} else {
				ch.readsem_im.wait()
			}
			if have_swapped || atomic.compare_exchange_strong_ptr(&ch.adr_written, &dest2, isize(0)) {
				ch.readsem.post()
				break
			} else {
				// this semaphore was not for us - repost in
				ch.readsem_im.post()
				if dest2 == &void(isize(-1)) {
					ch.readsem.post()
					return .closed
				}
				dest2 = dest
			}
		}
		break
	}
	return .success
}

// Wait `timeout` on any of `channels[i]` until one of them can push (`is_push[i] = true`) or pop (`is_push[i] = false`)
// object referenced by `objrefs[i]`. `timeout = time.infinite` means wait unlimited time. `timeout <= 0` means return
// immediately if no transaction can be performed without waiting.
// return value: the index of the channel on which a transaction has taken place
//               -1 if waiting for a transaction has exceeded timeout
//               -2 if all channels are closed

pub fn channel_select(channels []&Channel, dir []Direction, objrefs []&void, timeout time.Duration) int {
	$if @d.debug_channels {
		assert channels.len == dir.len
		assert dir.len == objrefs.len
	}
	subscr := []Subscription{len: channels.len}
	sem := Semaphore{}
	sem.init(0)
	for i, ch in channels {
		subscr[i].sem = &sem
		sub_mtx := if dir[i] == .push { ch.write_sub_mtx } else { ch.read_sub_mtx }
		subscriber := if dir[i] == .push { &ch.write_subscriber } else { &ch.read_subscriber }
		sub_mtx.lock()
		subscr[i].prev = subscriber
		subscr[i].nxt = &Subscription(atomic.exchange_ptr(subscriber, &subscr[i]))
		if subscr[i].nxt != nil {
			subscr[i].nxt.prev = &subscr[i].nxt
		}
		sub_mtx.unlock()
	}
	stopwatch := if timeout == time.infinite || timeout <= 0 {
		time.StopWatch{}
	} else {
		time.new_stopwatch()
	}
	event_idx := -1 // negative index means `timed out`
	outer: for {
		rnd :: rand.intn(channels.len) or { 0 }
		num_closed := 0
		for j, _ in channels {
			i := j + rnd
			if i >= channels.len {
				i -= channels.len
			}
			stat :: if dir[i] == .push {
				channels[i].try_push_priv(objrefs[i], true)
			} else {
				channels[i].try_pop_priv(objrefs[i], true)
			}
			if stat == .success {
				event_idx = i
				break outer
			} else if stat == .closed {
				num_closed++
			}
		}
		if num_closed == channels.len {
			event_idx = -2
			break outer
		}
		if timeout <= 0 {
			break outer
		}
		if timeout != time.infinite {
			remaining := timeout - stopwatch.elapsed()
			if !sem.timed_wait(remaining) {
				break outer
			}
		} else {
			sem.wait()
		}
	}
	// reset subscribers
	for i, ch in channels {
		sub_mtx := if dir[i] == .push {
			ch.write_sub_mtx
		} else {
			ch.read_sub_mtx
		}
		sub_mtx.lock()
		*subscr[i].prev = subscr[i].nxt
		if subscr[i].nxt != nil {
			subscr[i].nxt.prev = subscr[i].prev
			subscr[i].nxt.sem.post()
		}
		sub_mtx.unlock()
	}
	sem.destroy()
	subscr.free()
	return event_idx
}

// Chan represents W's `chan T` type, where `T` is the type of the objects going in/out of the channel
//
// ```w
// ch := chan int{cap: 2} // `async.Chan.<int>`
// ch <- 42
// x := <-ch
// ```
pub struct Chan.<$T> {
	ch &Channel = new_channel.<T>(0) // `chan T`. Zero is a new *unbuffered* channel
}

// __new_chan returns a new channel for `T` objects with a queue length of `n` (`chan T{cap: n}`).
pub fn __new_chan(n u32) Chan.<$T> {
	st := if $sizeof(T) > 0 { u32($sizeof(T)) } else { u32(1) }
	return Chan.<$T>{
		ch: new_channel_st(n, st)
	}
}

// close closes the channel for further push traactions.
// closed channels cannot be pushed to, however they can be popped
// from as long as there is still objects available in the channel buffer.
pub fn (c Chan.<$T>) close() {
	c.ch.close()
}

// free frees channel `c`. `c` can not be used after a call to this method.
pub fn (c Chan.<$T>) free() {
	c.ch.free()
}

// try_pop returns `ChanState.success` if an object is popped from the channel.
// try_pop effectively pops from the channel without waiting for objects to become available.
// Both the test and pop transaction is done atomically.
@[inline]
pub fn (c Chan.<$T>) try_pop(obj &$T) ChanState {
	return c.ch.try_pop(obj)
}

// try_push returns `ChanState.success` if the object is pushed to the channel.
// try_push effectively both push and test if the transaction `ch <- a` succeeded.
// Both the test and push transaction is done atomically.
@[inline]
pub fn (c Chan.<$T>) try_push(obj $T) ChanState {
	return c.ch.try_push(&obj)
}

// str returns `chan <T> {\n  cap: <cap>, closed: <closed>\n}` (V's `chan` string in W's struct string style).
pub fn (c Chan.<$T>) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'chan ${$typeof(T).name} {\n  cap: ${c.ch.cap}, closed: ${c.ch.closed()}\n}'@(alloc)
}

// __len is `ch.len`, the number of objects in the channel buffer.
@[inline]
pub fn (c Chan.<$T>) __len() int {
	return c.ch.len()
}

// __closed is `ch.closed`, `true` if the channel is closed.
@[inline]
pub fn (c Chan.<$T>) __closed() bool {
	return c.ch.closed()
}

// __cap is `ch.cap`, the queue length of the channel.
@[inline]
pub fn (c Chan.<$T>) __cap() int {
	return int(c.ch.cap)
}

// __popval is `<-ch`.
@[inline]
pub fn (c Chan.<$T>) __popval() $T {
	val := T{}
	c.ch.try_pop_priv(&val, false)
	return val
}

// __pushval is `ch <- val`.
@[inline]
pub fn (c Chan.<$T>) __pushval(val $T) {
	c.ch.try_push_priv(&val, false)
}

// __option_popval is `<-ch or { ... }` and `<-ch!`.
pub fn (c Chan.<$T>) __option_popval() !$T {
	tmp := T{}
	if c.ch.try_pop_priv(&tmp, false) != .success {
		return error('channel closed')
	}
	return tmp
}

// __guard_popval is `if x := <-ch { ... }`.
pub fn (c Chan.<$T>) __guard_popval() ?$T {
	tmp := T{}
	if c.ch.try_pop_priv(&tmp, false) != .success {
		return none
	}
	return tmp
}

// __option_pushval is `ch <- val or { ... }` and `ch <- val!`.
pub fn (c Chan.<$T>) __option_pushval(e $T) ! {
	if c.ch.try_push_priv(&e, false) != .success {
		return error('channel closed')
	}
}

// __elem returns a `T` for `select` to transfer an object to/from.
@[inline]
pub fn (c Chan.<$T>) __elem(e $T) $T {
	return e
}

// __zero_elem returns a zero `T` for `select` to transfer an object into.
@[inline]
pub fn (c Chan.<$T>) __zero_elem() $T {
	return T{}
}
