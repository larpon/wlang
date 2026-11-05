// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

libdx :: $system_library 'vkd3d'

$c libdx {
	#include "@code.dir/backend_dx_shim.h"
	$flag .c -I/usr/include/vkd3d
	$flag .c @code.dir/backend_dx_shim.c
	$flag .ld -lvkd3d -lvkd3d-utils
}

fn dx_setup() &void $foreign libdx
fn dx_shutdown(ctx &void) $foreign libdx
fn dx_make_image(ctx &void, width int, height int, sample_count int) &void $foreign libdx
fn dx_discard_image(image &void) $foreign libdx
fn dx_clear(ctx &void, image &void, r f32, g f32, b f32, a f32) $foreign libdx
fn dx_resolve(ctx &void, image &void) $foreign libdx
fn dx_read_region(ctx &void, image &void, x int, y int, width int, height int, dst &u8) $foreign libdx
fn dx_update_image(ctx &void, image &void, width int, height int, src &u8) $foreign libdx
fn dx_make_buffer(ctx &void, size int, data &u8) &void $foreign libdx
fn dx_discard_buffer(buffer &void) $foreign libdx
fn dx_update_buffer(buffer &void, data &u8, size int) $foreign libdx
fn dx_make_pipeline(ctx &void, ps_hlsl &char, position_offset int, position_components int, color_offset int, is_color_ubyte4n int, uv_offset int, primitive int, is_depth_write int, depth_compare int) &void $foreign libdx
fn dx_discard_pipeline(pipeline &void) $foreign libdx
fn dx_draw_pipeline(ctx &void, image &void, pipeline &void, vertex_buf &void, vertex_buf_size int, stride int, index_buf &void, index_buf_size int, base int, count int, constants &f32, texture &void, sampler &int, rects &int) $foreign libdx
fn dx_draw(ctx &void, image &void, width int, height int, vertex_buf &void, stride int, base int, count int, mvp &f32, tint &f32, topology int, pipeline &void, scissor &int) $foreign libdx
fn dx_dispatch(ctx &void, image &void, width int, height int, cs_hlsl &char) int $foreign libdx

// DXState is `Context` state of the Direct3D 12 backend over vkd3d C shim `backend_dx_shim.c`.
struct DXState {
	shim_context &void
}

fn backend_kind() Backend {
	return .dx
}

fn (c &Context) dx_state() &DXState {
	return &DXState(c.backend_state)
}

fn (c &Context) backend_setup() ! {
	d3d_state := &DXState{
		@allocator: c.allocator
	}
	shim_context :: dx_setup()
	if shim_context == nil {
		c.allocator.free(d3d_state)
		return error('gfx: D3D12CreateDevice failed (no vkd3d? set VK_ICD_FILENAMES to lavapipe for headless)'@error)
	}
	d3d_state.shim_context = shim_context
	c.backend_state = d3d_state
}

fn (c &Context) backend_shutdown() {
	if c.backend_state == nil {
		return
	}
	d3d_state := c.dx_state()
	if d3d_state.shim_context != nil {
		dx_shutdown(d3d_state.shim_context)
		d3d_state.shim_context = nil
	}
	c.allocator.free(d3d_state)
	c.backend_state = nil
}

// backend_make_image creates the color texture with a depth buffer, plus a multisampled color texture for MSAA images.
fn (c &Context) backend_make_image(slot &ImageSlot) ! {
	d3d_state :: c.dx_state()
	texture :: dx_make_image(d3d_state.shim_context, slot.desc.width, slot.desc.height, slot.desc.sample_count)
	if texture == nil {
		return error('gfx: D3D12 CreateCommittedResource (image with ${slot.desc.sample_count} samples) failed'@error)
	}
	slot.dx_texture = texture
}

fn (c &Context) backend_discard_image(slot &ImageSlot) {
	if slot.dx_texture != nil {
		dx_discard_image(slot.dx_texture)
		slot.dx_texture = nil
	}
}

fn (c &Context) backend_begin_pass(slot &ImageSlot, pass Pass) {
	if pass.load != .clear {
		return
	}
	d3d_state :: c.dx_state()
	dx_clear(d3d_state.shim_context, slot.dx_texture, f32(pass.clear_color.r) / 255.0, f32(pass.clear_color.g) / 255.0, f32(pass.clear_color.b) / 255.0, f32(pass.clear_color.a) / 255.0)
}

// backend_commit does nothing, all D3D12 passes and draws are submitted eagerly.
fn (c &Context) backend_commit() {}

fn (c &Context) backend_read_pixels(slot &ImageSlot, dst []u8) ! {
	c.backend_read_region(slot, 0, 0, slot.desc.width, slot.desc.height, dst)!
}

fn (c &Context) backend_read_region(slot &ImageSlot, x int, y int, w int, h int, dst []u8) ! {
	d3d_state :: c.dx_state()
	dx_read_region(d3d_state.shim_context, slot.dx_texture, x, y, w, h, dst.data)
}

fn (c &Context) backend_update_image(slot &ImageSlot, src []u8) ! {
	d3d_state :: c.dx_state()
	dx_update_image(d3d_state.shim_context, slot.dx_texture, slot.desc.width, slot.desc.height, src.data)
}

$load './shader_hlsl.w'
$load './backend_dx_draw.w'
$load './geometry_2d.w'
