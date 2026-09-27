// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// This example should output a color gradient band in terminals and consoles that supports colors
// NOTE: color output may differ depending on user terminal color/theme/palette settings

$import term

fn main() {
	println('${term.bold('W')} in color')
	println('${term.red('red')} ${term.green('green')} ${term.yellow('yellow')} ${term.blue('blue')}')
	for i in 0..32 {
		r := i * 8
		print(term.bg_rgb(r, 64, 255 - r, '  '))
	}
	println('')
}
