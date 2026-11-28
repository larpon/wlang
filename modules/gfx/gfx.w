// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `gfx` module serves as a low level layer above the OS graphics APIs.
// Use `-d gfx_backend=<name>` to select between backends at compile time (default `soft`, `gl` on Android and in browsers)
// `soft` is a pure W software renderer.
//
// All graphics state is centralized in the `Context` (created with `gfx.new()`). `gfx` has no globals.
//
// ```w
// $import gfx
//
// fn main() {
//   c := gfx.new() or { panic(err.msg()) }
//   defer { c.free() }
//   img := c.make_image(width: 64, height: 64) or { panic(err.msg()) }
//   c.begin_pass(target: img, clear_color: gfx.rgb(20, 20, 40)) or { panic(err.msg()) }
//   c.set_color(gfx.rgb(255, 0, 0))
//   c.draw_line(0, 0, 63, 63)
//   c.end_pass()
//   c.commit()
// }
// ```
$import mem

// Pool and stack sizes
c_max_images :: $if @d.gfx_max_images {
	@d.gfx_max_images
} $else {
	128
}
c_state_stack_depth :: $if @d.gfx_state_stack_depth {
	@d.gfx_state_stack_depth
} $else {
	64
}
c_max_buffers :: $if @d.gfx_max_buffers {
	@d.gfx_max_buffers
} $else {
	128
}
c_max_shaders :: $if @d.gfx_max_shaders {
	@d.gfx_max_shaders
} $else {
	64
}
c_max_pipelines :: $if @d.gfx_max_pipelines {
	@d.gfx_max_pipelines
} $else {
	64
}
c_max_samplers :: $if @d.gfx_max_samplers {
	@d.gfx_max_samplers
} $else {
	64
}

pub enum Backend {
	soft
	gl
	vulkan
	webgpu
	dx
	metal
}

// PixelFormat is memory layout of one pixel.
pub enum PixelFormat {
	rgba8
}

pub enum ImageUsage {
	render_target
	dynamic
}

// LoadAction selects what happens to the pass target in `begin_pass`.
pub enum LoadAction {
	clear
	load
	dont_care
}

// ResourceState is lifecycle state of a pool slot.
enum ResourceState {
	free
	alive
}

// Color is an 8 bit per channel RGBA color.
pub struct Color {
	r u8
	g u8
	b u8
	a u8
}

// rgb returns an opaque `Color` from `r`, `g` and `b`.
pub fn rgb(r u8, g u8, b u8) Color {
	return Color{
		r: r
		g: g
		b: b
		a: 255
	}
}

// rgba returns a `Color` from `r`, `g`, `b` and `a`.
pub fn rgba(r u8, g u8, b u8, a u8) Color {
	return Color{
		r: r
		g: g
		b: b
		a: a
	}
}

// Image is a handle to an image resource in a `Context`.
pub struct Image {
	id u32
}

// ImageDesc configures `make_image`.
@[params]
pub struct ImageDesc {
	width        int
	height       int
	format       PixelFormat = .rgba8
	usage        ImageUsage = .render_target
	sample_count int = 1 // MSAA samples per pixel, 1, 2, 4, 8 or 16, `1` disables MSAA
	label        string
}

// ImageSlot is one preallocated image pool entry.
struct ImageSlot {
	generation            u16
	state                 ResourceState
	desc                  ImageDesc
	pixels                &u8 // soft backend rgba8 rows, `nil` on accelerated backends
	depth                 &f32 // soft backend, one f32 per sample of render targets
	samples               &u8 // soft backend MSAA samples, resolved into `pixels` in `end_pass`
	gl_texture            u32
	gl_framebuffer        u32
	gl_depth_renderbuffer u32 // renderbuffer
	gl_msaa_framebuffer   u32 // resolved into `gl_framebuffer`
	gl_msaa_color         u32 // renderbuffer of `gl_msaa_framebuffer`
	vk_image              &void
	vk_memory             &void
	vk_view               &void
	vk_msaa_image         &void // resolved into `vk_image`
	vk_msaa_memory        &void
	vk_msaa_view          &void
	vk_depth_image        &void
	vk_depth_memory       &void
	vk_depth_view         &void
	wgpu_texture          &void
	wgpu_texture_view     &void
	wgpu_msaa_texture     &void // resolved into `wgpu_texture`
	wgpu_msaa_view        &void
	wgpu_depth_texture    &void
	wgpu_depth_view       &void
	dx_texture            &void // ID3D12Resource
	mtl_texture           &void // `MTLTexture`
	mtl_msaa_texture      &void // resolved into `mtl_texture`
	mtl_depth_texture     &void
}

