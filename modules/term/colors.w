// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// ANSI SGR (Select Graphic Rendition) coloring.
$import mem
$import strings

// format_esc returns the raw ANSI escape code that selects the graphic rendition `code`.
pub fn format_esc(code string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(code.len) + 3, alloc)
	defer {
		b.free()
	}
	b.write_string('\x1b[')
	b.write_string(code)
	b.write_string('m')
	return b.clone(alloc)
}

// format returns `msg` wrapped in the SGR codes `open` and `close`.
// For example `format('hi', '9', '29')` returns `'hi'` with strikethrough turned on then off.
pub fn format(msg string, open string, close string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(msg.len) + int(open.len) + int(close.len) + 6, alloc)
	defer {
		b.free()
	}
	b.write_string('\x1b[')
	b.write_string(open)
	b.write_string('m')
	b.write_string(msg)
	b.write_string('\x1b[')
	b.write_string(close)
	b.write_string('m')
	return b.clone(alloc)
}

// format_rgb returns `msg` wrapped in an RGB SGR sequence built from `open`, `close` and `r`,`g`,`bl`.
pub fn format_rgb(r int, g int, bl int, msg string, open string, close string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(msg.len) + 32, alloc)
	defer {
		b.free()
	}
	rs :: r.str(alloc)
	defer {
		alloc.free(rs.str)
	}
	gs :: g.str(alloc)
	defer {
		alloc.free(gs.str)
	}
	bs :: bl.str(alloc)
	defer {
		alloc.free(bs.str)
	}
	b.write_string('\x1b[')
	b.write_string(open)
	b.write_string(';2;')
	b.write_string(rs)
	b.write_string(';')
	b.write_string(gs)
	b.write_string(';')
	b.write_string(bs)
	b.write_string('m')
	b.write_string(msg)
	b.write_string('\x1b[')
	b.write_string(close)
	b.write_string('m')
	return b.clone(alloc)
}

// rgb returns `msg` with the foreground set to the RGB color `r`,`g`,`bl`.
pub fn rgb(r int, g int, bl int, msg string, a mem.Allocator) string {
	return format_rgb(r, g, bl, msg, '38', '39', a)
}

// bg_rgb returns `msg` with the background set to the RGB color `r`,`g`,`bl`.
pub fn bg_rgb(r int, g int, bl int, msg string, a mem.Allocator) string {
	return format_rgb(r, g, bl, msg, '48', '49', a)
}

