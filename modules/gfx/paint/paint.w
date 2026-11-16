// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `gfx.paint` is a high-lever 2D painting API over the `gfx` API.
//
// `Painter` draws via `Device` implementations.
//
// ```w
// device := paint.new_term_device(80, 24 * 2, .half_block, context.@allocator)!
// painter := paint.new_painter(device.device())
// painter.begin(clear_color: gfx.rgb(20, 20, 40))!
// painter.set_brush_color(gfx.rgb(60, 60, 90))
// painter.set_pen(paint.Pen{color: gfx.rgb(255, 200, 0), width: 1})
// painter.draw_rect(0, 0, 40, 8) // filled with the brush and outlined with the pen
// painter.draw_text(2, 2, 'Hello W') // in the pen color
// painter.end()
// print(device.string(context.@allocator))
// ```
$import gfx
$import gfx.font

$load './image_device.w'
$load './term_device.w'

c_default_text_size :: f32(16.0)

// BeginConfig configures `Painter.begin`.
@[params]
pub struct BeginConfig {
	clear_color gfx.Color
	load        bool // `true` to keep content of device instead clearing
}

pub struct Device {
	user_data   &void
	begin_      fn (user_data &void, cfg BeginConfig) string // an error message, or `''`
	end_        fn (user_data &void)
	fill_rect_  fn (user_data &void, x int, y int, width int, height int, color gfx.Color)
	draw_line_  fn (user_data &void, x0 int, y0 int, x1 int, y1 int, color gfx.Color, width int) // `width` >= 1
	draw_text_  fn (user_data &void, x int, y int, text string, style TextStyle) // `(x, y)` is top left corner
	text_width_ fn (user_data &void, text string, style TextStyle) f32
	width       int // pixels
	height      int
}

pub struct TextStyle {
	text_font &font.Font // `nil` is the default font of the device
	size      f32 // line height in pixels
	color     gfx.Color
}

// PenStyle selects if a `Pen` strokes.
pub enum PenStyle {
	solid
	none
}

// Pen is how a `Painter` strokes lines and outlines and colors text.
pub struct Pen {
	color gfx.Color = gfx.rgb(255, 255, 255)
	width int = 1 // thickness in pixels
	style PenStyle
}

// BrushStyle selects if a `Brush` fills.
pub enum BrushStyle {
	solid
	none
}

// Brush is how a `Painter` fills shapes.
pub struct Brush {
	color gfx.Color = gfx.rgb(255, 255, 255)
	style BrushStyle
}

pub struct Painter {
	device      Device
	pen         Pen
	brush       Brush
	text_font   &font.Font
	text_size   f32 = c_default_text_size
	is_painting bool
}

// new_painter returns a heap allocated painter of `device`.
pub fn new_painter(device Device) &Painter {
	return &Painter{
		device:    device
		text_font: nil
	}
}

// free frees `p`.
pub fn (p &Painter) free() {
	context.@allocator.free(p)
}

// begin begins painting on the device of `p`.
pub fn (p &Painter) begin(cfg BeginConfig) ! {
	if p.is_painting {
		return error('gfx.paint: `begin` called twice (missing `end()`?)')
	}
	message :: p.device.begin_(p.device.user_data, cfg)
	if message.len > 0 {
		return error(message)
	}
	p.is_painting = true
}

// end ends painting on the device of `p`.
pub fn (p &Painter) end() {
	if !p.is_painting {
		return
	}
	p.device.end_(p.device.user_data)
	p.is_painting = false
}

// width returns width of the device of `p` in pixels.
pub fn (p &Painter) width() int {
	return p.device.width
}

// height returns height of the device of `p` in pixels.
pub fn (p &Painter) height() int {
	return p.device.height
}

// set_pen sets the pen of lines, outlines and text.
pub fn (p &Painter) set_pen(pen Pen) {
	p.pen = pen
}

