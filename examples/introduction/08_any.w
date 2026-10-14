// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// When polymorphic types becomes too cryptic, complex or hopeless the `any`
// type can come in handy :)

$import mem

fn (aa []any) println() {
	for a in aa {
		match a.type {
			$typeof(string) {
				println($to.<string>(a.data))
			}
			$typeof(int) {
				println('${$to.<int>(a.data)}'@temp)
			}
			else {
				println('unsupported type "${a.type.name}"'@temp)
			}
		}
	}
}

fn main() {
	alloc := mem.default_allocator()
	any_arena := mem.make_arena(cap: 4096)
	any_alloc := any_arena.allocator()
	any_array := []any{@allocator: alloc}
	defer {
		any_arena.free()
		any_array.free()
	}

	hello := any{type: $typeof(string), data: mem.clone('hello', any_alloc)}
	num42 := any{type: $typeof(int), data: mem.clone(42, any_alloc)}
	pi := any{type: $typeof(f64), data: mem.clone(3.14, any_alloc)}

	any_array << hello
	any_array << num42
	any_array << pi

	any_array.println()
}