// Rect is an integer pixel rectangle.
pub struct Rect {
	x int
	y int
	w int
	h int
}

// eq returns `true` if `r` and `other` have the same position and size.
pub fn (r &Rect) eq(other &Rect) bool {
	return r.x == other.x && r.y == other.y && r.w == other.w && r.h == other.h
}

// DrawState is the mutable draw state, saved/restored by `push_state`/`pop_state`.
pub struct DrawState {
	color    Color
	viewport Rect // NDC-to-pixel mapping of `draw`, 0 = size map to whole target
	scissor  Rect // pixel clip of all draws, a zero size clips to the whole target
	aa       bool // antialias 2D primitives with alpha blended edges
}

// Desc configures `new`.
@[params]
pub struct Desc {
	allocator mem.Allocator // for context and all resources (`context.@allocator` per default)
	label     string
}

pub struct Context {
	valid                 bool
	backend               Backend
	allocator             mem.Allocator
	images                []ImageSlot
	buffers               []BufferSlot
	shaders               []ShaderSlot
	pipelines             []PipelineSlot
	samplers              []SamplerSlot
	in_pass               bool
	pass_target           Image
	state                 DrawState
	state_stack           []DrawState
	pushed_state_count    int
	applied_pipeline      Pipeline
	applied_vertex_buffer Buffer
	applied_index_buffer  Buffer
	applied_image         Image
	applied_sampler       Sampler
	uniforms              Uniforms
	window_state          &void
	gamepad_state         &void // independent of window
	backend_state         &void // like EGL context of gl backend
	frame_count           u64
	drops                 DropStore // paths of dropped files
	label                 string
}

// new returns a new heap allocated and initialized `Context` (pools preallocated via `desc.allocator`).
pub fn new(desc Desc) !&Context {
	allocator :: __pick_allocator(desc.allocator, context.@allocator)
	gfx_context := &Context{
		valid:       true
		backend:     backend_kind()
		allocator:   allocator
		images:      []ImageSlot{len: c_max_images, @allocator: allocator}
		buffers:     []BufferSlot{len: c_max_buffers, @allocator: allocator}
		shaders:     []ShaderSlot{len: c_max_shaders, @allocator: allocator}
		pipelines:   []PipelineSlot{len: c_max_pipelines, @allocator: allocator}
		samplers:    []SamplerSlot{len: c_max_samplers, @allocator: allocator}
		state:       DrawState{
			color: rgb(255, 255, 255)
		}
		state_stack: []DrawState{len: c_state_stack_depth, @allocator: allocator}
		uniforms:    Uniforms{
			mvp:  mat4_identity()
			tint: rgb(255, 255, 255)
		}
		drops:       DropStore{
			paths: []string{@allocator: allocator}
		}
		label:       desc.label
		@allocator:  allocator
	}
	gfx_context.backend_setup() or {
		gfx_context.free()
		return err
	}
	return gfx_context
}

// shutdown discards all resources.
// NOTE: `Context` is unusable after a call to this method
pub fn (c &Context) shutdown() {
	if !c.valid {
		return
	}
	for i := 0; i < c.images.len; i++ {
		if c.images[i].state == .alive {
			c.backend_discard_image(&c.images[i])
			c.images[i].state = .free
		}
	}
	for i := 0; i < c.buffers.len; i++ {
		if c.buffers[i].state == .alive {
			c.backend_discard_buffer(&c.buffers[i])
			c.buffers[i].state = .free
		}
	}
	for i := 0; i < c.shaders.len; i++ {
		if c.shaders[i].state == .alive {
			c.backend_discard_shader(&c.shaders[i])
			c.shaders[i].state = .free
		}
	}
	for i := 0; i < c.pipelines.len; i++ {
		if c.pipelines[i].state == .alive {
			c.backend_discard_pipeline(&c.pipelines[i])
			c.pipelines[i].state = .free
		}
	}
	for i := 0; i < c.samplers.len; i++ {
		c.samplers[i].state = .free
	}
	c.gamepad_shutdown()
	c.window_shutdown()
	c.free_dropped_paths()
	c.backend_shutdown()
	c.valid = false
}

// free calls `shutdown` and releases context memory.
pub fn (c &Context) free() {
	c.shutdown()
	c.images.free()
	c.buffers.free()
	c.shaders.free()
	c.pipelines.free()
	c.samplers.free()
	c.state_stack.free()
	c.drops.paths.free()
	c.allocator.free(c)
}

