// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// W is manually memory managed.
// This example serves to illustrate who owns what memory.
// Important rules of thumb:
//  * Always prefer W's Allocator over libc (and thus `mem.malloc`,`mem.free`)
//  * Memory should be released by the allocator that *allocated* it
$import mem

struct Point {
	x int
	y int
}

enum Color {
	red
	green
}

fn main() {
	// `context.@allocator` is what is used for heap allocations when nothing else is provided.
	// `context.@allocator` is the allocator provided by `mem.default_allocator()`
	alloc := mem.default_allocator()

	// `&T{...}` heap allocates through the context allocator ...
	p := &Point{x: 1, y: 2}
	assert p.x == 1
	alloc.free(p)

	// ... OR through the allocator explicitly specified via the `@allocator:` field
	q := &Point{x: 3, y: 4, @allocator: alloc}
	assert q.y == 4
	alloc.free(q)

	// `mem.new` allocates with values set to their *default* values.
	// `mem.clone` allocates a *copy* of a value.
	// Both take an allocator as their last argument, like *every* allocating function/method in W
	n := mem.new.<Point>(alloc)
	assert n.x == 0
	alloc.free(n)

	c := mem.clone(Point{x: 5, y: 6}, alloc)
	assert $to.<Point>(c).y == 6
	alloc.free(c)

	e := mem.clone(Color.green, alloc)
	assert $to.<Color>(e) == Color.green
	alloc.free(e)

	// `mem.malloc` and `mem.free` is the wellknown libc "pair".
	// Memory allocated with `mem.malloc` must be freed with `mem.free`.
	// *NEVER* release Allocator memory with `mem.free`, or libc memory with `Allocator.free` (they may not be libc allocators!)
	raw := mem.malloc(64)
	mem.memset(raw, 0, 64)
	mem.free(raw)

	// W's `mem` module also provides a handy Arena allocator.
	// Arena hands out memory from one big block, and releases all of it at once, so the individual
	// allocations need no `free` at all, in fact the `Allocator.free()` method on Arena is a NO-OP.
	arena := mem.make_arena(4096)
	defer {
		arena.free()
	}
	arena_alloc := arena.allocator()
	// arena_alloc.free() // NO-OP

	// Here we allocate an *array* that can hold at least 3 *pointers* to a `Point` struct.
	// NOTE: the array's `allocator` can be different from the allocator used to heap allocate a `Point`!
	points := []&Point{cap: 3, @allocator: arena_alloc}
	points << &Point{x: 7, y: 8, @allocator: arena_alloc}
	points << &Point{x: 9, y: 10, @allocator: arena_alloc}
	assert points.len == 2
	assert points[1].x == 9
	assert arena.offset > 0

	// `push_context` allows to set a new allocator for the whole scope of the push_context.
	// That means that any allocations *inside* the block, including any string interpolations `${...}`,
	// will allocate memory through the context.@allocator, if nothing else is specified
	push_context {
		context.@allocator = arena_alloc
		for point in points {
			println('point ${point.x},${point.y}')
		}
	}

	// `reset` simply resets the arena memory so it can be reused
	used := arena.offset
	arena.reset()
	assert arena.offset == 0
	assert used > 0

	println('done')
}
