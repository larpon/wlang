// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

enum Shape {
	circle
	square
	triangle
}

// Enums can also have methods in W.
// NOTE: that unlike arrays and maps the receiver is *always* by-value

fn (s Shape) corners() int {
	// `match` can be used both as statement and as expression in W
	return match s {
		.circle { 0 }
		.square { 4 }
		.triangle { 3 }
	}
}

fn grade(score int) string {
	// ... same rules for `if`/`else if`/`else`
	return if score >= 90 {
		'A'
	} else if score >= 75 {
		'B'
	} else if score >= 50 {
		'C'
	} else {
		'F'
	}
}

fn main() {
	shapes := [Shape.circle, .square, .triangle]
	defer {
		shapes.free()
	}
	for s in shapes {
		println('${s} has ${s.corners()} corners'@temp)
	}
	scores := [95, 80, 51, 12]
	defer {
		scores.free()
	}
	for score in scores {
		println('${score} -> ${grade(score)}'@temp)
	}
}
