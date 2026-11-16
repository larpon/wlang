// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import strings

c_term_ascii_ramp :: ' .:-=+*#%@' // maps luminance, dark to bright, to 10 ASCII chars

// TermMode selects how pixels become terminal output.
pub enum TermMode {
	half_block // two pixel rows per text row via '▀' with truecolor fg/bg
	ascii // one pixel per char, luminance mapped to `c_term_ascii_ramp`
	quadrant // 2x2 pixels per cell via Unicode block glyphs like '▚' with truecolor fg/bg
}

// TermDesc configures `term_string`.
@[params]
pub struct TermDesc {
	mode      TermMode = .half_block
	allocator mem.Allocator // backs the returned string, `context.@allocator` per default
}

// cell_width returns the pixel width of one terminal cell in mode `m`.
pub fn (m TermMode) cell_width() int {
	return if m == .quadrant { 2 } else { 1 }
}

// cell_height returns the pixel height of one terminal cell in mode `m`.
pub fn (m TermMode) cell_height() int {
	return if m == .ascii { 1 } else { 2 }
}

// term_string returns pixels of `img` rendered as a terminal string, one text row per line.
pub fn (c &Context) term_string(img Image, desc TermDesc) !string {
	slot :: c.image_slot(img)!
	width :: slot.desc.width
	height :: slot.desc.height
	pixels := []u8{len: width * height * 4, @allocator: c.allocator}
	c.read_pixels(img, pixels) or {
		pixels.free()
		return err
	}
	cells := TermCells{}
	text :: term_string_from_pixels(pixels, width, height, &cells, desc)
	pixels.free()
	return text
}

// term_string_from_pixels returns `width` x `height` rgba8 `pixels` rendered as a terminal string, one text row per line.
// `cells` with a character shows the character instead of the pixels.
pub fn term_string_from_pixels(pixels []u8, width int, height int, cells &TermCells, desc TermDesc) string {
	allocator :: __pick_allocator(desc.allocator, context.@allocator)
	return match desc.mode {
		.ascii { term_ascii(pixels.data, width, height, cells, allocator) }
		.quadrant { term_quadrant(pixels.data, width, height, cells, allocator) }
		.half_block { term_half_block(pixels.data, width, height, cells, allocator) }
	}
}

pub struct TermCells {
	columns int
	rows    int
	chars   []u32 // codepoint of each cell, `0` = no character
	colors  []Color // character color of each cell
}

// make_term_cells returns `columns` x `rows` cells without characters.
pub fn make_term_cells(columns int, rows int, a mem.Allocator) TermCells {
	allocator :: __pick_allocator(a, context.@allocator)
	return TermCells{
		columns: columns
		rows:    rows
		chars:   []u32{len: columns * rows, @allocator: allocator}
		colors:  []Color{len: columns * rows, @allocator: allocator}
	}
}

// set sets cell (`column`, `row`) to `codepoint` in `color`.
// NOTE: Cells outside the grid is ignored
pub fn (cells &TermCells) set(column int, row int, codepoint u32, color Color) {
	if column < 0 || row < 0 || column >= cells.columns || row >= cells.rows {
		return
	}
	cells.chars[row * cells.columns + column] = codepoint
	cells.colors[row * cells.columns + column] = color
}

// clear_rect removes the characters of `columns` x `rows` cells at (`column`, `row`).
pub fn (cells &TermCells) clear_rect(column int, row int, columns int, rows int) {
	for y in row..row + rows {
		for x in column..column + columns {
			cells.set(x, y, 0, Color{})
		}
	}
}

// free frees the memory of `cells`.
pub fn (cells &TermCells) free() {
	cells.chars.free()
	cells.colors.free()
}

// write_char writes the character of cell (`column`, `row`) on a background of `red`, `green` and `blue`.
// write_char returns `false` if the cell has no character.
fn (cells &TermCells) write_char(builder strings.Builder, column int, row int, red u8, green u8, blue u8, has_color bool) bool {
	if column >= cells.columns || row >= cells.rows {
		return false
	}
	codepoint :: cells.chars[row * cells.columns + column]
	if codepoint == 0 {
		return false
	}
	if has_color {
		color :: cells.colors[row * cells.columns + column]
		term_write_color(builder, '\e[38;2;', color.r, color.g, color.b)
		term_write_color(builder, '\e[48;2;', red, green, blue)
	}
	term_write_utf8(builder, codepoint)
	return true
}

