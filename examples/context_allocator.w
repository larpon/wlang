// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

struct Item {
	name string
	qty  int
}

fn in_range(p usize, base usize, cap u64) bool {
	return p >= base && p < base + usize(cap)
}

fn main() {
	strings := mem.make_arena(cap: 4096)
	objects := mem.make_arena(cap: 4096)
	defer {
		strings.free()
		objects.free()
	}
	sa :: strings.allocator()
	oa :: objects.allocator()

	items := []&Item{cap: 3, @allocator: oa}
	items << &Item{name: 'apple', qty: 2}
	items << &Item{name: 'pear', qty: 5}

	// Strings, including interpolated (`${...}`), "lives" in the string arena
	before :: objects.offset
	label := ''
	push_context {
		context.@allocator = sa
		for it in items {
			label = '${it.name}: ${'*'.repeat(it.qty)}'
			println(label)
		}
	}

	// TODO: make a more visual proof e.g. via debug `label`...
	assert strings.offset > 0
	assert objects.offset == before
	assert in_range(usize(items.data), usize(objects.base), objects.cap)
	assert in_range(usize(label.str), usize(strings.base), strings.cap)
	assert !in_range(usize(label.str), usize(objects.base), objects.cap)
}
