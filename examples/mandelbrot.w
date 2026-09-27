// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Mandelbrot set in ASCII, colored if the terminal supports it
$import strings
$import term

palette :: [10]int{17, 19, 21, 27, 33, 39, 45, 226, 214, 196}

fn main() {
	chars :: ' .:-=+*#%@'
	has_color_support :: term.can_show_color_on_stdout()
	codes := []string{}
	if has_color_support {
		defer(fn) {
			for code in codes {
				context.@allocator.free(code.str)
			}
			codes.free()
		}
		for n in palette {
			codes << term.format_esc('38;5;${n}'@temp)
		}
	}
	w :: 78
	h :: 32
	for y in 0..h {
		line := strings.new_builder(w * 12)
		defer {
			line.free()
		}
		last := -1
		for x in 0..w {
			cr := f64(x) / f64(w) * 3.5 - 2.5
			ci := f64(y) / f64(h) * 2.4 - 1.2
			zr := 0.0
			zi := 0.0
			i := 0
			for i < 64 && zr * zr + zi * zi < 4.0 {
				t := zr * zr - zi * zi + cr
				zi = 2.0 * zr * zi + ci
				zr = t
				i++
			}
			k := i % chars.len
			if has_color_support && k != last {
				line.write_string(codes[k])
				last = k
			}
			line.write_u8(chars[k])
		}
		if has_color_support {
			line.write_string('\x1b[0m')
		}
		s := line.clone()
		defer {
			context.@allocator.free(s.str)
		}
		println(s)
	}
}