fn term_write_utf8(builder strings.Builder, codepoint u32) {
	if codepoint < 0x80 {
		builder.write_byte(u8(codepoint))
	} else if codepoint < 0x800 {
		builder.write_byte(u8(0xC0 | (codepoint >> 6)))
		builder.write_byte(u8(0x80 | (codepoint & 0x3F)))
	} else if codepoint < 0x10000 {
		builder.write_byte(u8(0xE0 | (codepoint >> 12)))
		builder.write_byte(u8(0x80 | ((codepoint >> 6) & 0x3F)))
		builder.write_byte(u8(0x80 | (codepoint & 0x3F)))
	} else {
		builder.write_byte(u8(0xF0 | (codepoint >> 18)))
		builder.write_byte(u8(0x80 | ((codepoint >> 12) & 0x3F)))
		builder.write_byte(u8(0x80 | ((codepoint >> 6) & 0x3F)))
		builder.write_byte(u8(0x80 | (codepoint & 0x3F)))
	}
}

fn term_luminance(red int, green int, blue int) int {
	return ((red * 54) + (green * 183) + (blue * 19)) / 256
}

// term_ascii renders rgba8 `pixels` with one luminance mapped ASCII char per pixel.
fn term_ascii(pixels &u8, width int, height int, cells &TermCells, allocator mem.Allocator) string {
	builder := strings.new_builder((width + 1) * height, allocator)
	for y := 0; y < height; y++ {
		for x := 0; x < width; x++ {
			if cells.write_char(builder, x, y, 0, 0, 0, false) {
				continue
			}
			offset :: ((y * width) + x) * 4
			luminance :: term_luminance(int(pixels[offset]), int(pixels[offset + 1]), int(pixels[offset + 2]))
			builder.write_byte(c_term_ascii_ramp[(luminance * 10) / 256])
		}
		builder.write_string('\n')
	}
	text :: builder.clone(allocator)
	builder.free()
	return text
}

// term_half_block renders the rgba8 `pixels` two pixel rows per text row, as a '▀' with the upper
// pixel as truecolor foreground and the lower pixel as truecolor background.
fn term_half_block(pixels &u8, width int, height int, cells &TermCells, allocator mem.Allocator) string {
	builder := strings.new_builder(width * height * 20, allocator)
	for y := 0; y < height; y += 2 {
		for x := 0; x < width; x++ {
			top :: ((y * width) + x) * 4
			bottom_offset :: if y + 1 < height { (((y + 1) * width) + x) * 4 } else { top }
			if cells.write_char(builder, x, y / 2, u8((int(pixels[top]) + int(pixels[bottom_offset])) / 2), u8((int(pixels[top + 1]) + int(pixels[bottom_offset + 1])) / 2), u8((int(pixels[top + 2]) + int(pixels[bottom_offset + 2])) / 2), true) {
				continue
			}
			term_write_color(builder, '\e[38;2;', pixels[top], pixels[top + 1], pixels[top + 2])
			if y + 1 < height {
				bottom :: (((y + 1) * width) + x) * 4
				term_write_color(builder, '\e[48;2;', pixels[bottom], pixels[bottom + 1], pixels[bottom + 2])
			} else {
				builder.write_string('\e[48;2;0;0;0m')
			}
			builder.write_string('▀')
		}
		builder.write_string('\e[0m\n')
	}
	text :: builder.clone(allocator)
	builder.free()
	return text
}

// term_quadrant_glyph returns the Unicode 2x2 block glyph of `mask`.
// Bit 8 is top-left, 4 top-right, 2 bottom-left and 1 bottom-right.
fn term_quadrant_glyph(mask int) string {
	if mask == 0 {
		return ' '
	}
	if mask == 1 {
		return '▗'
	}
	if mask == 2 {
		return '▖'
	}
	if mask == 3 {
		return '▄'
	}
	if mask == 4 {
		return '▝'
	}
	if mask == 5 {
		return '▐'
	}
	if mask == 6 {
		return '▞'
	}
	if mask == 7 {
		return '▟'
	}
	if mask == 8 {
		return '▘'
	}
	if mask == 9 {
		return '▚'
	}
	if mask == 10 {
		return '▌'
	}
	if mask == 11 {
		return '▙'
	}
	if mask == 12 {
		return '▀'
	}
	if mask == 13 {
		return '▜'
	}
	if mask == 14 {
		return '▛'
	}
	return '█'
}

