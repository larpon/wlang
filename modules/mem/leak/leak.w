// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// leak detecting allocator meant for debugging and tests.
//
// Allocator for tracking memory blocks allocated and freed
// NOTE: The detecting allocator is currently not thread safe
//
// ```w
// ld := leak.make_allocator()
// a :: ld.allocator()
// // ... code that needs allocation tracking via `a` ...
// assert ld.ok(), ld.summary(context.temp_allocator)
// ld.free_leaks()
// ```

c_header_size :u64: 32

struct Block {
	size u64
	prev &Block = nil
	next &Block = nil
}

pub struct Allocator {
	parent      mem.Allocator
	head        &Block = nil
	live        u64
	live_bytes  u64
	peak_bytes  u64
	allocs      u64
	frees       u64
	bad_frees   u64
	bad_resizes u64
}

@[params]
pub struct AllocatorConfig {
	allocator mem.Allocator
}

// make_allocator returns a leak detecting capable `Allocator`.
pub fn make_allocator(config AllocatorConfig) Allocator {
	return Allocator{
		parent: __pick_allocator(config.allocator, mem.default_allocator())
	}
}

// allocator returns `mem.Allocator` tracked by `la`.
pub fn (la &Allocator) allocator() mem.Allocator {
	return mem.make_allocator(on_alloc: allocator_proc, user_data: la, label: 'w-leak')
}

// ok returns `true` if all blocks are freed, no double frees happened and all resizes got the right old size.
pub fn (la &Allocator) ok() bool {
	return la.live == 0 && la.bad_frees == 0 && la.bad_resizes == 0
}

// summary returns a messaeg with counters of `la` as text (useful for failing `assert`s).
pub fn (la &Allocator) summary(a mem.Allocator) string {
	return '${la.live} block(s) of ${la.live_bytes} byte(s) not freed, ${la.bad_frees} bad free(s), ${la.bad_resizes} bad resize(s), ${la.allocs} allocation(s), ${la.frees} free(s), peak ${la.peak_bytes} byte(s)'@(a)
}

// free_leaks frees blocks not yet freed. This is useful to keep tests, that test leaks, from not leaking themselves.
pub fn (la &Allocator) free_leaks() {
	for la.head != nil {
		b := la.head
		la.unlink(b)
		la.parent.free(&void(b))
	}
}

fn (la &Allocator) find(ptr &void) &Block {
	b := la.head
	for b != nil {
		if usize(b) + usize(c_header_size) == usize(ptr) {
			return b
		}
		b = b.next
	}
	return nil
}

fn (la &Allocator) link(b &Block, size u64) &void {
	b.size = size
	b.prev = nil
	b.next = la.head
	if la.head != nil {
		la.head.prev = b
	}
	la.head = b
	la.live++
	la.live_bytes += size
	if la.live_bytes > la.peak_bytes {
		la.peak_bytes = la.live_bytes
	}
	return &void(usize(b) + usize(c_header_size))
}

fn (la &Allocator) unlink(b &Block) {
	if b.prev != nil {
		b.prev.next = b.next
	} else {
		la.head = b.next
	}
	if b.next != nil {
		b.next.prev = b.prev
	}
	la.live--
	la.live_bytes -= b.size
}

fn (la &Allocator) alloc_block(size u64) &void {
	b := &Block(la.parent.alloc(size + c_header_size))
	if b == nil {
		return nil
	}
	la.allocs++
	return la.link(b, size)
}

fn allocator_proc(user_data &void, mode mem.AllocatorMode, size u64, old_size u64, ptr &void) &void {
	la := &Allocator(user_data)
	if mode == .alloc {
		return la.alloc_block(size)
	}
	if mode == .reset || (mode == .free && ptr == nil) {
		return nil
	}
	if mode == .resize && ptr == nil {
		return la.alloc_block(size)
	}
	b := la.find(ptr)
	if b == nil {
		la.bad_frees++
		return nil
	}
	la.unlink(b)
	if mode == .free {
		la.frees++
		la.parent.free(&void(b))
		return nil
	}
	if old_size != b.size {
		la.bad_resizes++
	}
	nb := &Block(la.parent.resize(&void(b), b.size + c_header_size, size + c_header_size))
	if nb == nil {
		la.link(b, b.size)
		return nil
	}
	return la.link(nb, size)
}
