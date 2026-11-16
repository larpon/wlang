// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import mem

// TermDevice is paint device for rendering to terminals and consoles.

pub struct TermDevice {
	mode      gfx.TermMode
	width     int // pixels
	height    int
	pixels    []u8 // rgba8
	cells     gfx.TermCells
	allocator mem.Allocator
}

// new_term_device returns a heap allocated device of `width` x `height` pixels in terminal mode `mode`.
// A half block cell is 1 x 2 pixels, so 80 x 48 pixels fill 80 x 24 terminal cells.
pub fn new_term_device(width int, height int, mode gfx.TermMode, a mem.Allocator) !&TermDevice {
	if width <= 0 || height <= 0 {
		return error('gfx.paint: a terminal device needs positive dimensions, got ${width}x${height}'@error)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	return &TermDevice{
		mode:       mode
		width:      width
		height:     height
		pixels:     []u8{len: width * height * 4, @allocator: alloc}
		cells:      gfx.make_term_cells((width + mode.cell_width() - 1) / mode.cell_width(), (height + mode.cell_height() - 1) / mode.cell_height(), alloc)
		allocator:  alloc
		@allocator: alloc
	}
}

// free frees `d`.
pub fn (d &TermDevice) free() {
	d.pixels.free()
	d.cells.free()
	d.allocator.free(d)
}

// string returns the content of `d` as a terminal string, one text row per line.
pub fn (d &TermDevice) string(a mem.Allocator) string {
	return gfx.term_string_from_pixels(d.pixels, d.width, d.height, &d.cells, mode: d.mode, allocator: a)
}

// copy_image copies the pixels of `image` of `ctx` to `d`, for example a 3D scene to paint text on.
// The top left `d.width` x `d.height` pixels of `image` are copied and the text of `d` is removed.
pub fn (d &TermDevice) copy_image(ctx &gfx.Context, image gfx.Image) ! {
	width :: if ctx.image_width(image) < d.width { ctx.image_width(image) } else { d.width }
	height :: if ctx.image_height(image) < d.height { ctx.image_height(image) } else { d.height }
	ctx.read_region(image, 0, 0, width, height, d.pixels)!
	if width < d.width {
		// `read_region` packs rows of `width` pixels, so they are spread to rows of `d.width` pixels from the end
		for row := height - 1; row >= 0; row-- {
			for column := width - 1; column >= 0; column-- {
				for channel in 0..4 {
					d.pixels[(row * d.width + column) * 4 + channel] = d.pixels[(row * width + column) * 4 + channel]
				}
			}
		}
		for row in 0..height {
			for offset in (row * d.width + width) * 4..(row + 1) * d.width * 4 {
				d.pixels[offset] = 0
			}
		}
	}
	d.cells.clear_rect(0, 0, d.cells.columns, d.cells.rows)
}

fn (d &TermDevice) set_pixel(x int, y int, color gfx.Color) {
	if x < 0 || y < 0 || x >= d.width || y >= d.height {
		return
	}
	offset :: (y * d.width + x) * 4
	d.pixels[offset] = color.r
	d.pixels[offset + 1] = color.g
	d.pixels[offset + 2] = color.b
	d.pixels[offset + 3] = 255
}

// clear_cells removes the characters of the cells that the pixel rectangle covers, so shapes paint over text.
fn (d &TermDevice) clear_cells(x int, y int, width int, height int) {
	cell_width :: d.mode.cell_width()
	cell_height :: d.mode.cell_height()
	column :: x / cell_width
	row :: y / cell_height
	d.cells.clear_rect(column, row, (x + width - 1) / cell_width - column + 1, (y + height - 1) / cell_height - row + 1)
}

// device returns `d` as a `Device`.
pub fn (d &TermDevice) device() Device {
	return Device{
		user_data:   d
		begin_:      fn(user_data &void, cfg BeginConfig) string {
			device := &TermDevice(user_data)
			if !cfg.load {
				for y in 0..device.height {
					for x in 0..device.width {
						device.set_pixel(x, y, cfg.clear_color)
					}
				}
				device.cells.clear_rect(0, 0, device.cells.columns, device.cells.rows)
			}
			return ''
		}
		end_:        fn(user_data &void) {}
		fill_rect_:  fn(user_data &void, x int, y int, width int, height int, color gfx.Color) {
			device := &TermDevice(user_data)
			for row in y..y + height {
				for column in x..x + width {
					device.set_pixel(column, row, color)
				}
			}
			device.clear_cells(x, y, width, height)
		}
		draw_line_:  fn(user_data &void, x0 int, y0 int, x1 int, y1 int, color gfx.Color, width int) {
			device := &TermDevice(user_data)
			dx :: if x1 > x0 { x1 - x0 } else { x0 - x1 }
			dy :: if y1 > y0 { y0 - y1 } else { y1 - y0 }
			step_x :: if x0 < x1 { 1 } else { -1 }
			step_y :: if y0 < y1 { 1 } else { -1 }
			x := x0
			y := y0
			error_term := dx + dy
			for {
				for row in y - (width - 1) / 2..y + width / 2 + 1 {
					for column in x - (width - 1) / 2..x + width / 2 + 1 {
						device.set_pixel(column, row, color)
					}
				}
				device.clear_cells(x - (width - 1) / 2, y - (width - 1) / 2, width, width)
				if x == x1 && y == y1 {
					break
				}
				twice :: 2 * error_term
				if twice >= dy {
					error_term += dy
					x += step_x
				}
				if twice <= dx {
					error_term += dx
					y += step_y
				}
			}
		}
		draw_text_:  fn(user_data &void, x int, y int, text string, style TextStyle) {
			device := &TermDevice(user_data)
			row :: (y + int(style.size / 2.0)) / device.mode.cell_height()
			column := x / device.mode.cell_width()
			index := 0
			for index < int(text.len) {
				length :: text[index].utf8_char_len()
				codepoint :: if index + length > int(text.len) {
					u32(0xfffd)
				} else {
					u32(__utf8_decode(text.str, index, length))
				}
				device.cells.set(column, row, codepoint, style.color)
				column++
				index += length
			}
		}
		text_width_: fn(user_data &void, text string, style TextStyle) f32 {
			device := &TermDevice(user_data)
			count := 0
			for index := 0; index < int(text.len); index += text[index].utf8_char_len() {
				count++
			}
			return f32(count * device.mode.cell_width())
		}
		width:       d.width
		height:      d.height
	}
}
