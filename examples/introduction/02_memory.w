// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// W is manually memory managed.
//
// This example illustrates a few different ways of how to handle memory in W.
//
// Important rules of thumb:
//  * Always prefer W's `mem.Allocator` over libc (`mem.malloc`, `mem.free`)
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
	// `context.@allocator` is the default allocator used for heap allocations, when nothing else is provided.
	// `context.@allocator` is provided by `mem.default_allocator()`
	alloc := mem.default_allocator()

	// `&T{...}` heap allocates through the context allocator ...
	p := &Point{x: 1, y: 2}
	assert p.x == 1
	alloc.free(p)

	// ... OR through an allocator explicitly specified via the special `@allocator:` field
	q := &Point{x: 3, y: 4, @allocator: alloc}
	assert q.y == 4
	alloc.free(q)

	// `mem.new` allocates with values set to their *default* values.
	// `mem.clone` allocates a *clone* or *copy* of a value.
	// Both take an allocator as their last argument, like *every* function or method, that allocates heap memory, does in W
	n := mem.new.<Point>(alloc)
	assert n.x == 0
	alloc.free(n)

	c := mem.clone(Point{x: 5, y: 6}, alloc)
	assert $to.<Point>(c).y == 6 // $to can be used to convert raw memory to a known type
	alloc.free(c)

	e := mem.clone(Color.green, alloc)
	assert $to.<Color>(e) == Color.green
	alloc.free(e)

	// `mem.malloc` and `mem.free` is the wellknown libc "pair".
	// Memory allocated with `mem.malloc` *must* be freed with `mem.free`.
	// *NEVER* release Allocator memory with `mem.free`, or libc memory with `Allocator.free` (they may not be libc allocators!)
	raw := mem.malloc(64)
	mem.memset(raw, 0, 64)
	mem.free(raw)

	// W's `mem` module also provides a handy Arena allocator.
	// Arena hands out memory from one big block, and releases all of it at once, so the individual
	// allocations need no `free` at all, in fact the `Allocator.free()` method on Arena is a NO-OP.
	// `.free()` exists on the Arena so it is compatible with "normal" allocate + free memory patterns
	arena := mem.make_arena(cap: 4096)
	defer {
		arena.free() // free the arena at the end of the scope
	}
	arena_alloc := arena.allocator()
	// arena_alloc.free() // NO-OP

	// Here we allocate an *array* that can hold at least 3 *pointers* to a `Point` struct.
	// NOTE: the array's `allocator` can be different from the allocator used to heap allocate a `Point`!
	// In this example `arena_alloc` is used for both the array and it's elements
	points := []&Point{cap: 3, @allocator: arena_alloc}
	points << &Point{x: 7, y: 8, @allocator: arena_alloc}
	points << &Point{x: 9, y: 10, @allocator: arena_alloc}
	assert points.len == 2
	assert points[1].x == 9
	assert arena.offset > 0

	// `push_context` allows to set a new allocator for the whole scope of the push_context.
	// That means that any implicit allocations *inside* the block, including string interpolations `${...}`,
	// will allocate memory through the context.@allocator, if nothing else is specified
	push_context {
		context.@allocator = arena_alloc
		for point in points {
			println('point ${point.x},${point.y}')
		}
	}

	// `.reset()` simply resets the arena memory so it can be reused. This would typically be done at the end
	// of a game main loop or server loop
	used := arena.offset
	arena.reset()
	assert arena.offset == 0
	assert used > 0

	// `context` also have two specialized arenas that W creates on first use (and frees at the end of `main`).
	// * `context.temp_allocator` for short lived values
	// * `context.error_allocator` for error messages
	// Memory from them is never freed one by one, so they suit values nobody wants to keep track of :)
	tp := mem.clone(Point{x: 11, y: 12}, context.temp_allocator)
	assert $to.<Point>(tp).x == 11

	// `@temp` builds an interpolated string with `context.temp_allocator`
	for i in 0..3 {
		println('temporary line ${i}'@temp)
	}

	// Long running programs could call `.reset()` on the temporary allocator, for example, once per frame
	// of a main loop. So, for example, the variable `tp` must not be used after this next line
	context.temp_allocator.reset()

	// `@error` builds an interpolated string with `context.error_allocator`, meant for `error(...)` messages.
	// Messages can thus survive resets of the temporary allocator, and the caller does not have to free the error.
	check_point(Point{x: -1, y: 2}) or {
		println('check failed: ${err.msg()}'@temp)
	}
	context.error_allocator.reset()
	// Programs that use errors extensively can choose to set a custom/bigger error allocator.

	// TODO: we seriously need to illustrate these concepts better :)

	// A marker after a string literal *without* `${...}` will clone the literal via the allocator.
	// Resulting in the string literal living in read-only program memory, and the clone is a writable copy.
	literal := 'hello'
	copy := 'hello'@temp
	assert copy == literal // same content ...
	assert copy.str != literal.str // ... in different memory
	first := &u8(copy.str)
	*first = `j` // the copy can be changed, the literal stays as it is
	println('${literal} became ${copy}'@temp)
	message := 'something failed'@error // `@error` clones it into `context.error_allocator` the same way
	assert message.str != 'something failed'.str

	// `@(<allocator>)` can be used to set a custom allocator explicitly.
	// * `@temp` is short for `@(context.temp_allocator`
	// * `@error` is short for `@(context.error_allocator)`
	// * `@(my_allocator) is a custom provided allocator and strings must also be freed by that allocator
	origin := Point{x: 0, y: 0}
	greeting := 'point ${origin.x},${origin.y} greets you'@(alloc)
	cloned := 'a clone'@(alloc) // works for literals too, it is cloned via `alloc`
	println('${greeting} with ${cloned}'@temp)
	alloc.free(greeting.str)
	alloc.free(cloned.str)
	// One of the beautiful things about arena allocators is that nothing needs to be freed before you decide to.
	// So, `arena.free()` (deferred above) release all of the memory at once!
	arena_line := 'the answer is ${6 * 7}'@(arena_alloc)
	println(arena_line)
	assert arena.offset > 0 // `arena_line` is in the arena

	// All this memory management can be confusing. But once you start using it, it becomes easy and a natural
	// part of the programing experience. It will rarely be complex - if it becomes complex it is usually a sign that
	// things should be done in another way :)
}

// check_point returns an error if `p` has a negative coordinate.
fn check_point(p Point) ! {
	if p.x < 0 || p.y < 0 {
		return error('point ${p.x},${p.y} has a negative coordinate'@error)
	}
}
