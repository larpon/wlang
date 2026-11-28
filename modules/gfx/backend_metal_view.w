// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Window presentation of the Metal backend. A window view hosts a `CAMetalLayer`, `present` draws the window image
// into the next drawable of the layer on the GPU and queues the drawable for the display without waiting. The window
// image stays an ordinary image, it keeps its content between frames and `read_pixels` reads it.

c_mtl_pixel_format_bgra8 :: u64(80) // `MTLPixelFormatBGRA8Unorm`, a drawable format of `CAMetalLayer`
c_mtl_load_action_dont_care :: u64(0) // `MTLLoadActionDontCare`
c_mtl_present_msl :: '#include <metal_stdlib>
using namespace metal;
struct PresentOut {
	float4 pos [[position]];
	float2 uv;
};
// one triangle covers the clip space square, uv 0,0 is the top left of the window image
vertex PresentOut present_vs(uint vertex_id [[vertex_id]]) {
	float2 uv = float2(float((vertex_id << 1) & 2), float(vertex_id & 2));
	PresentOut out;
	out.pos = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
	out.uv = uv;
	return out;
}
fragment float4 present_fs(PresentOut input [[stage_in]], texture2d<float> tex [[texture(0)]]) {
	constexpr sampler smp(filter::nearest, address::clamp_to_edge);
	return tex.sample(smp, input.uv);
}
' // MSL of the window image copy into a drawable

// mtl_make_view_layer returns a retained `CAMetalLayer` hosted by `NSView` `view`, with drawables of `width` x `height`
// pixels, paced to the display if `is_vsync`.
fn (c &Context) mtl_make_view_layer(view &void, width int, height int, scale f64, is_vsync bool) !&void {
	m := c.mtl_state()
	o := &m.objc
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	layer :: o.send(o.send(o.class_of('CAMetalLayer'), o.sel('layer')), o.sel('retain'))
	if layer == nil {
		return error('gfx: creating a CAMetalLayer failed'@error)
	}
	o.send_ptr(layer, o.sel('setDevice:'), m.device)
	o.send_u64(layer, o.sel('setPixelFormat:'), c_mtl_pixel_format_bgra8)
	// drawables are only render targets of the copy, which lets Metal optimize them for the display
	o.send_bool(layer, o.sel('setFramebufferOnly:'), i8(1))
	o.send_bool(layer, o.sel('setOpaque:'), i8(1))
	o.send_bool(layer, o.sel('setDisplaySyncEnabled:'), if is_vsync { i8(1) } else { i8(0) })
	c.mtl_resize_view_layer(layer, width, height, scale)
	// a layer hosting view draws only its layer
	o.send_ptr(view, o.sel('setLayer:'), layer)
	o.send_bool(view, o.sel('setWantsLayer:'), i8(1))
	return layer
}

// mtl_resize_view_layer sets the drawable size of `layer` to `width` x `height` pixels at `scale` pixels per point.
fn (c &Context) mtl_resize_view_layer(layer &void, width int, height int, scale f64) {
	o :: &c.mtl_state().objc
	o.send_f64(layer, o.sel('setContentsScale:'), scale)
	// `drawableSize` is a `CGSize`, two `f64`
	o.send_pair(layer, o.sel('setDrawableSize:'), f64(width), f64(height))
}

fn (c &Context) mtl_set_view_layer_vsync(layer &void, is_vsync bool) {
	o :: &c.mtl_state().objc
	o.send_bool(layer, o.sel('setDisplaySyncEnabled:'), if is_vsync { i8(1) } else { i8(0) })
}

fn (c &Context) mtl_discard_view_layer(layer &void) {
	c.mtl_state().release(layer)
}

// mtl_present_view_layer copies window image `image` into the next drawable of `layer` and queues the drawable for
// the display. With vsync, `nextDrawable` waits while all drawables of the layer are queued, which paces the frames.
fn (c &Context) mtl_present_view_layer(layer &void, image Image) ! {
	m := c.mtl_state()
	o := &m.objc
	slot :: c.image_slot(image)!
	if m.present_pipeline == nil {
		m.present_pipeline = c.mtl_make_present_pipeline()!
	}
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	drawable :: o.send(layer, o.sel('nextDrawable'))
	if drawable == nil {
		// no drawable within a second, the frame is dropped
		return
	}
	descriptor :: o.send(o.class_of('MTLRenderPassDescriptor'), o.sel('renderPassDescriptor'))
	color :: o.send_u64(o.send(descriptor, o.sel('colorAttachments')), o.sel('objectAtIndexedSubscript:'), 0)
	o.send_ptr(color, o.sel('setTexture:'), o.send(drawable, o.sel('texture')))
	o.send_u64(color, o.sel('setLoadAction:'), c_mtl_load_action_dont_care)
	o.send_u64(color, o.sel('setStoreAction:'), c_mtl_store_action_store)
	command_buffer :: o.send(m.queue, o.sel('commandBuffer'))
	encoder :: o.send_ptr(command_buffer, o.sel('renderCommandEncoderWithDescriptor:'), descriptor)
	o.send_ptr(encoder, o.sel('setRenderPipelineState:'), m.present_pipeline)
	o.send_ptr_u64(encoder, o.sel('setFragmentTexture:atIndex:'), slot.mtl_texture, 0)
	o.send_u64_u64_u64(encoder, o.sel('drawPrimitives:vertexStart:vertexCount:'), c_mtl_primitive_triangle, 0, 3)
	o.send(encoder, o.sel('endEncoding'))
	o.send_ptr(command_buffer, o.sel('presentDrawable:'), drawable)
	m.commit(command_buffer)
}

// mtl_make_present_pipeline returns a new `MTLRenderPipelineState` of the window image copy into a drawable.
fn (c &Context) mtl_make_present_pipeline() !&void {
	m := c.mtl_state()
	o := &m.objc
	pool :: o.pool_push()
	defer {
		o.pool_pop(pool)
	}
	library :: c.mtl_make_library(c_mtl_present_msl.clone(c.allocator))!
	vertex_fn :: o.send_ptr(library, o.sel('newFunctionWithName:'), o.ns_string('present_vs'))
	fragment_fn :: o.send_ptr(library, o.sel('newFunctionWithName:'), o.ns_string('present_fs'))
	descriptor :: o.send(o.send(o.class_of('MTLRenderPipelineDescriptor'), o.sel('alloc')), o.sel('init'))
	o.send_ptr(descriptor, o.sel('setVertexFunction:'), vertex_fn)
	o.send_ptr(descriptor, o.sel('setFragmentFunction:'), fragment_fn)
	color :: o.send_u64(o.send(descriptor, o.sel('colorAttachments')), o.sel('objectAtIndexedSubscript:'), 0)
	o.send_u64(color, o.sel('setPixelFormat:'), c_mtl_pixel_format_bgra8)
	error_object := &void(nil)
	state :: o.send_ptr_ptr(m.device, o.sel('newRenderPipelineStateWithDescriptor:error:'), descriptor, &void(&error_object))
	pipeline_error :: if state == nil { o.error_message(error_object, context.temp_allocator) } else { '' }
	m.release(descriptor)
	m.release(fragment_fn)
	m.release(vertex_fn)
	m.release(library)
	if state == nil {
		return error('gfx: creating the Metal present pipeline failed: ${pipeline_error}'@error)
	}
	return state
}
