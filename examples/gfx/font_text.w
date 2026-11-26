// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Anti-aliased TrueType text from a system font with the pure W `gfx.font` engine, printed to the terminal:
//   wlang run examples/gfx/font_text.w

$import gfx
$import gfx.font
$import os.font as system_font

c_target_width :: 110
c_target_height :: 48
c_title :: 'Hello, W!'
c_title_size :: f32(20.0)
c_subtitle_size :: f32(11.0)
c_margin :: 4

// App carries the context, the render target and the loaded font.
struct App {
	ctx       &gfx.Context
	target    gfx.Image
	text_font &font.Font
}

fn new_app(font_path string) !&App {
	ctx := gfx.new()!
	return &App{
		ctx:       ctx
		target:    ctx.make_image(width: c_target_width, height: c_target_height)!
		text_font: font.load_from_file(font_path, context.@allocator)!
	}
}

fn (a &App) free() {
	a.text_font.free()
	a.ctx.free()
}

fn (a &App) render() ! {
	title_baseline :: c_margin + int(a.text_font.ascent_pixels(c_title_size))
	underline_y :: title_baseline + 3
	subtitle_baseline :: underline_y + int(a.text_font.line_height(c_subtitle_size)) + 4

	a.ctx.begin_pass(target: a.target, clear_color: gfx.rgb(16, 18, 30))!
	a.text_font.draw_text(a.ctx, c_title, c_margin + 1, title_baseline + 1, size: c_title_size, color: gfx.rgb(0, 0, 0))
	a.text_font.draw_text(a.ctx, c_title, c_margin, title_baseline, size: c_title_size, color: gfx.rgb(255, 210, 80))
	a.ctx.set_color(gfx.rgb(200, 90, 40))
	a.ctx.fill_rect(c_margin, underline_y, int(a.text_font.text_width(c_title, c_title_size)), 2)
	a.text_font.draw_text(a.ctx, 'pure W TrueType', c_margin, subtitle_baseline,
		size:  c_subtitle_size
		color: gfx.rgb(150, 200, 255)
	)
	a.ctx.end_pass()
	a.ctx.commit()
}

fn main() {
	font_path :: system_font.default(filter: system_font.filter_fn_is_ttf, allocator: context.temp_allocator) or {
		panic(err.msg())
	}
	app := new_app(font_path) or { panic(err.msg()) }
	app.render() or { panic(err.msg()) }
	ansi_frame := app.ctx.term_string(app.target) or { panic(err.msg()) }
	print(ansi_frame)
	context.@allocator.free(ansi_frame.str)
	title_width :: app.text_font.text_width(c_title, c_title_size)
	println('font: ${font_path}'@temp)
	println('text_width("${c_title}", ${int(c_title_size)}px) = ${int(title_width)}px'@temp)
	app.free()
}