// make_image creates an image resource, a render target or a dynamic pixel store.
pub fn (c &Context) make_image(desc ImageDesc) !Image {
	if !c.valid {
		return error('gfx: make_image called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_image needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	if desc.sample_count != 1 && desc.sample_count != 2 && desc.sample_count != 4 && desc.sample_count != 8
		&& desc.sample_count != 16 {
		return error('gfx: make_image sample_count must be 1, 2, 4, 8 or 16, got ${desc.sample_count}'@error)
	}
	for i := 0; i < c.images.len; i++ {
		if c.images[i].state == .free {
			c.images[i].desc = desc
			c.images[i].state = .alive
			if c.images[i].generation == u16(0) {
				c.images[i].generation = u16(1) // 0 is reserved so zero handle is always invalid
			}
			c.backend_make_image(&c.images[i]) or {
				c.images[i].state = .free
				return err
			}
			return Image{
				id: (u32(c.images[i].generation) << u32(16)) | u32(i + 1)
			}
		}
	}
	return error('gfx: image pool exhausted (${c.images.len} slots, tweak with `-d gfx_max_images=N`)'@error)
}

// destroy_image releases `img`.
pub fn (c &Context) destroy_image(img Image) {
	slot := c.image_slot(img) or { return }
	c.backend_discard_image(slot)
	slot.state = .free
	slot.generation++
	if slot.generation == u16(0) {
		slot.generation = u16(1)
	}
}

fn (c &Context) image_slot(img Image) !&ImageSlot {
	slot_index :: int(img.id & u32(0xffff)) - 1
	generation :: u16(img.id >> u32(16))
	if slot_index < 0 || slot_index >= c.images.len {
		return error('gfx: invalid image handle'@error)
	}
	if c.images[slot_index].state != .alive || c.images[slot_index].generation != generation {
		return error('gfx: stale image handle'@error)
	}
	return &c.images[slot_index]
}

// image_width returns the width of `img`, or `0` = invalid handle.
pub fn (c &Context) image_width(img Image) int {
	slot :: c.image_slot(img) or { return 0 }
	return slot.desc.width
}

// image_height returns the height of `img`, or `0` = invalid handle.
pub fn (c &Context) image_height(img Image) int {
	slot :: c.image_slot(img) or { return 0 }
	return slot.desc.height
}

// Pass configures `begin_pass`.
@[params]
pub struct Pass {
	target      Image
	load        LoadAction = .clear
	clear_color Color
}

// begin_pass starts rendering into `pass.target`.
pub fn (c &Context) begin_pass(pass Pass) ! {
	if !c.valid {
		return error('gfx: begin_pass called on an invalid context'@error)
	}
	if c.in_pass {
		return error('gfx: begin_pass called inside a pass (missing `end_pass()`?)'@error)
	}
	slot := c.image_slot(pass.target)!
	c.in_pass = true
	c.pass_target = pass.target
	c.applied_pipeline = Pipeline{
		id: u32(0)
	}
	c.applied_vertex_buffer = Buffer{
		id: u32(0)
	}
	c.applied_index_buffer = Buffer{
		id: u32(0)
	}
	c.applied_image = Image{
		id: u32(0)
	}
	c.applied_sampler = Sampler{
		id: u32(0)
	}
	c.uniforms = Uniforms{
		mvp:  mat4_identity()
		tint: rgb(255, 255, 255)
	}
	c.state.viewport = Rect{}
	c.state.scissor = Rect{}
	c.backend_begin_pass(slot, pass)
}

// end_pass finishes the current pass.
// NOTE: this method does nothing if called outside a pass...
pub fn (c &Context) end_pass() {
	assert c.in_pass, '`end_pass` called outside of a pass'
	c.backend_end_pass()
	c.in_pass = false
	c.pass_target = Image{
		id: u32(0)
	}
}

// commit commits all buffers to be rendered.
// commit is the end of a frame.
pub fn (c &Context) commit() {
	c.backend_commit()
	c.frame_count++
}

// set_color sets color used by primitive draw calls.
pub fn (c &Context) set_color(color Color) {
	c.state.color = color
}

// color returns current draw color.
pub fn (c &Context) color() Color {
	return c.state.color
}

// set_aa enables antialiased 2D primitives with alpha blended edges.
// NOTE: Can be saved/restored via `push_state`/`pop_state`
pub fn (c &Context) set_aa(enabled bool) {
	c.state.aa = enabled
}

// apply_viewport maps clip space of `draw` onto the target rectangle, a zero size maps to the whole target.
// NOTE: Can be saved/restored via `push_state`/`pop_state`
pub fn (c &Context) apply_viewport(x int, y int, width int, height int) {
	c.state.viewport = Rect{
		x: x
		y: y
		w: width
		h: height
	}
}

// apply_scissor clips all draws to the pixel rectangle, a zero size clips to the whole target.
// NOTE: Can be saved/restored via `push_state`/`pop_state`
pub fn (c &Context) apply_scissor(x int, y int, width int, height int) {
	c.state.scissor = Rect{
		x: x
		y: y
		w: width
		h: height
	}
}

// viewport returns the current viewport rectangle, a zero size is the whole target.
pub fn (c &Context) viewport() Rect {
	return c.state.viewport
}

// scissor returns the current scissor rectangle, a zero size is the whole target.
pub fn (c &Context) scissor() Rect {
	return c.state.scissor
}

// push_state saves the current draw state for `pop_state`.
pub fn (c &Context) push_state() ! {
	if c.pushed_state_count >= c.state_stack.len {
		return error('gfx: draw state stack overflow (${c.state_stack.len} slots, tweak with `-d gfx_state_stack_depth=N`)'@error)
	}
	c.state_stack[c.pushed_state_count] = c.state
	c.pushed_state_count++
}

// pop_state restores the last pushed draw state.
pub fn (c &Context) pop_state() ! {
	if c.pushed_state_count <= 0 {
		return error('gfx: pop_state called with no pushed state'@error)
	}
	c.pushed_state_count--
	c.state = c.state_stack[c.pushed_state_count]
}

// NOTE: primitive draw calls are no-ops outside a `begin_pass`/`end_pass` pair

// draw_point draws one pixel at (`x`, `y`) in current color.
pub fn (c &Context) draw_point(x int, y int) {
	assert c.in_pass, '`draw_point` called outside of a pass'
	c.backend_draw_point(x, y)
}

// draw_line draws a line from (`x0`, `y0`) to (`x1`, `y1`) in current color.
pub fn (c &Context) draw_line(x0 int, y0 int, x1 int, y1 int) {
	assert c.in_pass, '`draw_line` called outside of a pass'
	c.backend_draw_line(x0, y0, x1, y1)
}

// draw_rect outlines the `width` x `height` rectangle at (`x`, `y`) in current color.
pub fn (c &Context) draw_rect(x int, y int, width int, height int) {
	assert c.in_pass, '`draw_rect` called outside of a pass'
	c.backend_draw_rect(x, y, width, height)
}

// fill_rect fills the `width` x `height` rectangle at (`x`, `y`) with the current color.
pub fn (c &Context) fill_rect(x int, y int, width int, height int) {
	assert c.in_pass, '`fill_rect` called outside of a pass'
	c.backend_fill_rect(x, y, width, height)
}

// fill_triangle fills the triangle (`x0`, `y0`)-(`x1`, `y1`)-(`x2`, `y2`) with the current color.
pub fn (c &Context) fill_triangle(x0 int, y0 int, x1 int, y1 int, x2 int, y2 int) {
	assert c.in_pass, '`fill_triangle` called outside of a pass'
	c.backend_fill_triangle(x0, y0, x1, y1, x2, y2)
}

// update_image overwrites the rgba8 pixels of `img` with `width * height * 4` bytes of `src`.
pub fn (c &Context) update_image(img Image, src []u8) ! {
	slot := c.image_slot(img)!
	byte_count :: slot.desc.width * slot.desc.height * 4
	if src.len < byte_count {
		return error('gfx: update_image needs ${byte_count} bytes, src holds ${src.len}'@error)
	}
	if slot.desc.sample_count > 1 {
		return error('gfx: update_image needs an image with `sample_count: 1`, got ${slot.desc.sample_count}'@error)
	}
	c.backend_update_image(slot, src)!
}

// read_pixels copies the rgba8 pixels of `img` into `dst` (`width * height * 4` bytes).
pub fn (c &Context) read_pixels(img Image, dst []u8) ! {
	slot := c.image_slot(img)!
	byte_count :: slot.desc.width * slot.desc.height * 4
	if dst.len < byte_count {
		return error('gfx: read_pixels needs ${byte_count} bytes, dst holds ${dst.len}'@error)
	}
	c.backend_read_pixels(slot, dst)!
}

// read_region copies the rgba8 pixels of the `width` x `height` region at (`x`, `y`) of `img` into `width * height * 4` bytes of `dst`.
pub fn (c &Context) read_region(img Image, x int, y int, width int, height int, dst []u8) ! {
	slot := c.image_slot(img)!
	if x < 0 || y < 0 || width <= 0 || height <= 0 || x + width > slot.desc.width || y + height > slot.desc.height {
		return error('gfx: read_region ${width}x${height} at (${x}, ${y}) is outside the ${slot.desc.width}x${slot.desc.height} image'@error)
	}
	byte_count :: width * height * 4
	if dst.len < byte_count {
		return error('gfx: read_region needs ${byte_count} bytes, dst holds ${dst.len}'@error)
	}
	c.backend_read_region(slot, x, y, width, height, dst)!
}

// public_api returns all public `Context` methods as `<name> <fn type>`, sorted by name.
// They should be the same for all backends and window layers (see `modules/gfx/tests/public_api_test.w`).
pub fn public_api(a mem.Allocator) []string {
	api := []string{@allocator: a}
	$for m in $typeof(Context).methods {
		$if m.is_pub {
			method := Context.$(m.name)
			api << '${m.name} ${$typeof(method).name}'@(a)
		}
	}
	api.sort()
	return api
}

$load './app.w'
$load './math3d.w'
$load './shader.w'
$load './shader_glsl.w'
$load './pipeline.w'
$if @os.macos {
	// Objective-C runtime of the Cocoa window and the Metal backend
	$load './objc.w'
}
$load './term.w'

// A window on Android is the Java/Android Activity window.
// Linux windows use Wayland, or X11 with `-d gfx_window=x11`
// Windows use windows Win32
// A window in a browser (`-os wasm32_emcc`) is the canvas of the web page, frames are animation frames of `run`
// Use `-d gfx_window=none` to disable windows (not the OS, unfortunately, hehe)
// Use `-d gfx_window=virtual` for rendering to virtual software windows, default is a 1920x1080 display, useful for headless tests/CI etc.
// Use `-d gfx_window=virtual:1280x720,1600x1200@2` to add available virtual display sizes to the listed `WxH[@scale]` displays.
// TODO: macOS misses gamepads...
$load './window_common.w'
$if @d.gfx_window && @d.gfx_window != 'none' && @d.gfx_window != 'x11' {
	$load './window_virtual.w'
	$load './gamepad_none.w'
} $else $if @os.android && !(@d.gfx_window && @d.gfx_window == 'none') {
	$load './window_android.w'
	$load './gamepad_none.w'
} $else $if @os.linux && !(@d.gfx_window && @d.gfx_window == 'none') {
	$if @d.gfx_window {
		$if @d.gfx_window == 'x11' {
			$load './window_x11.w'
		} $else {
			$load './window_wayland.w'
		}
	} $else {
		$load './window_wayland.w'
	}
	$load './gamepad.w'
} $else $if @os.windows && !(@d.gfx_window && @d.gfx_window == 'none') {
	$load './window_win32.w'
	$load './gamepad_xinput.w'
} $else $if @os.macos && !(@d.gfx_window && @d.gfx_window == 'none') {
	$load './window_cocoa.w'
	$load './gamepad_none.w'
} $else $if @os.wasm32_emcc && !(@d.gfx_window && @d.gfx_window == 'none') {
	$load './window_emscripten.w'
	$load './gamepad_emscripten.w'
} $else {
	$load './window_none.w'
	$load './gamepad_none.w'
}

// `-d gfx_backend=<name>` selects the *compiled* `backend_<name>.w`, which implements the `backend_*` fns.
// `backend_soft.w` also serves as a reference.
$if @d.gfx_backend {
	$if @d.gfx_backend == 'soft' {
		$load './backend_soft.w'
	} $else $if @d.gfx_backend == 'gl' {
		$load './backend_gl.w'
	} $else $if @d.gfx_backend == 'vulkan' {
		$load './backend_vk.w'
	} $else $if @d.gfx_backend == 'metal' {
		$if @os.macos {
			$load './backend_metal.w'
		} $else {
			$error('gfx: the `metal` backend needs macOS')
		}
	} $else $if @d.gfx_backend == 'dx' {
		$load './backend_dx.w'
	} $else $if @d.gfx_backend == 'webgpu' {
		$load './backend_webgpu.w'
	} $else {
		$error('gfx: unknown `-d gfx_backend=...` (implemented: soft, gl, vulkan, webgpu, dx, metal)')
	}
} $else $if @os.android || @os.wasm32_emcc {
	$load './backend_gl.w'
} $else {
	$load './backend_soft.w'
}
