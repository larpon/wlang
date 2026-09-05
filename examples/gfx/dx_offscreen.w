// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Renders offscreen through the Direct3D 12 backend on vkd3d and reads the result back. The vkd3d
// headers need a full C compiler (`-cc cc`) and vkd3d a Vulkan driver, e.g. Mesa lavapipe:
//   VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json \
//     cmd/wlang -b c -cc cc -d gfx_backend=dx run examples/gfx/dx_offscreen.w

$import gfx

c_triangle_size :: 64

fn pixel_at(pixels []u8, width int, x int, y int) gfx.Color {
	offset :: ((y * width) + x) * 4
	return gfx.Color{
		r: pixels[offset]
		g: pixels[offset + 1]
		b: pixels[offset + 2]
		a: pixels[offset + 3]
	}
}

fn main() {
	ctx := gfx.new() or {
		println('no DirectX device: skipping (${err.msg()})')
		return
	}
	background :: gfx.rgb(30, 60, 90)

	clear_target := ctx.make_image(width: 16, height: 16) or { panic(err.msg()) }
	clear_pixels := []u8{len: 16 * 16 * 4}
	ctx.begin_pass(target: clear_target, clear_color: background) or { panic(err.msg()) }
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(clear_target, clear_pixels) or { panic(err.msg()) }
	assert pixel_at(clear_pixels, 16, 8, 8) == background

	// the texture round-trips through D3D12 upload and readback buffers
	texture := ctx.make_image(width: 2, height: 2, usage: .dynamic) or { panic(err.msg()) }
	texels := [u8(255), 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 200, 200, 200, 255]
	ctx.update_image(texture, texels) or { panic(err.msg()) }
	texture_pixels := []u8{len: 2 * 2 * 4}
	ctx.read_pixels(texture, texture_pixels) or { panic(err.msg()) }
	assert pixel_at(texture_pixels, 2, 0, 0) == gfx.rgb(255, 0, 0)
	assert pixel_at(texture_pixels, 2, 1, 1) == gfx.rgb(200, 200, 200)

	// pos3 + col4 in clip space: a red top, a green right and a blue left vertex
	triangle_target := ctx.make_image(width: c_triangle_size, height: c_triangle_size) or { panic(err.msg()) }
	vertices := [
		f32(0.0), -0.7, 0.0, 1.0, 0.0, 0.0, 1.0,
		0.7, 0.7, 0.0, 0.0, 1.0, 0.0, 1.0,
		-0.7, 0.7, 0.0, 0.0, 0.0, 1.0, 1.0,
	]
	vertex_buffer := ctx.make_buffer(size: vertices.len * 4, data: vertices.data) or { panic(err.msg()) }
	shader := ctx.make_shader() or { panic(err.msg()) }
	pipeline := ctx.make_pipeline(shader: shader, layout: [gfx.pos3(), gfx.col4()]) or { panic(err.msg()) }
	ctx.begin_pass(target: triangle_target, clear_color: background) or { panic(err.msg()) }
	ctx.apply_pipeline(pipeline)
	ctx.apply_bindings(vertex_buffer: vertex_buffer)
	ctx.apply_uniforms(mvp: gfx.mat4_identity())
	ctx.draw(0, 3)
	ctx.end_pass()
	ctx.commit()
	triangle_pixels := []u8{len: c_triangle_size * c_triangle_size * 4}
	ctx.read_pixels(triangle_target, triangle_pixels) or { panic(err.msg()) }
	assert pixel_at(triangle_pixels, c_triangle_size, 0, 0) == background
	drawn_pixels := 0
	has_red := false
	has_green := false
	has_blue := false
	for y := 0; y < c_triangle_size; y++ {
		for x := 0; x < c_triangle_size; x++ {
			pixel :: pixel_at(triangle_pixels, c_triangle_size, x, y)
			if pixel == background {
				continue
			}
			drawn_pixels++
			has_red = has_red || (pixel.r > 180 && pixel.g < 80 && pixel.b < 80)
			has_green = has_green || (pixel.g > 180 && pixel.r < 80 && pixel.b < 80)
			has_blue = has_blue || (pixel.b > 180 && pixel.r < 80 && pixel.g < 80)
		}
	}
	assert drawn_pixels > 400 && drawn_pixels < 1400
	assert has_red && has_green && has_blue

	// 2D primitives land top-down at the requested pixels, same as the soft backend
	rect_target := ctx.make_image(width: 32, height: 32) or { panic(err.msg()) }
	ctx.begin_pass(target: rect_target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	ctx.set_color(gfx.rgb(255, 0, 0))
	ctx.fill_rect(2, 2, 8, 4)
	ctx.end_pass()
	ctx.commit()
	rect_pixels := []u8{len: 32 * 32 * 4}
	ctx.read_pixels(rect_target, rect_pixels) or { panic(err.msg()) }
	assert pixel_at(rect_pixels, 32, 5, 4) == gfx.rgb(255, 0, 0)
	assert pixel_at(rect_pixels, 32, 16, 16) == gfx.rgb(0, 0, 0)

	// a W shader dialect fragment cross-compiled to HLSL/DXBC, ignoring the vertex color
	blue_shader := ctx.make_shader(source: 'fragment { out_color = vec4(0.0, 0.0, 1.0, 1.0); }') or {
		panic(err.msg())
	}
	blue_pipeline := ctx.make_pipeline(shader: blue_shader, layout: [gfx.pos3(), gfx.col4()]) or {
		panic(err.msg())
	}
	ctx.begin_pass(target: triangle_target, clear_color: gfx.rgb(0, 0, 0)) or { panic(err.msg()) }
	ctx.apply_pipeline(blue_pipeline)
	ctx.apply_bindings(vertex_buffer: vertex_buffer)
	ctx.apply_uniforms(mvp: gfx.mat4_identity())
	ctx.draw(0, 3)
	ctx.end_pass()
	ctx.commit()
	ctx.read_pixels(triangle_target, triangle_pixels) or { panic(err.msg()) }
	assert pixel_at(triangle_pixels, c_triangle_size, 32, 32) == gfx.rgb(0, 0, 255)

	rect_pixels.free()
	triangle_pixels.free()
	vertices.free()
	texture_pixels.free()
	texels.free()
	clear_pixels.free()
	ctx.free()
	println('dx offscreen ok')
}
