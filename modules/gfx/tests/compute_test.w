$import gfx

fn px(buf []u8, x int, y int, ch int) int {
	return int(buf[(((y * 8) + x) * 4) + ch])
}

fn test_compute() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	img := gfx_context.make_image(width: 8, height: 8, usage: .dynamic) or { panic(err.msg()) }
	buf := []u8{len: 8 * 8 * 4}

	grad := gfx_context.make_shader(
		source: 'compute {
		u = gid.x / img_size.x;
		out_color = vec4(u, 0.0, 0.0, 1.0);
	}'
	) or { panic(err.msg()) }
	gfx_context.dispatch(grad, img) or { panic(err.msg()) }
	gfx_context.read_pixels(img, buf) or { panic(err.msg()) }
	assert px(buf, 0, 0, 0) == 0
	assert px(buf, 7, 0, 0) > 200 // right: u = 7/8 ~ 0.875 -> ~223
	assert px(buf, 4, 0, 0) > px(buf, 1, 0, 0)
	assert px(buf, 3, 5, 0) == px(buf, 3, 1, 0)

	frag := gfx_context.make_shader(source: 'fragment { out_color = v_color; }') or { panic(err.msg()) }
	gfx_context.dispatch(frag, img) or {
		gfx_context.make_pipeline(shader: grad, layout: [gfx.pos2()]) or {
			buf.free()
			gfx_context.free()
			return
		}
		panic('compute shader must not build a pipeline')
	}
	panic('fragment shader must not dispatch')
}
