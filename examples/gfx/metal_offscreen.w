// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Renders offscreen through the Metal backend on macOS
//   wlang -d gfx_backend=metal run examples/gfx/metal_offscreen.w

$import gfx

c_target_size :: 16

fn pixel_at(pixels []u8, x int, y int) gfx.Color {
	offset :: ((y * c_target_size) + x) * 4
	return gfx.Color{
		r: pixels[offset]
		g: pixels[offset + 1]
		b: pixels[offset + 2]
		a: pixels[offset + 3]
	}
}

fn main() {
	ctx := gfx.new() or {
		println('metal offscreen skipped: ${err.msg()}')
		return
	}
	target := ctx.make_image(width: c_target_size, height: c_target_size) or { panic(err.msg()) }
	pixels := []u8{len: c_target_size * c_target_size * 4}

	ctx.begin_pass(target: target, clear_color: gfx.rgb(30, 60, 90)) or { panic(err.msg()) }
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 8, 8) == gfx.rgb(30, 60, 90)

	gradient_vertices := [
		f32(-1.0), -1.0, 1.0, 0.0, 0.0, 1.0,
		1.0, -1.0, 0.0, 1.0, 0.0, 1.0,
		-1.0, 1.0, 1.0, 0.0, 0.0, 1.0,
		1.0, 1.0, 0.0, 1.0, 0.0, 1.0,
	]
	quad_indices := [u16(0), 1, 2, 2, 1, 3]
	gradient_buffer := ctx.make_buffer(size: gradient_vertices.len * 4, data: gradient_vertices.data) or {
		panic(err.msg())
	}
	index_buffer := ctx.make_buffer(usage: .index, size: quad_indices.len * 2, data: quad_indices.data) or {
		panic(err.msg())
	}
	shader := ctx.make_shader() or { panic(err.msg()) }
	gradient_pipeline := ctx.make_pipeline(shader: shader, layout: [gfx.pos2(), gfx.col4()]) or { panic(err.msg()) }
	ctx.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	ctx.apply_pipeline(gradient_pipeline)
	ctx.apply_bindings(vertex_buffer: gradient_buffer, index_buffer: index_buffer)
	ctx.apply_uniforms(mvp: gfx.mat4_identity())
	ctx.draw(0, 6)
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(target, pixels) or { panic(err.msg()) }
	left_edge :: pixel_at(pixels, 0, 8)
	right_edge :: pixel_at(pixels, c_target_size - 1, 8)
	assert left_edge.r > 200 && left_edge.g < 60
	assert right_edge.g > 200 && right_edge.r < 60

	// 2x2 texture (red, green / blue, white) stretched over quad
	texture := ctx.make_image(width: 2, height: 2, usage: .dynamic) or { panic(err.msg()) }
	texels := [u8(255), 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]
	ctx.update_image(texture, texels) or { panic(err.msg()) }
	textured_vertices := [
		f32(-1.0), -1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 1.0,
		1.0, -1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,
		-1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0,
		1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0,
	]
	textured_buffer := ctx.make_buffer(size: textured_vertices.len * 4, data: textured_vertices.data) or {
		panic(err.msg())
	}
	textured_pipeline := ctx.make_pipeline(shader: shader, layout: [gfx.pos2(), gfx.col4(), gfx.uv2()]) or {
		panic(err.msg())
	}
	ctx.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	ctx.apply_pipeline(textured_pipeline)
	ctx.apply_bindings(vertex_buffer: textured_buffer, index_buffer: index_buffer, image: texture)
	ctx.apply_uniforms(mvp: gfx.mat4_identity())
	ctx.draw(0, 6)
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 3, 3).r > 200
	assert pixel_at(pixels, 12, 3).g > 200
	assert pixel_at(pixels, 3, 12).b > 200

	// W shader dialect fragment translated to MSL
	magenta_shader := ctx.make_shader(source: 'fragment { out_color = vec4(1.0, 0.0, 1.0, 1.0); }') or {
		panic(err.msg())
	}
	magenta_pipeline := ctx.make_pipeline(shader: magenta_shader, layout: [gfx.pos2(), gfx.col4()]) or {
		panic(err.msg())
	}
	ctx.begin_pass(target: target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	ctx.apply_pipeline(magenta_pipeline)
	ctx.apply_bindings(vertex_buffer: gradient_buffer, index_buffer: index_buffer)
	ctx.apply_uniforms(mvp: gfx.mat4_identity())
	ctx.draw(0, 6)
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(target, pixels) or { panic(err.msg()) }
	center :: pixel_at(pixels, 8, 8)
	assert center.r > 200 && center.g < 60 && center.b > 200

	// W shader dialect compute shader translated to MSL kernel
	gradient_shader := ctx.make_shader(source: 'compute { out_color = vec4(gid.x / img_size.x, gid.y / img_size.y, 0.0, 1.0); }') or {
		panic(err.msg())
	}
	ctx.dispatch(gradient_shader, target) or { panic(err.msg()) }
	ctx.read_pixels(target, pixels) or { panic(err.msg()) }
	assert pixel_at(pixels, 0, 0).r < 20 && pixel_at(pixels, 0, 0).g < 20
	assert pixel_at(pixels, c_target_size - 1, 0).r > 200
	assert pixel_at(pixels, 0, c_target_size - 1).g > 200

	textured_vertices.free()
	texels.free()
	quad_indices.free()
	gradient_vertices.free()
	pixels.free()
	ctx.free()
	println('metal offscreen ok')
}
