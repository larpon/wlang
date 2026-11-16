// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import gfx.font.mini
$import math
$import mem

pub struct ImageDevice {
	ctx       &gfx.Context
	image     gfx.Image
	allocator mem.Allocator
}

// new_image_device returns a heap allocated device that paints `image` of `ctx`.
// NOTE: `ctx` must outlive the device
pub fn new_image_device(ctx &gfx.Context, image gfx.Image, a mem.Allocator) &ImageDevice {
	alloc :: __pick_allocator(a, context.@allocator)
	return &ImageDevice{
		ctx:        ctx
		image:      image
		allocator:  alloc
		@allocator: alloc
	}
}

// free frees `d`.
pub fn (d &ImageDevice) free() {
	d.allocator.free(d)
}

// set_image sets the image of `d`.
pub fn (d &ImageDevice) set_image(image gfx.Image) {
	d.image = image
}

// device returns `d` as a `Device`.
pub fn (d &ImageDevice) device() Device {
	return Device{
		user_data:   d
		begin_:      fn(user_data &void, cfg BeginConfig) string {
			device := &ImageDevice(user_data)
			device.ctx.begin_pass(target: device.image, load: if cfg.load { .load } else { .clear }, clear_color: cfg.clear_color) or {
				return err.msg()
			}
			return ''
		}
		end_:        fn(user_data &void) {
			device := &ImageDevice(user_data)
			device.ctx.end_pass()
			device.ctx.commit()
		}
		fill_rect_:  fn(user_data &void, x int, y int, width int, height int, color gfx.Color) {
			device := &ImageDevice(user_data)
			device.ctx.set_color(color)
			device.ctx.fill_rect(x, y, width, height)
		}
		draw_line_:  fn(user_data &void, x0 int, y0 int, x1 int, y1 int, color gfx.Color, width int) {
			device := &ImageDevice(user_data)
			device.ctx.set_color(color)
			if width <= 1 {
				device.ctx.draw_line(x0, y0, x1, y1)
				return
			}
			dx :: f32(x1 - x0)
			dy :: f32(y1 - y0)
			length :: math.sqrtf(dx * dx + dy * dy)
			if length == f32(0.0) {
				device.ctx.fill_rect(x0 - width / 2, y0 - width / 2, width, width)
				return
			}
			nx :: int(-dy / length * f32(width) / 2.0)
			ny :: int(dx / length * f32(width) / 2.0)
			device.ctx.fill_triangle(x0 + nx, y0 + ny, x1 + nx, y1 + ny, x1 - nx, y1 - ny)
			device.ctx.fill_triangle(x0 + nx, y0 + ny, x1 - nx, y1 - ny, x0 - nx, y0 - ny)
		}
		draw_text_:  fn(user_data &void, x int, y int, text string, style TextStyle) {
			device := &ImageDevice(user_data)
			if style.text_font != nil {
				baseline :: y + int(style.text_font.ascent_pixels(style.size) + 0.5)
				style.text_font.draw_text(device.ctx, text, x, baseline, size: style.size, color: style.color)
			} else {
				scale :: mini_scale(style.size)
				top :: y + (int(style.size) - mini.c_glyph_size * scale) / 2
				mini.draw_text(device.ctx, text, x, top, color: style.color, scale: scale)
			}
		}
		text_width_: fn(user_data &void, text string, style TextStyle) f32 {
			if style.text_font != nil {
				return style.text_font.text_width(text, style.size)
			}
			return f32(mini.text_width(text, mini_scale(style.size)))
		}
		width:       d.ctx.image_width(d.image)
		height:      d.ctx.image_height(d.image)
	}
}

fn mini_scale(size f32) int {
	scale :: int(size / f32(mini.c_glyph_size) + 0.5)
	return if scale < 1 { 1 } else { scale }
}
