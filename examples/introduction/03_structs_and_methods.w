// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

struct Vec2 {
	x f64
	y f64
}

// NOTE: always, 99.99% of the time, you'll want the receiver, here named `a`, be passed by reference via `&`
fn (a &Vec2) add(b Vec2) Vec2 {
	return Vec2{x: a.x + b.x, y: a.y + b.y}
}

// `<` defines a comparison operator for the struct type `Vec2`.
fn (a &Vec2) < (b &Vec2) bool {
	return a.x * a.x + a.y * a.y < b.x * b.x + b.y * b.y
}

fn (v &Vec2) scale(f f64) {
	v.x *= f
	v.y *= f
}

struct Particle {
	pos   Vec2
	vel   Vec2
	label string = 'particle' // fields may have default values
}

fn (p &Particle) step() {
	p.pos = p.pos.add(p.vel)
}

fn main() {
	p := Particle{
		vel: Vec2{x: 1, y: 0.5}
	}
	for _ in 0..3 {
		p.step()
	}
	p.vel.scale(2)
	println('${p.label} at ${p.pos} moving ${p.vel}'@temp)

	// `&Type` means heap allocated - so free it explicitly
	// See also: 02_memory.w
	h := &Particle{label: 'on the heap'}
	defer {
		context.@allocator.free(h)
	}
	h.step()
	println(h.label)

	// structs compare by content
	println('${Vec2{x: 1, y: 2} == Vec2{x: 1, y: 2}}'@temp) // default comparison
	println('${Vec2{x: 1, y: 1} < Vec2{x: 2, y: 0}}'@temp) // user defined comparison, defined via `<` above
}
