// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Nested arrays and maps and how memory allocation works with these constructs.
//
// Nice to know:
//  * Every array and map use the allocator it was *created* with and uses only that one, to grow and to `free()`.
//  * Arrays and maps with different allocators can be nested freely.
//  * Empty arrays or maps allocate nothing. First allocation occurs on first write `<<` / `m[k] = v`.
//  * `@allocator:` or `context.@allocator` decides where arrays or maps allocate their memory from.
//  * Arrays or maps built automatically by W *for* another nested container, also allocates like the parent container:
//    - These automatic allocations occurs, for example, when assigning directly to a new nested key.
//      For `m[k]`, if `k` is missing, and something is written to it's child:
//      `m['a']['x'] = 1`, `m['a'] << 1` - `[k]` is allocated automatically.
//    - Elements `[]T{len: n, @allocator: a}` `len` fills, and `init:` values
//    - Array and map values in `&T{..., @allocator: a}` inits
//  * `free()` frees *one* level only. So inner containers will have to be freed before the outer ones.
//    (unless they are all in one arena - then just free the arena)
$import mem

struct Inventory {
	items  []string
	counts #[string]int
}

fn main() {
	// 1. Default allocator, freed level by level.
	grid := [][]int{}
	grid << [1, 2, 3]
	grid << [4, 5]
	grid[1] << 6
	assert grid[1].len == 3
	// Outer `free()` only free the outer buffer, so we free the rows first
	for _, row in grid {
		row.free()
	}
	grid.free()

	tags := #[string][]string{}
	tags['fruit'] << 'apple' // `tags['fruit']` is created by the push and stored in `tags`
	tags['fruit'] << 'pear'
	tags['veg'] << 'leek'
	assert tags['fruit'].len == 2
	assert tags['nuts'].len == 0 // reading a missing key builds and allocates nothing!
	for _, list in tags {
		list.free()
	}
	tags.free()

	// 2. Arenas can be nice for many nested structures.
	// Everything automatically built by W inside and outside allocates via the outer container,
	// so freeing the arena frees it all at once.
	arena := mem.make_arena(cap: 64 * 1024)
	al :: arena.allocator()

	scores := #[string]#[string]int{@allocator: al}
	scores['ann']['math'] = 9 // `scores['ann']` allocates in the arena, like `scores`
	scores['ann']['art'] = 7
	scores['bob']['math'] = 5
	assert scores['ann'].len == 2

	rows := [][]int{len: 3, @allocator: al} // these three empty rows also allocate via the arena
	rows[0] << 1
	rows[2] << 3
	assert rows[2][0] == 3

	// both `items` and `counts` allocate in the arena, like the `Inventory`
	inv :: &Inventory{
		items:      ['rope', 'lamp']
		counts:     #{
			'rope': 2
		}
		@allocator: al
	}
	assert inv.counts['rope'] == 2

	assert arena.offset > 0
	arena.free() // frees `scores`, `rows`, `inv` and everything nested in them

	// 3. literals implicitly get `context.@allocator`, unless you specify otherwise.
	// Use `push_context` to move every container of a block into an arena.
	arena2 := mem.make_arena(cap: 64 * 1024)
	push_context {
		context.@allocator = arena2.allocator()
		lists := [][]string{}
		lists << ['a', 'b']
		lists << ['c']
		assert lists.len == 2
	}
	arena2.free()

	println('grid, tags, scores, rows and lists freed')
}