// set_pen_color sets a solid pen of `color` and keeps the width of the pen.
pub fn (p &Painter) set_pen_color(color gfx.Color) {
	p.pen = Pen{
		...p.pen
		color: color
		style: .solid
	}
}

// set_brush sets the brush of filled shapes.
pub fn (p &Painter) set_brush(brush Brush) {
	p.brush = brush
}

// set_brush_color sets a solid brush of `color`.
pub fn (p &Painter) set_brush_color(color gfx.Color) {
	p.brush = Brush{
		color: color
	}
}

// set_font sets font of text, or the default font of the device if `text_font` is `nil`.
pub fn (p &Painter) set_font(text_font &font.Font) {
	p.text_font = text_font
}

// set_text_size sets line height of text in pixels.
pub fn (p &Painter) set_text_size(size f32) {
	p.text_size = size
}

// text_style returns text style of `p` with line height `size`, or the text size of `p` if `size` is `0.0`.
pub fn (p &Painter) text_style(size f32) TextStyle {
	return TextStyle{
		text_font: p.text_font
		size:      if size > 0.0 { size } else { p.text_size }
		color:     p.pen.color
	}
}

// fill_rect fills `width` x `height` rectangle at (`x`, `y`) with `brush`.
// NOTE: pen and brush of `p` are not used or mutated
pub fn (p &Painter) fill_rect(x int, y int, width int, height int, brush Brush) {
	assert p.is_painting, '`fill_rect` called outside of `begin`/`end`'
	if brush.style == .solid {
		p.fill(x, y, width, height, brush.color)
	}
}

// draw_rect draws `width` x `height` rectangle at (`x`, `y`).
pub fn (p &Painter) draw_rect(x int, y int, width int, height int) {
	assert p.is_painting, '`draw_rect` called outside of `begin`/`end`'
	p.fill_rect(x, y, width, height, p.brush)
	if p.pen.style == .none || p.pen.width < 1 {
		return
	}
	color :: p.pen.color
	edge :: p.pen.width
	if edge * 2 >= width || edge * 2 >= height {
		// edges cover the rectangle
		p.fill(x, y, width, height, color)
		return
	}
	p.fill(x, y, width, edge, color)
	p.fill(x, y + height - edge, width, edge, color)
	p.fill(x, y + edge, edge, height - 2 * edge, color)
	p.fill(x + width - edge, y + edge, edge, height - 2 * edge, color)
}

// draw_line draws line from (`x0`, `y0`) to (`x1`, `y1`) using current `Pen`.
pub fn (p &Painter) draw_line(x0 int, y0 int, x1 int, y1 int) {
	assert p.is_painting, '`draw_line` called outside of `begin`/`end`'
	if p.pen.style == .solid && p.pen.width >= 1 {
		p.device.draw_line_(p.device.user_data, x0, y0, x1, y1, p.pen.color, p.pen.width)
	}
}

fn (p &Painter) fill(x int, y int, width int, height int, color gfx.Color) {
	if width > 0 && height > 0 {
		p.device.fill_rect_(p.device.user_data, x, y, width, height, color)
	}
}

// TextConfig configures `Painter.draw_text` and `Painter.text_width`.
@[params]
pub struct TextConfig {
	size f32 // line height in pixels, `0.0` = text size of the painter
}

// draw_text draws one line of `text` with top left corner at (`x`, `y`) using current `Pen` color.
pub fn (p &Painter) draw_text(x int, y int, text string, cfg TextConfig) {
	assert p.is_painting, '`draw_text` called outside of `begin`/`end`'
	if p.pen.style == .none {
		return
	}
	p.device.draw_text_(p.device.user_data, x, y, text, p.text_style(cfg.size))
}

// text_width returns the width of `text` in pixels.
pub fn (p &Painter) text_width(text string, cfg TextConfig) f32 {
	return p.device.text_width_(p.device.user_data, text, p.text_style(cfg.size))
}