// term_quadrant renders the rgba8 `pixels` as truecolor block glyphs of 2x2 pixels, split into a bright
// foreground and dark background group by their mid luminance.
fn term_quadrant(pixels &u8, width int, height int, cells &TermCells, allocator mem.Allocator) string {
	builder := strings.new_builder(((width / 2) + 1) * ((height / 2) + 1) * 24, allocator)
	for cell_y := 0; cell_y < height; cell_y += 2 {
		for cell_x := 0; cell_x < width; cell_x += 2 {
			// quadrants in top-left, top-right, bottom-left, bottom-right order, black if out of bounds
			reds := [4]int{}
			greens := [4]int{}
			blues := [4]int{}
			luminances := [4]int{}
			min_luminance := 255
			max_luminance := 0
			for quadrant := 0; quadrant < 4; quadrant++ {
				pixel_x :: cell_x + (quadrant % 2)
				pixel_y :: cell_y + (quadrant / 2)
				if pixel_x < width && pixel_y < height {
					offset :: ((pixel_y * width) + pixel_x) * 4
					reds[quadrant] = int(pixels[offset])
					greens[quadrant] = int(pixels[offset + 1])
					blues[quadrant] = int(pixels[offset + 2])
					luminances[quadrant] = term_luminance(reds[quadrant], greens[quadrant], blues[quadrant])
				}
				if luminances[quadrant] < min_luminance {
					min_luminance = luminances[quadrant]
				}
				if luminances[quadrant] > max_luminance {
					max_luminance = luminances[quadrant]
				}
			}
			luminance_threshold :: (min_luminance + max_luminance) / 2
			is_flat :: (max_luminance - min_luminance) < 8
			mask := 0
			foreground_red := 0
			foreground_green := 0
			foreground_blue := 0
			foreground_count := 0
			background_red := 0
			background_green := 0
			background_blue := 0
			background_count := 0
			for quadrant := 0; quadrant < 4; quadrant++ {
				is_bright :: if is_flat { true } else { luminances[quadrant] >= luminance_threshold }
				if is_bright {
					mask = mask | (8 >> quadrant)
					foreground_red += reds[quadrant]
					foreground_green += greens[quadrant]
					foreground_blue += blues[quadrant]
					foreground_count++
				} else {
					background_red += reds[quadrant]
					background_green += greens[quadrant]
					background_blue += blues[quadrant]
					background_count++
				}
			}
			if cells.write_char(builder, cell_x / 2, cell_y / 2, u8((foreground_red + background_red) / 4), u8((foreground_green + background_green) / 4), u8((foreground_blue + background_blue) / 4), true) {
				continue
			}
			if foreground_count == 0 {
				foreground_count = 1
			}
			if background_count == 0 {
				background_count = 1
			}
			term_write_color(builder, '\e[38;2;', u8(foreground_red / foreground_count), u8(foreground_green / foreground_count), u8(foreground_blue / foreground_count))
			term_write_color(builder, '\e[48;2;', u8(background_red / background_count), u8(background_green / background_count), u8(background_blue / background_count))
			builder.write_string(term_quadrant_glyph(mask))
		}
		builder.write_string('\e[0m\n')
	}
	text :: builder.clone(allocator)
	builder.free()
	return text
}

// term_write_color writes the truecolor escape `sequence_start` followed by `red;green;bluem` into `builder`.
fn term_write_color(builder strings.Builder, sequence_start string, red u8, green u8, blue u8) {
	builder.write_string(sequence_start)
	term_write_decimal(builder, red)
	builder.write_string(';')
	term_write_decimal(builder, green)
	builder.write_string(';')
	term_write_decimal(builder, blue)
	builder.write_string('m')
}

fn term_write_decimal(builder strings.Builder, value u8) {
	number :: int(value)
	if number >= 100 {
		builder.write_byte(u8(48 + (number / 100)))
	}
	if number >= 10 {
		builder.write_byte(u8(48 + ((number / 10) % 10)))
	}
	builder.write_byte(u8(48 + (number % 10)))
}