// hex returns `msg` with the foreground set to the 24-bit color `h` (`0xRRGGBB`).
pub fn hex(h int, msg string, a mem.Allocator) string {
	return format_rgb((h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF, msg, '38', '39', a)
}

// bg_hex returns `msg` with the background set to the 24-bit color `h` (`0xRRGGBB`).
pub fn bg_hex(h int, msg string, a mem.Allocator) string {
	return format_rgb((h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF, msg, '48', '49', a)
}

// reset returns `msg` with all formatting reset.
pub fn reset(msg string, a mem.Allocator) string {
	return format(msg, '0', '0', a)
}

// bold returns `msg` in bold.
pub fn bold(msg string, a mem.Allocator) string {
	return format(msg, '1', '22', a)
}

// dim returns `msg` dimmed.
pub fn dim(msg string, a mem.Allocator) string {
	return format(msg, '2', '22', a)
}

// italic returns `msg` in italic.
pub fn italic(msg string, a mem.Allocator) string {
	return format(msg, '3', '23', a)
}

// underline returns `msg` underlined.
pub fn underline(msg string, a mem.Allocator) string {
	return format(msg, '4', '24', a)
}

// slow_blink returns `msg` surrounded by codes for slow blinking.
pub fn slow_blink(msg string, a mem.Allocator) string {
	return format(msg, '5', '25', a)
}

// rapid_blink returns `msg` surrounded by codes for rapid blinking (not widely supported).
pub fn rapid_blink(msg string, a mem.Allocator) string {
	return format(msg, '6', '26', a)
}

// inverse returns `msg` with foreground and background swapped.
pub fn inverse(msg string, a mem.Allocator) string {
	return format(msg, '7', '27', a)
}

// hidden returns `msg` hidden.
pub fn hidden(msg string, a mem.Allocator) string {
	return format(msg, '8', '28', a)
}

// strikethrough returns `msg` with a line through it.
pub fn strikethrough(msg string, a mem.Allocator) string {
	return format(msg, '9', '29', a)
}

// black returns `msg` in black.
pub fn black(msg string, a mem.Allocator) string {
	return format(msg, '30', '39', a)
}

// red returns `msg` in red.
pub fn red(msg string, a mem.Allocator) string {
	return format(msg, '31', '39', a)
}

// green returns `msg` in green.
pub fn green(msg string, a mem.Allocator) string {
	return format(msg, '32', '39', a)
}

// yellow returns `msg` in yellow.
pub fn yellow(msg string, a mem.Allocator) string {
	return format(msg, '33', '39', a)
}

// blue returns `msg` in blue.
pub fn blue(msg string, a mem.Allocator) string {
	return format(msg, '34', '39', a)
}

// magenta returns `msg` in magenta.
pub fn magenta(msg string, a mem.Allocator) string {
	return format(msg, '35', '39', a)
}

// cyan returns `msg` in cyan.
pub fn cyan(msg string, a mem.Allocator) string {
	return format(msg, '36', '39', a)
}

// white returns `msg` in white.
pub fn white(msg string, a mem.Allocator) string {
	return format(msg, '37', '39', a)
}

// bg_black returns `msg` on a black background.
pub fn bg_black(msg string, a mem.Allocator) string {
	return format(msg, '40', '49', a)
}

// bg_red returns `msg` on a red background.
pub fn bg_red(msg string, a mem.Allocator) string {
	return format(msg, '41', '49', a)
}

// bg_green returns `msg` on a green background.
pub fn bg_green(msg string, a mem.Allocator) string {
	return format(msg, '42', '49', a)
}

// bg_yellow returns `msg` on a yellow background.
pub fn bg_yellow(msg string, a mem.Allocator) string {
	return format(msg, '43', '49', a)
}

// bg_blue returns `msg` on a blue background.
pub fn bg_blue(msg string, a mem.Allocator) string {
	return format(msg, '44', '49', a)
}

// bg_magenta returns `msg` on a magenta background.
pub fn bg_magenta(msg string, a mem.Allocator) string {
	return format(msg, '45', '49', a)
}

// bg_cyan returns `msg` on a cyan background.
pub fn bg_cyan(msg string, a mem.Allocator) string {
	return format(msg, '46', '49', a)
}

// bg_white returns `msg` on a white background.
pub fn bg_white(msg string, a mem.Allocator) string {
	return format(msg, '47', '49', a)
}

// gray returns `msg` in gray (same as `bright_black`).
pub fn gray(msg string, a mem.Allocator) string {
	return bright_black(msg, a)
}

// bright_black returns `msg` in bright black.
pub fn bright_black(msg string, a mem.Allocator) string {
	return format(msg, '90', '39', a)
}

// bright_red returns `msg` in bright red.
pub fn bright_red(msg string, a mem.Allocator) string {
	return format(msg, '91', '39', a)
}

// bright_green returns `msg` in bright green.
pub fn bright_green(msg string, a mem.Allocator) string {
	return format(msg, '92', '39', a)
}

// bright_yellow returns `msg` in bright yellow.
pub fn bright_yellow(msg string, a mem.Allocator) string {
	return format(msg, '93', '39', a)
}

// bright_blue returns `msg` in bright blue.
pub fn bright_blue(msg string, a mem.Allocator) string {
	return format(msg, '94', '39', a)
}

// bright_magenta returns `msg` in bright magenta.
pub fn bright_magenta(msg string, a mem.Allocator) string {
	return format(msg, '95', '39', a)
}

// bright_cyan returns `msg` in bright cyan.
pub fn bright_cyan(msg string, a mem.Allocator) string {
	return format(msg, '96', '39', a)
}

// bright_white returns `msg` in bright white.
pub fn bright_white(msg string, a mem.Allocator) string {
	return format(msg, '97', '39', a)
}

// bright_bg_black returns `msg` on a bright black background.
pub fn bright_bg_black(msg string, a mem.Allocator) string {
	return format(msg, '100', '49', a)
}

// bright_bg_red returns `msg` on a bright red background.
pub fn bright_bg_red(msg string, a mem.Allocator) string {
	return format(msg, '101', '49', a)
}

// bright_bg_green returns `msg` on a bright green background.
pub fn bright_bg_green(msg string, a mem.Allocator) string {
	return format(msg, '102', '49', a)
}

// bright_bg_yellow returns `msg` on a bright yellow background.
pub fn bright_bg_yellow(msg string, a mem.Allocator) string {
	return format(msg, '103', '49', a)
}

// bright_bg_blue returns `msg` on a bright blue background.
pub fn bright_bg_blue(msg string, a mem.Allocator) string {
	return format(msg, '104', '49', a)
}

// bright_bg_magenta returns `msg` on a bright magenta background.
pub fn bright_bg_magenta(msg string, a mem.Allocator) string {
	return format(msg, '105', '49', a)
}

// bright_bg_cyan returns `msg` on a bright cyan background.
pub fn bright_bg_cyan(msg string, a mem.Allocator) string {
	return format(msg, '106', '49', a)
}

// bright_bg_white returns `msg` on a bright white background.
pub fn bright_bg_white(msg string, a mem.Allocator) string {
	return format(msg, '107', '49', a)
}
