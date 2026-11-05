// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// `$typeof(T)` returns `TypeInfo` at compile time, `$for` can be used to
// iterate the fields of a type.

struct Config {
	name    string @[doc: 'the name']
	port    int
	verbose bool
	ratio   f64
}

fn main() {
	info :: $typeof(Config)
	println('${info.name} is ${info.size} bytes:'@temp)
	$for f in $typeof(Config).fields {
		println('  ${f.name} ${f.type.name} (${f.type.size} bytes)'@temp)
	}

	c := Config{
		name:  'server'
		port:  8080
		ratio: 0.75
	}
	println(c.str(context.temp_allocator))
}
