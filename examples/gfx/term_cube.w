// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A spinning 3D cube with a 2D HUD drawn on top in the same pass, animated in the terminal.
// Runs headless on the soft backend, `-b c` renders at full speed:
//   cmd/wlang run examples/gfx/term_cube.w

$import gfx
$import math
$import time

c_target_size :: 64
c_frame_count :: 24
c_rotation_per_frame :: f32(0.09)

// App carries the context and the resources the frame loop draws with.
struct App {
	ctx           &gfx.Context
	target        gfx.Image
	vertex_buffer gfx.Buffer
	index_buffer  gfx.Buffer
	shader        gfx.Shader
	pipeline      gfx.Pipeline
	angle         f32
}

// cube_vertices returns 24 vertices (x y z r g b a), 4 per face in one color each:
// +z red, -z orange, +x green, -x teal, +y yellow, -y purple.
fn cube_vertices() []f32 {
	return [
		f32(-1.0), -1.0, 1.0, 0.9, 0.2, 0.25, 1.0,
		1.0, -1.0, 1.0, 0.9, 0.2, 0.25, 1.0,
		1.0, 1.0, 1.0, 0.9, 0.2, 0.25, 1.0,
		-1.0, 1.0, 1.0, 0.9, 0.2, 0.25, 1.0,
		1.0, -1.0, -1.0, 1.0, 0.55, 0.1, 1.0,
		-1.0, -1.0, -1.0, 1.0, 0.55, 0.1, 1.0,
		-1.0, 1.0, -1.0, 1.0, 0.55, 0.1, 1.0,
		1.0, 1.0, -1.0, 1.0, 0.55, 0.1, 1.0,
		1.0, -1.0, 1.0, 0.2, 0.8, 0.4, 1.0,
		1.0, -1.0, -1.0, 0.2, 0.8, 0.4, 1.0,
		1.0, 1.0, -1.0, 0.2, 0.8, 0.4, 1.0,
		1.0, 1.0, 1.0, 0.2, 0.8, 0.4, 1.0,
		-1.0, -1.0, -1.0, 0.15, 0.65, 0.8, 1.0,
		-1.0, -1.0, 1.0, 0.15, 0.65, 0.8, 1.0,
		-1.0, 1.0, 1.0, 0.15, 0.65, 0.8, 1.0,
		-1.0, 1.0, -1.0, 0.15, 0.65, 0.8, 1.0,
		-1.0, 1.0, 1.0, 0.95, 0.85, 0.2, 1.0,
		1.0, 1.0, 1.0, 0.95, 0.85, 0.2, 1.0,
		1.0, 1.0, -1.0, 0.95, 0.85, 0.2, 1.0,
		-1.0, 1.0, -1.0, 0.95, 0.85, 0.2, 1.0,
		-1.0, -1.0, -1.0, 0.6, 0.3, 0.85, 1.0,
		1.0, -1.0, -1.0, 0.6, 0.3, 0.85, 1.0,
		1.0, -1.0, 1.0, 0.6, 0.3, 0.85, 1.0,
		-1.0, -1.0, 1.0, 0.6, 0.3, 0.85, 1.0,
	]
}

fn cube_indices() []u16 {
	indices := []u16{cap: 36}
	for face := 0; face < 6; face++ {
		first :: u16(face * 4)
		indices << first
		indices << (first + 1)
		indices << (first + 2)
		indices << first
		indices << (first + 2)
		indices << (first + 3)
	}
	return indices
}

fn new_app() !&App {
	ctx := gfx.new()!
	target := ctx.make_image(width: c_target_size, height: c_target_size, sample_count: 4)!
	vertices := cube_vertices()
	indices := cube_indices()
	vertex_buffer := ctx.make_buffer(size: vertices.len * 4, data: vertices.data)!
	index_buffer := ctx.make_buffer(usage: .index, size: indices.len * 2, data: indices.data)!
	vertices.free()
	indices.free()
	shader := ctx.make_shader()!
	pipeline := ctx.make_pipeline(
		shader:        shader
		layout:        [gfx.pos3(), gfx.col4()]
		depth_write:   true
		depth_compare: .less_equal
	)!
	ctx.set_aa(true)
	return &App{
		ctx:           ctx
		target:        target
		vertex_buffer: vertex_buffer
		index_buffer:  index_buffer
		shader:        shader
		pipeline:      pipeline
	}
}

fn (a &App) free() {
	a.ctx.destroy_pipeline(a.pipeline)
	a.ctx.destroy_shader(a.shader)
	a.ctx.destroy_buffer(a.index_buffer)
	a.ctx.destroy_buffer(a.vertex_buffer)
	a.ctx.destroy_image(a.target)
	a.ctx.free()
}

fn (a &App) frame() ! {
	a.ctx.begin_pass(target: a.target, clear_color: gfx.rgb(12, 12, 24))!

	model :: gfx.mat4_rotate(gfx.vec3(0.0, 1.0, 0.0), a.angle).mul(gfx.mat4_rotate(gfx.vec3(1.0, 0.0, 0.0), a.angle * 0.6))
	view :: gfx.mat4_look_at(gfx.vec3(0.0, 1.6, 4.2), gfx.vec3(0.0, 0.0, 0.0), gfx.vec3(0.0, 1.0, 0.0))
	projection :: gfx.mat4_perspective(f32(1.05), f32(1.0), f32(0.1), f32(10.0))
	a.ctx.apply_pipeline(a.pipeline)
	a.ctx.apply_bindings(vertex_buffer: a.vertex_buffer, index_buffer: a.index_buffer)
	a.ctx.apply_uniforms(mvp: projection.mul(view).mul(model))
	a.ctx.draw(0, 36)

	a.ctx.set_color(gfx.rgb(230, 230, 230))
	a.ctx.draw_rect(0, 0, c_target_size, c_target_size)
	a.ctx.draw_line(28, 32, 36, 32)
	a.ctx.draw_line(32, 28, 32, 36)
	energy_width :: int(26.0 + (f32(math.sin(f64(a.angle) * 2.0)) * 22.0))
	a.ctx.set_color(gfx.rgb(90, 200, 90))
	a.ctx.fill_rect(4, 57, energy_width, 3)
	a.ctx.set_color(gfx.rgb(160, 160, 160))
	a.ctx.draw_rect(3, 56, 51, 5)

	a.ctx.end_pass()
	a.ctx.commit()
	a.angle += c_rotation_per_frame
}

fn main() {
	app := new_app() or { panic(err.msg()) }
	run_time := time.new_stopwatch()
	print('\e[?25l') // hide the cursor
	for frame := 0; frame < c_frame_count; frame++ {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		app.frame() or { panic(err.msg()) }
		ansi_frame := app.ctx.term_string(app.target) or { panic(err.msg()) }
		print(ansi_frame)
		context.@allocator.free(ansi_frame.str)
		if frame < c_frame_count - 1 {
			print('\e[${c_target_size / 2}A'@temp) // move the cursor back up over the frame
		}
		$if @d.auto_quit {} $else {
			time.sleep(30 * time.millisecond)
		}
	}
	print('\e[?25h')
	app.free()
}
