// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os.input
$import os
$import encoding.binary
$import time

@[typedef]
struct sockaddr_un {
	sun_family u16
	sun_path   [108]u8
}

@[typedef]
struct iovec {
	iov_base &void
	iov_len  usize
}

@[typedef]
struct pollfd {
	fd      int
	events  i16
	revents i16
}

@[typedef]
struct msghdr {
	msg_name       &void
	msg_namelen    u32
	msg_iov        &iovec
	msg_iovlen     usize
	msg_control    &void
	msg_controllen usize
	msg_flags      int
}

libc_wl :: $system_library 'libc'

$c libc_wl {
	#include <sys/socket.h>
	#include <sys/un.h>
	#include <sys/mman.h>
	#include <unistd.h>
	#include <poll.h>
	$flag .c -D_GNU_SOURCE
	$flag .ld -lc
}

fn wl_socket(domain int, type int, protocol int) int $foreign libc_wl 'socket'
fn wl_connect(fd int, addr &sockaddr_un, addrlen u32) int $foreign libc_wl 'connect'
fn wl_send(fd int, buf &void, len usize, flags int) isize $foreign libc_wl 'send'
fn wl_recv(fd int, buf &void, len usize, flags int) isize $foreign libc_wl 'recv'
fn wl_sendmsg(fd int, msg &msghdr, flags int) isize $foreign libc_wl 'sendmsg'
fn wl_close(fd int) int $foreign libc_wl 'close'
// wl_syscall_memfd_create is `syscall(SYS_memfd_create, name, flags)`, glibc < 2.27 has no `memfd_create`.
fn wl_syscall_memfd_create(nr isize, name &char, flags u32) isize $foreign libc_wl 'syscall'
fn wl_ftruncate(fd int, length i64) int $foreign libc_wl 'ftruncate'
fn wl_poll(fds &pollfd, nfds u64, timeout int) int $foreign libc_wl 'poll'
fn wl_pipe2(fds &i32, flags int) int $foreign libc_wl 'pipe2'
fn wl_read(fd int, buf &void, len usize) isize $foreign libc_wl 'read'

c_af_unix :: 1
c_sock_stream :: 1
c_msg_dontwait :: 0x40
c_sol_socket :: 1
c_scm_rights :: 1
c_sys_memfd_create :: $if @arch.arm64 { 279 } $else $if @arch.arm32 { 385 } $else $if @arch.i386 { 356 } $else { 319 } // Linux `SYS_memfd_create`

// wl_memfd_create returns a new anonymous memory file descriptor, or `-1` on error.
fn wl_memfd_create(name &char, flags u32) int {
	return int(wl_syscall_memfd_create(c_sys_memfd_create, name, flags))
}

// zxdg_toplevel_decoration_v1 modes.
c_wl_decoration_client_side :: u32(1)
c_wl_decoration_server_side :: u32(2)

c_wl_format_argb8888 :: u32(0) // wl_shm ARGB8888 with premultiplied alpha, bytes `b g r a`
c_wl_format_xrgb8888 :: u32(1) // wl_shm XRGB8888, a little endian `x r g b` u32 with bytes `b g r x`
c_wl_server_id_min :: u32(0xff000000) // ids of objects the compositor creates start here
c_wl_uri_list_mime :: 'text/uri-list'
c_wl_dnd_action_copy :: u32(1)
c_wl_dnd_action_move :: u32(2)
c_wl_o_cloexec :: 0x80000
c_wl_drop_read_timeout_ms :: 2000 // max wait for more bytes of dropped data
c_wl_toplevel_state_fullscreen :: u32(2) // `xdg_toplevel.state` fullscreen
c_wl_default_repeat_rate :: 25 // key repeats per second of a `wl_keyboard` without `repeat_info`
c_wl_default_repeat_delay_ms :: 600
c_wl_max_repeat_catch_up :: 8 // max repeats queued at once after `poll_event` was not called for a while
c_wl_max_icon_sizes :: 16 // icon sizes beyond it are left out

enum WaylandObjectKind {
	unused
	display
	registry
	callback
	compositor
	shm
	shm_pool
	buffer
	wm_base
	surface
	xdg_surface
	toplevel
	seat
	pointer
	keyboard
	touch
	decoration
	output
	xdg_output
	data_device
}

// WaylandDataOffer is a `wl_data_offer` of the compositor, the data of a drag or the selection.
struct WaylandDataOffer {
	id           u32
	has_uri_list bool // `text/uri-list` is one of the offered mime types
}

// WaylandIcon is the `xdg_toplevel_icon_v1` of a window with its shm buffers, one per icon size.
struct WaylandIcon {
	icon         u32
	pool         u32
	buffers      [c_wl_max_icon_sizes]u32
	buffer_count int
	fd           int = -1
	data         &u8
	size         int
}

struct WaylandOutput {
	global_name u32
	object      u32
	x           int
	y           int
	mode_width  int
	mode_height int
	scale       int = 1
	transform   int // `wl_output.transform`, odd values rotate by 90 or 270 degrees
	xdg_output  u32 // zxdg_output_v1 object id, `0` if none
	logical_w   int // size in screen coordinates from `zxdg_output_v1`, `0` if unknown
	logical_h   int
	version     u32 // bound `wl_output` version
	has_done    bool // the first `done` arrived, all properties are known
	name_bytes  [c_display_name_max]u8 // from `wl_output.name`
	name_len    int
}

struct WindowSlot {
	generation        u16
	state             ResourceState
	width             int
	height            int
	image             Image // render target
	surface           u32 // wl_surface object id
	xdg_surface       u32
	toplevel          u32
	shm_pool          u32
	buffers           [2]u32 // double buffered wl_buffer object ids
	is_buffer_in_use  [2]bool
	next_buffer_index int
	pending_width     int // size of the last toplevel configure, `0` if unchanged
	pending_height    int
	shm_fd            int = -1
	shm_data          &u8
	shm_size          int
	decoration        u32 // zxdg_toplevel_decoration_v1 object id, `0` if none
	plasma_surface    u32 // org_kde_plasma_surface object id, `0` if none
	requested_x       int
	requested_y       int
	is_decorated      bool
	is_vsync          bool // `present` waits for the frame callback
	frame_callback    u32 // pending wl_surface.frame callback id, `0` if none
	output            u32 // wl_output the surface entered last, `0` if none
	icon              WaylandIcon
	is_fullscreen     bool // the last toplevel configure has state `fullscreen`
	windowed_width    int // size before fullscreen, restored if the compositor leaves the size to the client
	windowed_height   int
	is_configured     bool
	should_close      bool
}

struct WaylandState {
	socket_fd                       int
	next_object_id                  u32
	registry                        u32
	compositor                      u32
	shm                             u32
	wm_base                         u32
	compositor_global_name          u32
	compositor_version              u32
	shm_global_name                 u32
	wm_base_global_name             u32
	decoration_manager              u32 // zxdg_decoration_manager_v1, `0` if compositor does not have one
	decoration_manager_global_name  u32
	has_decoration_manager          bool
	plasma_shell                    u32 // org_kde_plasma_shell of KWin, places windows
	plasma_shell_global_name        u32
	has_plasma_shell                bool
	xdg_output_manager              u32 // zxdg_output_manager_v1, `0` if compositor does not have one
	xdg_output_manager_global_name  u32
	xdg_output_manager_version      u32
	icon_manager                    u32 // xdg_toplevel_icon_manager_v1, `0` if compositor does not have one
	icon_manager_global_name        u32
	data_device_manager             u32 // wl_data_device_manager, `0` if compositor does not have one
	data_device_manager_global_name u32
	data_device_manager_version     u32
	data_device                     u32
	data_offers                     []WaylandDataOffer
	drag_offer                      u32 // offer of the drag over a window, `0` if none
	drag_slot                       int // window slot of the drag carrying files, `-1` if none
	drag_x                          f32
	drag_y                          f32
	last_input_serial               u32
	seat                            u32
	pointer                         u32
	keyboard                        u32
	touch                           u32
	seat_global_name                u32
	seat_version                    u32
	repeat_rate                     int // key repeats per second, `0` disables repeats
	repeat_delay_ms                 int
	repeat_key                      input.Key // last pressed key, it repeats while held, `.key_none` if none
	repeat_slot                     int
	next_repeat_ns                  u64 // monotonic
	has_compositor                  bool
	has_shm                         bool
	has_wm_base                     bool
	has_seat                        bool
	pointer_focus_slot              int // `-1` if none
	keyboard_focus_slot             int // `-1` if none
	pointer_x                       f32
	pointer_y                       f32
	kind_by_object_id               []u8 // `WaylandObjectKind` values
	owner_slot_by_object_id         []u16
	receive_buffer                  []u8
	received_len                    int
	readback_scratch                []u8
	released_object_ids             []u32
	events                          &input.Input
	windows                         []WindowSlot
	outputs                         []WaylandOutput
	display_infos                   []DisplayInfo // outputs with `done`
	are_display_events_on           bool // initial outputs are known, changes will queue display events
	is_dead                         bool
	dead_reason                     string
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	wayland := &WaylandState(c.window_state)
	for slot := 0; slot < wayland.windows.len; slot++ {
		if wayland.windows[slot].state == .alive {
			c.wl_destroy_window(wayland, slot)
		}
	}
	if wayland.socket_fd >= 0 {
		wl_close(wayland.socket_fd)
	}
	wayland.kind_by_object_id.free()
	wayland.owner_slot_by_object_id.free()
	wayland.receive_buffer.free()
	if wayland.readback_scratch.len > 0 {
		wayland.readback_scratch.free()
	}
	wayland.released_object_ids.free()
	wayland.data_offers.free()
	wayland.events.free()
	wayland.windows.free()
	wayland.outputs.free()
	wayland.display_infos.free()
	c.allocator.free(wayland)
	c.window_state = nil
}

// wl_state returns the connection state.
// // NOTE: wl_state connects to the compositor on first call
fn (c &Context) wl_state() !&WaylandState {
	if c.window_state != nil {
		wayland := &WaylandState(c.window_state)
		if wayland.is_dead {
			return error('gfx: the Wayland connection is dead: ${wayland.dead_reason}'@error)
		}
		return wayland
	}
	display :: os.getenv('WAYLAND_DISPLAY', context.temp_allocator) or {
		return error('gfx: WAYLAND_DISPLAY is not set - no Wayland compositor to connect to'@error)
	}
	runtime_dir :: os.getenv('XDG_RUNTIME_DIR', context.temp_allocator) or {
		return error('gfx: XDG_RUNTIME_DIR is not set - can not locate the Wayland socket'@error)
	}
	socket_path :: '${runtime_dir}/${display}'@temp
	socket_fd :: wl_socket(c_af_unix, c_sock_stream, 0)
	if socket_fd < 0 {
		return error('gfx: can not create a unix socket for the Wayland connection'@error)
	}
	socket_address := sockaddr_un{
		sun_family: u16(c_af_unix)
	}
	if socket_path.len >= 108 {
		wl_close(socket_fd)
		return error('gfx: the Wayland socket socket_path is too long: ${socket_path}'@error)
	}
	mem.memcpy(&socket_address.sun_path[0], socket_path.str, isize(socket_path.len))
	if wl_connect(socket_fd, &socket_address, u32(2 + 108)) != 0 {
		wl_close(socket_fd)
		return error('gfx: can not connect to the Wayland compositor at ${socket_path}'@error)
	}
	wayland := &WaylandState{
		socket_fd:               socket_fd
		next_object_id:          u32(2)
		kind_by_object_id:       []u8{len: 1024, @allocator: c.allocator}
		owner_slot_by_object_id: []u16{len: 1024, @allocator: c.allocator}
		receive_buffer:          []u8{len: 65536, @allocator: c.allocator}
		events:                  input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		windows:                 []WindowSlot{len: c_max_windows, @allocator: c.allocator}
		outputs:                 []WaylandOutput{@allocator: c.allocator}
		display_infos:           []DisplayInfo{@allocator: c.allocator}
		data_offers:             []WaylandDataOffer{@allocator: c.allocator}
		@allocator:              c.allocator
	}
	wayland.kind_by_object_id[1] = u8(WaylandObjectKind.display)
	wayland.pointer_focus_slot = -1
	wayland.keyboard_focus_slot = -1
	wayland.drag_slot = -1
	wayland.repeat_rate = c_wl_default_repeat_rate
	wayland.repeat_delay_ms = c_wl_default_repeat_delay_ms
	c.window_state = wayland
	// find globals wl_compositor, wl_shm and xdg_wm_base, then create their objects
	wayland.registry = wayland.alloc_id(.registry, 0)
	wayland.request_u(u32(1), 1, wayland.registry) // wl_display.get_registry
	c.wl_roundtrip(wayland)!
	if !wayland.has_compositor || !wayland.has_shm || !wayland.has_wm_base {
		return error('gfx: the Wayland compositor lacks wl_compositor/wl_shm/xdg_wm_base'@error)
	}
	wayland.compositor = wayland.alloc_id(.compositor, 0)
	wayland.bind(wayland.compositor_global_name, 'wl_compositor', wl_min_u32(wayland.compositor_version, u32(4)), wayland.compositor)
	wayland.shm = wayland.alloc_id(.shm, 0)
	wayland.bind(wayland.shm_global_name, 'wl_shm', u32(1), wayland.shm)
	wayland.wm_base = wayland.alloc_id(.wm_base, 0)
	wayland.bind(wayland.wm_base_global_name, 'xdg_wm_base', u32(1), wayland.wm_base)
	if wayland.has_seat {
		wayland.seat = wayland.alloc_id(.seat, 0)
		// version 4 has `wl_keyboard.repeat_info`, 5 the pointer `frame` events, which are ignored
		wayland.bind(wayland.seat_global_name, 'wl_seat', wl_min_u32(wayland.seat_version, u32(5)), wayland.seat)
		// drag and drop arrives at the `wl_data_device` of the seat
		if wayland.data_device_manager_global_name != u32(0) {
			wayland.data_device_manager = wayland.alloc_id(.unused, 0)
			wayland.data_device_manager_version = wl_min_u32(wayland.data_device_manager_version, u32(3))
			wayland.bind(wayland.data_device_manager_global_name, 'wl_data_device_manager', wayland.data_device_manager_version, wayland.data_device_manager)
			wayland.data_device = wayland.alloc_id(.data_device, 0)
			wayland.request_uu(wayland.data_device_manager, 1, wayland.data_device, wayland.seat) // get_data_device
		}
	}
	if wayland.icon_manager_global_name != u32(0) {
		wayland.icon_manager = wayland.alloc_id(.unused, 0)
		wayland.bind(wayland.icon_manager_global_name, 'xdg_toplevel_icon_manager_v1', u32(1), wayland.icon_manager)
	}
	// without server side decorations an xdg_toplevel draws its own frame
	if wayland.has_decoration_manager {
		wayland.decoration_manager = wayland.alloc_id(.unused, 0)
		wayland.bind(wayland.decoration_manager_global_name, 'zxdg_decoration_manager_v1', u32(1), wayland.decoration_manager)
	}
	// KWin shell protocol places windows, xdg-shell can not
	if wayland.has_plasma_shell {
		wayland.plasma_shell = wayland.alloc_id(.unused, 0)
		wayland.bind(wayland.plasma_shell_global_name, 'org_kde_plasma_shell', u32(1), wayland.plasma_shell)
	}
	// fractional scales make `wl_output` sizes wrong, `zxdg_output_v1` has the size in screen coordinates
	if wayland.xdg_output_manager_global_name != u32(0) {
		wayland.xdg_output_manager = wayland.alloc_id(.unused, 0)
		// version 3 ends `zxdg_output_v1` changes with `wl_output.done`
		wayland.bind(wayland.xdg_output_manager_global_name, 'zxdg_output_manager_v1', wl_min_u32(wayland.xdg_output_manager_version, u32(3)), wayland.xdg_output_manager)
		for i := 0; i < wayland.outputs.len; i++ {
			wayland.make_xdg_output(i)
		}
	}
	c.wl_roundtrip(wayland)!
	c.wl_update_displays(wayland)
	wayland.are_display_events_on = true
	return wayland
}

// make_xdg_output requests the `zxdg_output_v1` of output `index`.
fn (s &WaylandState) make_xdg_output(index int) {
	xdg_output :: s.alloc_id(.xdg_output, index)
	s.request_uu(s.xdg_output_manager, 1, xdg_output, s.outputs[index].object) // get_xdg_output
	s.outputs[index].xdg_output = xdg_output
}

// make_window opens an OS window of `desc.width` x `desc.height`, rendered through image `window_image`
// and shown by `present`.
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_window needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	check_window_icons(desc.icons)!
	wayland := c.wl_state()!
	for slot := 0; slot < wayland.windows.len; slot++ {
		if wayland.windows[slot].state == .free {
			c.wl_open_window(wayland, slot, desc) or {
				c.wl_destroy_window(wayland, slot)
				return err
			}
			wayland.windows[slot].state = .alive
			if wayland.windows[slot].generation == u16(0) {
				wayland.windows[slot].generation = u16(1)
			}
			return Window{
				id: (u32(wayland.windows[slot].generation) << u32(16)) | u32(slot + 1)
			}
		}
	}
	return error('gfx: window pool exhausted (${wayland.windows.len} slots, tweak with `-d gfx_max_windows=N`)'@error)
}

fn (c &Context) wl_open_window(wayland &WaylandState, slot int, desc WindowDesc) ! {
	window_slot := &wayland.windows[slot]
	image :: c.make_image(width: desc.width, height: desc.height, sample_count: desc.sample_count)!
	window_slot.width = desc.width
	window_slot.height = desc.height
	window_slot.image = image
	window_slot.is_vsync = desc.is_vsync
	window_slot.frame_callback = u32(0)
	window_slot.requested_x = 0
	window_slot.requested_y = 0
	window_slot.output = u32(0)
	window_slot.is_configured = false
	window_slot.is_fullscreen = false
	window_slot.windowed_width = desc.width
	window_slot.windowed_height = desc.height
	window_slot.should_close = false
	// surface + xdg role
	window_slot.surface = wayland.alloc_id(.surface, slot)
	wayland.request_u(wayland.compositor, 0, window_slot.surface) // create_surface
	window_slot.xdg_surface = wayland.alloc_id(.xdg_surface, slot)
	wayland.request_uu(wayland.wm_base, 2, window_slot.xdg_surface, window_slot.surface) // get_xdg_surface
	window_slot.toplevel = wayland.alloc_id(.toplevel, slot)
	wayland.request_u(window_slot.xdg_surface, 1, window_slot.toplevel) // get_toplevel
	title :: if desc.title.len > 0 { desc.title } else { 'W gfx' }
	wayland.request_s(window_slot.toplevel, 2, title) // set_title
	// an icon is best effort, a compositor without the icon protocol shows its own
	if desc.icons.len > 0 && wayland.icon_manager != u32(0) {
		c.wl_set_icon(wayland, slot, desc.icons)!
	}
	// ask the compositor to draw the frame, or for client side mode if `d.is_decorated` is off, which
	// draws nothing and leaves the window borderless
	window_slot.is_decorated = false
	if wayland.decoration_manager != u32(0) {
		decoration :: wayland.alloc_id(.decoration, slot)
		wayland.request_uu(wayland.decoration_manager, 1, decoration, window_slot.toplevel) // get_toplevel_decoration
		window_slot.decoration = decoration
		decoration_mode :: if desc.is_decorated { c_wl_decoration_server_side } else { c_wl_decoration_client_side }
		wayland.request_u(decoration, 1, decoration_mode) // set_mode
		window_slot.is_decorated = desc.is_decorated
	}
	// initial placement, if the compositor supports it, compositors place a window on the output of the pointer or focus themselves
	if desc.x != c_window_pos_auto || desc.y != c_window_pos_auto || desc.display.id != u32(0) {
		place_bounds :: c.window_place_bounds(desc)
		pos_x :: window_place_coord(desc.x, place_bounds.x, place_bounds.w, desc.width)
		pos_y :: window_place_coord(desc.y, place_bounds.y, place_bounds.h, desc.height)
		c.wl_set_position(wayland, slot, pos_x, pos_y) or {}
	}
	if desc.is_fullscreen {
		wayland.request_u(window_slot.toplevel, 11, u32(0)) // set_fullscreen(output null)
	}
	wayland.request(window_slot.surface, 6) // commit
	// the first configure must arrive and be acked before a buffer attach
	for attempt := 0; attempt < 100 && !window_slot.is_configured; attempt++ {
		c.wl_roundtrip(wayland)!
	}
	if !window_slot.is_configured {
		return error('gfx: the compositor never configured the window'@error)
	}
	// the first configure may already have a size, like the size of the display for a fullscreen window
	if window_slot.pending_width > 0 && window_slot.pending_height > 0 {
		image_slot := c.image_slot(window_slot.image)!
		c.backend_discard_image(image_slot)
		image_slot.desc.width = window_slot.pending_width
		image_slot.desc.height = window_slot.pending_height
		c.backend_make_image(image_slot)!
		window_slot.width = window_slot.pending_width
		window_slot.height = window_slot.pending_height
	}
	window_slot.pending_width = 0
	window_slot.pending_height = 0
	c.wl_make_buffers(wayland, slot)!
}

// wl_make_buffers creates the shm pool and two buffers of window `slot` at its current size.
// `present` flips between them, `wl_buffer.release` frees them.
fn (c &Context) wl_make_buffers(wayland &WaylandState, slot int) ! {
	window_slot := &wayland.windows[slot]
	width :: window_slot.width
	height :: window_slot.height
	buffer_size :: width * height * 4
	pool_size :: buffer_size * 2
	shm_fd :: wl_memfd_create(&char('w-gfx-shm'.str), u32(1)) // MFD_CLOEXEC
	if shm_fd < 0 {
		return error('gfx: memfd_create for the window buffers failed'@error)
	}
	window_slot.shm_fd = shm_fd
	if wl_ftruncate(shm_fd, i64(pool_size)) != 0 {
		return error('gfx: sizing the window buffers to ${pool_size} bytes failed'@error)
	}
	shm_data :: &u8(mem.map_pages(usize(pool_size), mem.c_map_read | mem.c_map_write, mem.c_map_shared, shm_fd, i64(0)))
	if shm_data == nil {
		return error('gfx: mapping the ${pool_size} byte window buffers failed'@error)
	}
	window_slot.shm_data = shm_data
	window_slot.shm_size = pool_size
	window_slot.shm_pool = wayland.alloc_id(.shm_pool, slot)
	wayland.create_pool(window_slot.shm_pool, shm_fd, pool_size)!
	for buffer_index := 0; buffer_index < 2; buffer_index++ {
		window_slot.buffers[buffer_index] = wayland.alloc_id(.buffer, slot)
		window_slot.is_buffer_in_use[buffer_index] = false
		// wl_shm_pool.create_buffer(new_id, offset, w, h, stride, format)
		wayland.request_u5(window_slot.shm_pool, 0, window_slot.buffers[buffer_index], u32(buffer_index * buffer_size), u32(width), u32(height), u32(width * 4), c_wl_format_xrgb8888)
	}
	window_slot.next_buffer_index = 0
}

fn (s &WaylandState) drop_buffers(slot int) {
	window_slot := &s.windows[slot]
	for buffer_index := 0; buffer_index < 2; buffer_index++ {
		if window_slot.buffers[buffer_index] != u32(0) {
			s.request(window_slot.buffers[buffer_index], 0) // wl_buffer.destroy
			s.forget_id(window_slot.buffers[buffer_index])
			window_slot.buffers[buffer_index] = u32(0)
		}
		window_slot.is_buffer_in_use[buffer_index] = false
	}
	if window_slot.shm_pool != u32(0) {
		s.request(window_slot.shm_pool, 1) // wl_shm_pool.destroy
		s.forget_id(window_slot.shm_pool)
		window_slot.shm_pool = u32(0)
	}
	if window_slot.shm_data != nil {
		mem.unmap_pages(window_slot.shm_data, usize(window_slot.shm_size))
		window_slot.shm_data = nil
	}
	if window_slot.shm_fd >= 0 {
		wl_close(window_slot.shm_fd)
		window_slot.shm_fd = -1
	}
}

// wl_resize_window rebuilds window `slot` at its pending configure size.
fn (c &Context) wl_resize_window(wayland &WaylandState, slot int) {
	window_slot := &wayland.windows[slot]
	new_width :: window_slot.pending_width
	new_height :: window_slot.pending_height
	window_slot.pending_width = 0
	window_slot.pending_height = 0
	if new_width <= 0 || new_height <= 0 {
		return
	}
	if new_width == window_slot.width && new_height == window_slot.height {
		return
	}
	image_slot := c.image_slot(window_slot.image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = new_width
	image_slot.desc.height = new_height
	c.backend_make_image(image_slot) or { return }
	wayland.drop_buffers(slot)
	window_slot.width = new_width
	window_slot.height = new_height
	c.wl_make_buffers(wayland, slot) or { return }
	wayland.push_window_event(slot, .resize, f32(new_width), f32(new_height), .mouse_none, .key_none, 0)
}

fn (c &Context) wl_destroy_window(wayland &WaylandState, slot int) {
	window_slot := &wayland.windows[slot]
	wayland.drop_buffers(slot)
	wayland.drop_icon(&window_slot.icon)
	if wayland.drag_slot == slot {
		wayland.drag_slot = -1
	}
	if window_slot.frame_callback != u32(0) {
		wayland.forget_id(window_slot.frame_callback)
		window_slot.frame_callback = u32(0)
	}
	if window_slot.plasma_surface != u32(0) {
		wayland.request(window_slot.plasma_surface, 0) // org_kde_plasma_surface.destroy
		wayland.forget_id(window_slot.plasma_surface)
		window_slot.plasma_surface = u32(0)
	}
	if window_slot.decoration != u32(0) {
		wayland.request(window_slot.decoration, 0) // zxdg_toplevel_decoration_v1.destroy
		wayland.forget_id(window_slot.decoration)
		window_slot.decoration = u32(0)
	}
	if window_slot.toplevel != u32(0) {
		wayland.request(window_slot.toplevel, 0) // xdg_toplevel.destroy
		wayland.forget_id(window_slot.toplevel)
		window_slot.toplevel = u32(0)
	}
	if window_slot.xdg_surface != u32(0) {
		wayland.request(window_slot.xdg_surface, 0) // xdg_surface.destroy
		wayland.forget_id(window_slot.xdg_surface)
		window_slot.xdg_surface = u32(0)
	}
	if window_slot.surface != u32(0) {
		wayland.request(window_slot.surface, 0) // wl_surface.destroy
		wayland.forget_id(window_slot.surface)
		window_slot.surface = u32(0)
	}
	if window_slot.image.id != u32(0) {
		c.destroy_image(window_slot.image)
		window_slot.image = Image{
			id: u32(0)
		}
	}
	window_slot.state = .free
	window_slot.generation++
	if window_slot.generation == u16(0) {
		window_slot.generation = u16(1)
	}
}

// close_window destroys `window` and its slot for reuse. Stale handles are ignored.
pub fn (c &Context) close_window(window Window) {
	wayland := &WaylandState(c.window_state)
	if wayland == nil {
		return
	}
	slot :: c.window_index(window) or { return }
	c.wl_destroy_window(wayland, slot)
	wayland.events.drop_window(window.id)
}

fn (c &Context) window_index(window Window) !int {
	if c.window_state == nil {
		return error('gfx: no window system connection'@error)
	}
	wayland :: &WaylandState(c.window_state)
	slot :: int(window.id & u32(0xffff)) - 1
	generation :: u16(window.id >> u32(16))
	if slot < 0 || slot >= wayland.windows.len {
		return error('gfx: invalid window handle'@error)
	}
	if wayland.windows[slot].state != .alive || wayland.windows[slot].generation != generation {
		return error('gfx: stale window handle'@error)
	}
	return slot
}

// window_image returns the render target of `window` - `begin_pass` on it, draw, `present`.
pub fn (c &Context) window_image(window Window) !Image {
	slot :: c.window_index(window)!
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].image
}

// window_should_close returns `true` after the user asked `window` to close.
pub fn (c &Context) window_should_close(window Window) bool {
	slot :: c.window_index(window) or { return true }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].should_close
}

// present blits the window's rendered image into its shm buffer and commits it.
pub fn (c &Context) present(window Window) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	window_slot := &wayland.windows[slot]
	image_slot :: c.image_slot(window_slot.image)!
	c.wl_wait_frame(wayland, slot)!
	buffer_index := window_slot.next_buffer_index
	if window_slot.is_buffer_in_use[buffer_index] {
		buffer_index = 1 - buffer_index
	}
	// if the compositor uses both buffers, wait briefly for a release and then reuse the older one,
	// an unmapped window may never get a release. Without vsync there is no wait.
	for attempt := 0; window_slot.is_vsync && attempt < 8 && window_slot.is_buffer_in_use[buffer_index]; attempt++ {
		if wayland.wait_readable(25) <= 0 {
			break
		}
		c.wl_dispatch(wayland, false)!
	}
	buffer_size :: window_slot.width * window_slot.height * 4
	if image_slot.pixels == nil {
		c.window_grow_scratch(&wayland.readback_scratch, buffer_size)
	}
	// rgba8 to little endian XRGB8888, bytes `b g r x`
	rgba_pixels :: c.window_present_pixels(window_slot.image, wayland.readback_scratch)!
	shm_pixels := window_slot.shm_data + (buffer_index * buffer_size)
	pixel_count :: window_slot.width * window_slot.height
	for pixel := 0; pixel < pixel_count; pixel++ {
		byte_offset :: pixel * 4
		shm_pixels[byte_offset] = rgba_pixels[byte_offset + 2]
		shm_pixels[byte_offset + 1] = rgba_pixels[byte_offset + 1]
		shm_pixels[byte_offset + 2] = rgba_pixels[byte_offset]
		shm_pixels[byte_offset + 3] = 255
	}
	wayland.request_uii(window_slot.surface, 1, window_slot.buffers[buffer_index], 0, 0) // attach
	wayland.request_i4(window_slot.surface, 2, 0, 0, window_slot.width, window_slot.height) // damage
	if window_slot.is_vsync {
		// ask for the callback pacing the next `present`, it applies on commit
		callback :: wayland.alloc_id(.callback, slot)
		wayland.request_u(window_slot.surface, 3, callback) // wl_surface.frame
		window_slot.frame_callback = callback
	}
	wayland.request(window_slot.surface, 6) // commit
	window_slot.is_buffer_in_use[buffer_index] = true
	window_slot.next_buffer_index = 1 - buffer_index
	c.wl_dispatch(wayland, false)!
}

// wl_wait_frame waits for the pending frame callback of window `slot`. A hidden window never gets one,
// so the wait is bounded and `present` continues.
fn (c &Context) wl_wait_frame(wayland &WaylandState, slot int) ! {
	window_slot := &wayland.windows[slot]
	if !window_slot.is_vsync || window_slot.frame_callback == u32(0) {
		return
	}
	for attempt := 0; attempt < 8 && window_slot.frame_callback != u32(0); attempt++ {
		if wayland.wait_readable(25) <= 0 {
			break
		}
		c.wl_dispatch(wayland, false)!
	}
	window_slot.frame_callback = u32(0)
}

// set_window_title sets the title of `window`.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	wayland.request_s(wayland.windows[slot].toplevel, 2, title) // xdg_toplevel.set_title
	c.wl_dispatch(wayland, false)!
}

// set_window_fullscreen asks the compositor to show `window` on a whole output if `is_fullscreen`, or to restore it.
// The compositor resizes the window, a `resize` event follows.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	window_slot := &wayland.windows[slot]
	if is_fullscreen {
		if !window_slot.is_fullscreen {
			window_slot.windowed_width = window_slot.width
			window_slot.windowed_height = window_slot.height
		}
		wayland.request_u(window_slot.toplevel, 11, u32(0)) // set_fullscreen(output null)
	} else {
		wayland.request(window_slot.toplevel, 12) // unset_fullscreen
	}
	c.wl_roundtrip(wayland)!
}

// is_window_fullscreen returns `true` if the compositor shows `window` fullscreen.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	slot :: c.window_index(window) or { return false }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].is_fullscreen
}

// set_window_icon sets the icon of `window` to the sizes in `icons`, an empty `icons` gives it the default icon.
// It needs compositor protocol `xdg_toplevel_icon_manager_v1` and returns an error without it.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	slot :: c.window_index(window)!
	check_window_icons(icons)!
	wayland := &WaylandState(c.window_state)
	if wayland.icon_manager == u32(0) {
		return error('gfx: the compositor has no xdg_toplevel_icon_manager_v1, it can not show window icons'@error)
	}
	c.wl_set_icon(wayland, slot, icons)!
	wayland.request(wayland.windows[slot].surface, 6) // commit, the icon applies with the surface state
	c.wl_dispatch(wayland, false)!
}

// wl_set_icon makes an `xdg_toplevel_icon_v1` of `icons` and sets it on window `slot`, releasing the icon before.
// An icon buffer must be square, so a rectangular icon is centered on a transparent square.
fn (c &Context) wl_set_icon(wayland &WaylandState, slot int, icons []WindowIcon) ! {
	window_slot := &wayland.windows[slot]
	old_icon := window_slot.icon
	window_slot.icon = WaylandIcon{}
	if icons.len == 0 {
		wayland.request_uu(wayland.icon_manager, 2, window_slot.toplevel, u32(0)) // set_icon(toplevel, null)
		wayland.drop_icon(&old_icon)
		return
	}
	icon_count :: if icons.len < c_wl_max_icon_sizes { icons.len } else { c_wl_max_icon_sizes }
	pool_size := 0
	for i := 0; i < icon_count; i++ {
		side :: wl_icon_side(icons[i])
		pool_size += side * side * 4
	}
	icon := &window_slot.icon
	icon.fd = wl_memfd_create(&char('w-gfx-icon'.str), u32(1)) // MFD_CLOEXEC
	if icon.fd < 0 {
		wayland.drop_icon(&old_icon)
		return error('gfx: memfd_create for the window icon failed'@error)
	}
	if wl_ftruncate(icon.fd, i64(pool_size)) != 0 {
		wayland.drop_icon(&old_icon)
		wayland.drop_icon(icon)
		return error('gfx: sizing the window icon buffers to ${pool_size} bytes failed'@error)
	}
	icon.data = &u8(mem.map_pages(usize(pool_size), mem.c_map_read | mem.c_map_write, mem.c_map_shared, icon.fd, i64(0)))
	if icon.data == nil {
		wayland.drop_icon(&old_icon)
		wayland.drop_icon(icon)
		return error('gfx: mapping the ${pool_size} byte window icon buffers failed'@error)
	}
	icon.size = pool_size
	icon.pool = wayland.alloc_id(.unused, slot)
	wayland.create_pool(icon.pool, icon.fd, pool_size)!
	icon.icon = wayland.alloc_id(.unused, slot)
	wayland.request_u(wayland.icon_manager, 1, icon.icon) // create_icon
	offset := 0
	for i := 0; i < icon_count; i++ {
		side :: wl_icon_side(icons[i])
		wl_write_icon_pixels(icon.data + offset, side, icons[i])
		buffer :: wayland.alloc_id(.unused, slot)
		// wl_shm_pool.create_buffer(new_id, offset, w, h, stride, format)
		wayland.request_u5(icon.pool, 0, buffer, u32(offset), u32(side), u32(side), u32(side * 4), c_wl_format_argb8888)
		wayland.request_uu(icon.icon, 2, buffer, u32(1)) // add_buffer(buffer, scale)
		icon.buffers[icon.buffer_count] = buffer
		icon.buffer_count++
		offset += side * side * 4
	}
	wayland.request_uu(wayland.icon_manager, 2, window_slot.toplevel, icon.icon) // set_icon
	wayland.drop_icon(&old_icon)
}

// wl_icon_side returns the side length of the square icon buffer of `icon`.
fn wl_icon_side(icon WindowIcon) int {
	return if icon.width > icon.height { icon.width } else { icon.height }
}

// wl_write_icon_pixels writes `icon` centered on a transparent `side` x `side` square of premultiplied
// ARGB8888 pixels at `dst`.
fn wl_write_icon_pixels(dst &u8, side int, icon WindowIcon) {
	mem.memset(dst, 0, isize(side * side * 4))
	left :: (side - icon.width) / 2
	top :: (side - icon.height) / 2
	for y := 0; y < icon.height; y++ {
		for x := 0; x < icon.width; x++ {
			src_offset :: ((y * icon.width) + x) * 4
			dst_offset :: (((top + y) * side) + left + x) * 4
			alpha :: u32(icon.pixels[src_offset + 3])
			dst[dst_offset] = u8(((u32(icon.pixels[src_offset + 2]) * alpha) + 127) / 255)
			dst[dst_offset + 1] = u8(((u32(icon.pixels[src_offset + 1]) * alpha) + 127) / 255)
			dst[dst_offset + 2] = u8(((u32(icon.pixels[src_offset]) * alpha) + 127) / 255)
			dst[dst_offset + 3] = u8(alpha)
		}
	}
}

// drop_icon destroys the protocol objects of `icon` and frees its shared memory.
fn (s &WaylandState) drop_icon(icon &WaylandIcon) {
	if icon.icon != u32(0) {
		s.request(icon.icon, 0) // xdg_toplevel_icon_v1.destroy
		s.forget_id(icon.icon)
		icon.icon = u32(0)
	}
	for i := 0; i < icon.buffer_count; i++ {
		s.request(icon.buffers[i], 0) // wl_buffer.destroy
		s.forget_id(icon.buffers[i])
	}
	icon.buffer_count = 0
	if icon.pool != u32(0) {
		s.request(icon.pool, 1) // wl_shm_pool.destroy
		s.forget_id(icon.pool)
		icon.pool = u32(0)
	}
	if icon.data != nil {
		mem.unmap_pages(icon.data, usize(icon.size))
		icon.data = nil
	}
	if icon.fd >= 0 {
		wl_close(icon.fd)
		icon.fd = -1
	}
}

// set_vsync turns frame pacing of `window` on or off. With vsync on, `present` waits for the frame callback
// and a free shm buffer before commit, with it off the compositor shows whatever is committed.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	wayland.windows[slot].is_vsync = is_vsync
	if !is_vsync {
		wayland.windows[slot].frame_callback = u32(0)
	}
}

// is_vsync returns `true` if `window` paces `present` to the display, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	slot :: c.window_index(window) or { return false }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].is_vsync
}

// start_window_move asks the compositor to move `window` with the pointer until the button is released.
// It needs the serial of a held button press, so call it from a `mouse_down` on a drag handle.
pub fn (c &Context) start_window_move(window Window) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	if wayland.seat == u32(0) {
		return error('gfx: no wl_seat, an interactive move needs an input device'@error)
	}
	if wayland.last_input_serial == u32(0) {
		return error('gfx: an interactive move needs a recent input event to authorize it'@error)
	}
	wayland.request_uu(wayland.windows[slot].toplevel, 5, wayland.seat, wayland.last_input_serial) // xdg_toplevel.move
	c.wl_dispatch(wayland, false)!
}

// start_window_resize asks the compositor for an interactive resize of `window` pulling `edge`.
// Like `start_window_move`, it needs the serial of a held button press.
pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	if wayland.seat == u32(0) {
		return error('gfx: no wl_seat, an interactive resize needs an input device'@error)
	}
	if wayland.last_input_serial == u32(0) {
		return error('gfx: an interactive resize needs a recent input event to authorize it'@error)
	}
	// xdg_toplevel.resize(seat, serial, edges)
	wayland.request_uii(wayland.windows[slot].toplevel, 6, wayland.seat, int(wayland.last_input_serial), int(edge))
	c.wl_dispatch(wayland, false)!
}

// set_window_decorated asks the compositor to draw the frame of `window` if `is_decorated`, or to leave it borderless.
// It returns an error if the compositor has no `zxdg_decoration_manager_v1`.
pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	window_slot := &wayland.windows[slot]
	if window_slot.decoration == u32(0) {
		return error('gfx: the compositor has no zxdg_decoration_manager_v1'@error)
	}
	decoration_mode :: if is_decorated { c_wl_decoration_server_side } else { c_wl_decoration_client_side }
	wayland.request_u(window_slot.decoration, 1, decoration_mode) // set_mode
	window_slot.is_decorated = is_decorated
	c.wl_dispatch(wayland, false)!
}

// is_window_decorated returns `true` if the compositor draws the frame of `window`.
pub fn (c &Context) is_window_decorated(window Window) bool {
	slot :: c.window_index(window) or { return false }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].is_decorated
}

// wl_set_position places window `slot` through KWin protocol `org_kde_plasma_surface`.
fn (c &Context) wl_set_position(wayland &WaylandState, slot int, x int, y int) ! {
	window_slot := &wayland.windows[slot]
	if wayland.plasma_shell == u32(0) {
		return error('gfx: this compositor has no protocol a client can place a window with (xdg-shell has none, org_kde_plasma_shell is absent)'@error)
	}
	if window_slot.plasma_surface == u32(0) {
		plasma_surface :: wayland.alloc_id(.unused, slot)
		wayland.request_uu(wayland.plasma_shell, 0, plasma_surface, window_slot.surface) // get_surface
		window_slot.plasma_surface = plasma_surface
	}
	wayland.request_ii(window_slot.plasma_surface, 2, x, y) // set_position
	window_slot.requested_x = x
	window_slot.requested_y = y
}

// set_window_pos moves `window` to (`x`, `y`) on the screen. xdg-shell can not place windows, so it needs KWin
// `org_kde_plasma_shell` and returns an error without it, `start_window_move` works on all compositors.
pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	slot :: c.window_index(window)!
	wayland := &WaylandState(c.window_state)
	c.wl_set_position(wayland, slot, x, y)!
	wayland.request(wayland.windows[slot].surface, 6) // commit, so the position applies
	c.wl_dispatch(wayland, false)!
	if wayland.is_dead {
		return error('gfx: the compositor rejected the placement: ${wayland.dead_reason}'@error)
	}
}

// window_x returns the requested x position of `window`. Wayland never reports window positions back.
pub fn (c &Context) window_x(window Window) int {
	slot :: c.window_index(window) or { return 0 }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].requested_x
}

// window_y returns the requested y position of `window`, see `window_x`.
pub fn (c &Context) window_y(window Window) int {
	slot :: c.window_index(window) or { return 0 }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].requested_y
}

// window_width returns the current width of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_width(window Window) int {
	slot :: c.window_index(window) or { return 0 }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].width
}

// window_height returns the current height of `window` in pixels, or `0` for a stale handle.
pub fn (c &Context) window_height(window Window) int {
	slot :: c.window_index(window) or { return 0 }
	wayland :: &WaylandState(c.window_state)
	return wayland.windows[slot].height
}

// display_infos returns the displays, the `wl_output`s of the compositor. The first output is the primary display,
// Wayland has none. Without `zxdg_output_manager_v1` sizes are the output mode divided by the integer output scale,
// which is wrong for fractional scales. Usable bounds are the bounds, Wayland has no protocol for them.
fn (c &Context) display_infos() []DisplayInfo {
	wayland :: c.wl_state() or { return []DisplayInfo{} }
	return wayland.display_infos
}

fn (c &Context) wl_update_displays(wayland &WaylandState) {
	infos := []DisplayInfo{cap: wayland.outputs.len, @allocator: c.allocator}
	for output in wayland.outputs {
		// `wl_output` version 1 has no `done`
		is_known :: (output.has_done || output.version < u32(2)) && (output.xdg_output == u32(0) || output.logical_w > 0)
		if is_known {
			infos << output.display_info(infos.len == 0)
		}
	}
	if wayland.are_display_events_on {
		queue_display_events(wayland.events, wayland.display_infos, infos)
	}
	wayland.display_infos.free()
	wayland.display_infos = infos
}

// display_info returns the display info of output `o`.
fn (o &WaylandOutput) display_info(is_primary bool) DisplayInfo {
	is_rotated :: o.transform % 2 == 1
	pixel_width :: if is_rotated { o.mode_height } else { o.mode_width }
	pixel_height :: if is_rotated { o.mode_width } else { o.mode_height }
	integer_scale :: if o.scale > 0 { o.scale } else { 1 }
	// fractional scales are multiples of 1/120 (`wp_fractional_scale_v1`) size is rounded
	bounds :: Rect{
		x: o.x
		y: o.y
		w: if o.logical_w > 0 { o.logical_w } else { pixel_width / integer_scale }
		h: if o.logical_h > 0 { o.logical_h } else { pixel_height / integer_scale }
	}
	info := DisplayInfo{
		display:       Display{
			id: o.global_name
		}
		bounds:        bounds
		usable_bounds: bounds
		pixel_width:   pixel_width
		pixel_height:  pixel_height
		scale:         if bounds.w > 0 { f32(((pixel_width * 120) + (bounds.w / 2)) / bounds.w) / 120.0 } else { f32(integer_scale) }
		is_primary:    is_primary
	}
	info.set_name(&o.name_bytes[0], o.name_len)
	return info
}

// pointer_display returns the display of the window under the pointer, or 0 `Display`.
// Wayland has no global pointer position, so it is 0 `Display` if the pointer is outside all windows.
pub fn (c &Context) pointer_display() Display {
	wayland :: c.wl_state() or { return Display{} }
	if wayland.pointer_focus_slot < 0 {
		return Display{}
	}
	return wayland.output_display(wayland.windows[wayland.pointer_focus_slot].output)
}

// window_display returns the display `window` entered last, or 0 `Display`.
pub fn (c &Context) window_display(window Window) Display {
	slot :: c.window_index(window) or { return Display{} }
	wayland :: &WaylandState(c.window_state)
	return wayland.output_display(wayland.windows[slot].output)
}

// output_display returns the display of `wl_output` `object`, or 0 `Display`.
fn (s &WaylandState) output_display(object u32) Display {
	if object == u32(0) {
		return Display{}
	}
	for output in s.outputs {
		if output.object == object {
			return Display{
				id: output.global_name
			}
		}
	}
	return Display{}
}

// poll_event pops the next pending event into `event`, pumping the connection
// first. Returns `false` if no event is pending.
pub fn (c &Context) poll_event(event &input.Event) bool {
	if c.window_state == nil {
		return false
	}
	wayland := &WaylandState(c.window_state)
	if wayland.is_dead {
		return false
	}
	c.wl_dispatch(wayland, false) or { return false }
	wayland.queue_key_repeats()
	return c.window_poll(wayland.events, event)
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.window_index(window)!
	return (&WaylandState(c.window_state)).events
}

fn (s &WaylandState) push_event(event input.Event) {
	s.events.push(event)
}

fn (s &WaylandState) alloc_id(kind WaylandObjectKind, owner int) u32 {
	// reuse released ids, `present` takes a new frame callback per frame and would grow the object tables
	id := u32(0)
	if s.released_object_ids.len > 0 {
		id = s.released_object_ids[s.released_object_ids.len - 1]
		s.released_object_ids.delete(s.released_object_ids.len - 1)
	} else {
		id = s.next_object_id
		s.next_object_id++
	}
	s.grow_ids(id)
	if int(id) < s.kind_by_object_id.len {
		s.kind_by_object_id[int(id)] = u8(kind)
		s.owner_slot_by_object_id[int(id)] = u16(owner)
	}
	return id
}

// grow_ids grows the object tables to cover object id `id`. Events of ids outside the tables are lost.
fn (s &WaylandState) grow_ids(id u32) {
	for s.kind_by_object_id.len <= int(id) {
		s.kind_by_object_id << u8(WaylandObjectKind.unused)
		s.owner_slot_by_object_id << u16(0)
	}
}

// release_id removes client object `id` from the object tables and makes it reusable.
// It handles `wl_display.delete_id`.
fn (s &WaylandState) release_id(id u32) {
	if id == u32(0) || int(id) >= s.kind_by_object_id.len {
		return
	}
	for slot := 0; slot < s.windows.len; slot++ {
		if s.windows[slot].frame_callback == id {
			s.windows[slot].frame_callback = u32(0)
		}
	}
	s.kind_by_object_id[int(id)] = u8(WaylandObjectKind.unused)
	s.owner_slot_by_object_id[int(id)] = u16(0)
	s.released_object_ids << id
}

fn (s &WaylandState) forget_id(id u32) {
	if int(id) < s.kind_by_object_id.len {
		s.kind_by_object_id[int(id)] = u8(WaylandObjectKind.unused)
	}
}

fn (s &WaylandState) send_raw(bytes &u8, size int) {
	if s.is_dead {
		return
	}
	sent := 0
	for sent < size {
		sent_now :: int(wl_send(s.socket_fd, bytes + sent, usize(size - sent), 0))
		if sent_now <= 0 {
			s.is_dead = true
			s.dead_reason = 'send failed'
			return
		}
		sent += sent_now
	}
}

fn (s &WaylandState) request(object u32, opcode int) {
	message := [8]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(8) << u32(16)) | u32(opcode))
	s.send_raw(&message[0], 8)
}

fn (s &WaylandState) request_u(object u32, opcode int, arg1 u32) {
	message := [12]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(12) << u32(16)) | u32(opcode))
	binary.write_le_u32_ptr(&message[0], 8, arg1)
	s.send_raw(&message[0], 12)
}

fn (s &WaylandState) request_uu(object u32, opcode int, arg1 u32, arg2 u32) {
	message := [16]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(16) << u32(16)) | u32(opcode))
	binary.write_le_u32_ptr(&message[0], 8, arg1)
	binary.write_le_u32_ptr(&message[0], 12, arg2)
	s.send_raw(&message[0], 16)
}

fn (s &WaylandState) request_ii(object u32, opcode int, arg1 int, arg2 int) {
	s.request_uu(object, opcode, u32(arg1), u32(arg2))
}

// request_uii sends a request with an object id and two i32 arguments.
fn (s &WaylandState) request_uii(object u32, opcode int, arg1 u32, arg2 int, arg3 int) {
	message := [20]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(20) << u32(16)) | u32(opcode))
	binary.write_le_u32_ptr(&message[0], 8, arg1)
	binary.write_le_u32_ptr(&message[0], 12, u32(arg2))
	binary.write_le_u32_ptr(&message[0], 16, u32(arg3))
	s.send_raw(&message[0], 20)
}

fn (s &WaylandState) request_i4(object u32, opcode int, arg1 int, arg2 int, arg3 int, arg4 int) {
	message := [24]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(24) << u32(16)) | u32(opcode))
	binary.write_le_u32_ptr(&message[0], 8, u32(arg1))
	binary.write_le_u32_ptr(&message[0], 12, u32(arg2))
	binary.write_le_u32_ptr(&message[0], 16, u32(arg3))
	binary.write_le_u32_ptr(&message[0], 20, u32(arg4))
	s.send_raw(&message[0], 24)
}

// request_u5 sends a request with five u32/i32 arguments after a new id.
fn (s &WaylandState) request_u5(object u32, opcode int, new_id u32, arg1 u32, arg2 u32, arg3 u32, arg4 u32, arg5 u32) {
	message := [32]u8{}
	binary.write_le_u32_ptr(&message[0], 0, object)
	binary.write_le_u32_ptr(&message[0], 4, (u32(32) << u32(16)) | u32(opcode))
	binary.write_le_u32_ptr(&message[0], 8, new_id)
	binary.write_le_u32_ptr(&message[0], 12, arg1)
	binary.write_le_u32_ptr(&message[0], 16, arg2)
	binary.write_le_u32_ptr(&message[0], 20, arg3)
	binary.write_le_u32_ptr(&message[0], 24, arg4)
	binary.write_le_u32_ptr(&message[0], 28, arg5)
	s.send_raw(&message[0], 32)
}

fn (s &WaylandState) request_s(object u32, opcode int, text string) {
	string_wire_len :: int(text.len) + 1 // wire length includes the NUL
	padded_string_len :: ((string_wire_len + 3) / 4) * 4
	message_size :: 8 + 4 + padded_string_len
	message := []u8{len: message_size}
	binary.write_le_u32(&message, 0, object)
	binary.write_le_u32(&message, 4, (u32(message_size) << u32(16)) | u32(opcode))
	binary.write_le_u32(&message, 8, u32(string_wire_len))
	mem.memcpy(&u8(message.data) + 12, text.str, isize(text.len))
	s.send_raw(&u8(message.data), message_size)
	message.free()
}

// bind sends `wl_registry.bind(name, interface, version, new_id)`.
fn (s &WaylandState) bind(name u32, interface string, version u32, new_id u32) {
	string_wire_len :: int(interface.len) + 1
	padded_string_len :: ((string_wire_len + 3) / 4) * 4
	message_size :: 8 + 4 + 4 + padded_string_len + 4 + 4
	message := []u8{len: message_size}
	binary.write_le_u32(&message, 0, s.registry)
	binary.write_le_u32(&message, 4, (u32(message_size) << u32(16)) | u32(0))
	binary.write_le_u32(&message, 8, name)
	binary.write_le_u32(&message, 12, u32(string_wire_len))
	mem.memcpy(&u8(message.data) + 16, interface.str, isize(interface.len))
	binary.write_le_u32(&message, 16 + padded_string_len, version)
	binary.write_le_u32(&message, 16 + padded_string_len + 4, new_id)
	s.send_raw(&u8(message.data), message_size)
	message.free()
}

// create_pool sends `wl_shm.create_pool(new_id, fd, size)`, passing `shm_fd` as SCM_RIGHTS ancillary data.
fn (s &WaylandState) create_pool(new_id u32, shm_fd int, pool_size int) ! {
	request := [16]u8{}
	binary.write_le_u32_ptr(&request[0], 0, s.shm)
	binary.write_le_u32_ptr(&request[0], 4, (u32(16) << u32(16)) | u32(0))
	binary.write_le_u32_ptr(&request[0], 8, new_id)
	binary.write_le_u32_ptr(&request[0], 12, u32(pool_size))
	s.send_with_fd(&request[0], 16, shm_fd) or {
		return error('gfx: passing the shm shm_fd to the compositor failed'@error)
	}
}

// send_with_fd sends request `bytes` of `size` bytes with file descriptor `fd` as SCM_RIGHTS ancillary data.
fn (s &WaylandState) send_with_fd(bytes &u8, size int, fd int) ! {
	// cmsg is len(u64) level(int) type(int) fd(int) and pad, 24 bytes space and 20 bytes len
	control_message := [24]u8{}
	binary.write_le_u64_ptr(&control_message[0], 0, u64(20))
	binary.write_le_u32_ptr(&control_message[0], 8, u32(c_sol_socket))
	binary.write_le_u32_ptr(&control_message[0], 12, u32(c_scm_rights))
	binary.write_le_u32_ptr(&control_message[0], 16, u32(fd))
	io_vector := iovec{
		iov_base: bytes
		iov_len:  usize(size)
	}
	message_header := msghdr{
		msg_name:       nil
		msg_namelen:    u32(0)
		msg_iov:        &io_vector
		msg_iovlen:     usize(1)
		msg_control:    &control_message[0]
		msg_controllen: usize(24)
		msg_flags:      0
	}
	if wl_sendmsg(s.socket_fd, &message_header, 0) < 0 {
		return error('gfx: sendmsg with a file descriptor failed'@error)
	}
}

// request_us sends a request with a u32 and a string argument, an empty `text` is a null string.
fn (s &WaylandState) request_us(object u32, opcode int, arg1 u32, text string) {
	string_wire_len :: if text.len > 0 { int(text.len) + 1 } else { 0 }
	message_size :: 8 + 4 + 4 + wl_padded_len(string_wire_len)
	message := []u8{len: message_size}
	binary.write_le_u32(&message, 0, object)
	binary.write_le_u32(&message, 4, (u32(message_size) << u32(16)) | u32(opcode))
	binary.write_le_u32(&message, 8, arg1)
	binary.write_le_u32(&message, 12, u32(string_wire_len))
	mem.memcpy(&u8(message.data) + 16, text.str, isize(text.len))
	s.send_raw(&u8(message.data), message_size)
	message.free()
}

// wait_readable waits up to `timeout_ms` for compositor bytes. Returns `> 0`
// if the socket is readable, `0` on timeout, `< 0` on error.
fn (s &WaylandState) wait_readable(timeout_ms int) int {
	poll_request := pollfd{
		fd:     s.socket_fd
		events: i16(1) // POLLIN
	}
	return wl_poll(&poll_request, u64(1), timeout_ms)
}

// wl_roundtrip sends `wl_display.sync` and handles events until its callback fires.
fn (c &Context) wl_roundtrip(wayland &WaylandState) ! {
	sync_callback :: wayland.alloc_id(.callback, 0)
	wayland.request_u(u32(1), 0, sync_callback) // wl_display.sync
	for {
		if wayland.is_dead {
			return error('gfx: the Wayland connection died: ${wayland.dead_reason}'@error)
		}
		// parse first, the callback may already be in the receive buffer
		if c.wl_parse_messages(wayland, sync_callback) {
			wayland.forget_id(sync_callback)
			return
		}
		if wayland.read_socket(true) == 0 {
			return error('gfx: the Wayland compositor closed the connection'@error)
		}
	}
}

fn (c &Context) wl_dispatch(wayland &WaylandState, should_block bool) ! {
	if wayland.is_dead {
		return error('gfx: the Wayland connection died: ${wayland.dead_reason}'@error)
	}
	wayland.read_socket(should_block)
	c.wl_parse_messages(wayland, u32(0))
}

// read_socket appends available socket bytes to the receive buffer. It returns the bytes read,
// or `0` if none, which in blocking mode means the connection closed.
fn (s &WaylandState) read_socket(should_block bool) int {
	recv_flags :: if should_block { 0 } else { c_msg_dontwait }
	free_space :: s.receive_buffer.len - s.received_len
	if free_space <= 0 {
		return 0
	}
	received :: int(wl_recv(s.socket_fd, &u8(s.receive_buffer.data) + s.received_len, usize(free_space), recv_flags))
	if received > 0 {
		s.received_len += received
		return received
	}
	if received == 0 && should_block {
		s.is_dead = true
		s.dead_reason = 'connection closed'
	}
	return 0
}

// wl_parse_messages handles all complete messages in the receive buffer. Returns
// `true` if `awaited_callback` fired.
fn (c &Context) wl_parse_messages(wayland &WaylandState, awaited_callback u32) bool {
	has_awaited_callback_fired := false
	offset := 0
	for wayland.received_len - offset >= 8 {
		message :: &u8(wayland.receive_buffer.data) + offset
		object :: binary.read_le_u32_ptr(message, 0)
		size_and_opcode :: binary.read_le_u32_ptr(message, 4)
		message_size :: int(size_and_opcode >> u32(16))
		opcode :: int(size_and_opcode & u32(0xffff))
		if message_size < 8 || wayland.received_len - offset < message_size {
			break
		}
		if c.wl_handle_event(wayland, object, opcode, message + 8, message_size - 8, awaited_callback) {
			has_awaited_callback_fired = true
		}
		offset += message_size
	}
	if offset > 0 && offset < wayland.received_len {
		mem.memmove(wayland.receive_buffer.data, &u8(wayland.receive_buffer.data) + offset, isize(wayland.received_len - offset))
	}
	wayland.received_len -= offset
	return has_awaited_callback_fired
}

// wl_handle_event handles one protocol event. Returns `true` if it was `awaited_callback`.
fn (c &Context) wl_handle_event(wayland &WaylandState, object u32, opcode int, args &u8, args_len int, awaited_callback u32) bool {
	if object >= c_wl_server_id_min {
		wayland.handle_data_offer_event(object, opcode, args, args_len)
		return false
	}
	kind := WaylandObjectKind.unused
	owner := 0
	if int(object) < wayland.kind_by_object_id.len {
		kind = WaylandObjectKind(int(wayland.kind_by_object_id[int(object)]))
		owner = int(wayland.owner_slot_by_object_id[int(object)])
	}
	if kind == .display {
		if opcode == 0 && args_len >= 12 {
			// wl_display.error(object, code, message)
			wayland.is_dead = true
			error_code :: binary.read_le_u32_ptr(args, 4)
			wayland.dead_reason = 'wl_display error error_code ${error_code}'@error
		}
		if opcode == 1 && args_len >= 4 {
			// delete_id(id), the compositor destroyed the object and the id is reusable
			wayland.release_id(binary.read_le_u32_ptr(args, 0))
		}
		return false
	}
	if kind == .callback {
		if owner >= 0 && owner < wayland.windows.len && wayland.windows[owner].frame_callback == object {
			wayland.windows[owner].frame_callback = u32(0)
			wayland.forget_id(object)
		}
		return object == awaited_callback && awaited_callback != u32(0)
	}
	if kind == .decoration {
		if opcode == 0 && args_len >= 4 && owner >= 0 && owner < wayland.windows.len {
			// configure(mode), the mode chosen by the compositor
			wayland.windows[owner].is_decorated = binary.read_le_u32_ptr(args, 0) == c_wl_decoration_server_side
		}
		return false
	}
	if kind == .registry {
		if opcode == 0 && args_len >= 12 {
			// global(name, interface string, version)
			name :: binary.read_le_u32_ptr(args, 0)
			interface_wire_len :: int(binary.read_le_u32_ptr(args, 4))
			if interface_wire_len <= 0 || 8 + interface_wire_len > args_len {
				return false
			}
			version :: binary.read_le_u32_ptr(args, 8 + (((interface_wire_len + 3) / 4) * 4))
			$if @d.gfx_trace_globals {
				interface_name :: cstring_to_wstring(args + 8, context.temp_allocator)
				println('wl global ${name}: ${interface_name} v${version}'@temp)
			}
			if wl_is_interface(args, 8, interface_wire_len, 'wl_compositor') {
				wayland.has_compositor = true
				wayland.compositor_global_name = name
				wayland.compositor_version = version
			}
			if wl_is_interface(args, 8, interface_wire_len, 'wl_shm') {
				wayland.has_shm = true
				wayland.shm_global_name = name
			}
			if wl_is_interface(args, 8, interface_wire_len, 'xdg_wm_base') {
				wayland.has_wm_base = true
				wayland.wm_base_global_name = name
			}
			if wl_is_interface(args, 8, interface_wire_len, 'wl_seat') {
				wayland.has_seat = true
				wayland.seat_global_name = name
				wayland.seat_version = version
			}
			if wl_is_interface(args, 8, interface_wire_len, 'zxdg_decoration_manager_v1') {
				wayland.has_decoration_manager = true
				wayland.decoration_manager_global_name = name
			}
			if wl_is_interface(args, 8, interface_wire_len, 'org_kde_plasma_shell') {
				wayland.has_plasma_shell = true
				wayland.plasma_shell_global_name = name
			}
			if wl_is_interface(args, 8, interface_wire_len, 'wl_output') {
				// version 2 has `scale` and `done`, version 4 `name`
				output_version :: wl_min_u32(version, u32(4))
				output_object :: wayland.alloc_id(.output, wayland.outputs.len)
				wayland.bind(name, 'wl_output', output_version, output_object)
				wayland.outputs << WaylandOutput{
					global_name: name
					object:      output_object
					version:     output_version
				}
				if wayland.xdg_output_manager != u32(0) {
					wayland.make_xdg_output(wayland.outputs.len - 1)
				}
			}
			if wl_is_interface(args, 8, interface_wire_len, 'wl_data_device_manager') {
				wayland.data_device_manager_global_name = name
				wayland.data_device_manager_version = version
			}
			if wl_is_interface(args, 8, interface_wire_len, 'xdg_toplevel_icon_manager_v1') {
				wayland.icon_manager_global_name = name
			}
			if wl_is_interface(args, 8, interface_wire_len, 'zxdg_output_manager_v1') {
				wayland.xdg_output_manager_global_name = name
				wayland.xdg_output_manager_version = version
			}
		}
		if opcode == 1 && args_len >= 4 {
			// global_remove(name), an unplugged output
			if wayland.remove_output(binary.read_le_u32_ptr(args, 0)) {
				c.wl_update_displays(wayland)
			}
		}
		return false
	}
	if kind == .output {
		if owner >= 0 && owner < wayland.outputs.len {
			wayland.handle_output_event(owner, opcode, args, args_len)
			if opcode == 2 {
				// done()
				wayland.outputs[owner].has_done = true
				c.wl_update_displays(wayland)
			}
		}
		return false
	}
	if kind == .xdg_output {
		if opcode == 2 {
			// done() of versions before 3
			c.wl_update_displays(wayland)
			return false
		}
		if owner >= 0 && owner < wayland.outputs.len && args_len >= 8 {
			first :: int(i32(binary.read_le_u32_ptr(args, 0)))
			second :: int(i32(binary.read_le_u32_ptr(args, 4)))
			if opcode == 0 {
				// logical_position(x, y)
				wayland.outputs[owner].x = first
				wayland.outputs[owner].y = second
			}
			if opcode == 1 {
				// logical_size(width, height)
				wayland.outputs[owner].logical_w = first
				wayland.outputs[owner].logical_h = second
			}
		}
		return false
	}
	if kind == .surface {
		if owner >= 0 && owner < wayland.windows.len && args_len >= 4 {
			output :: binary.read_le_u32_ptr(args, 0)
			if opcode == 0 {
				// enter(output)
				wayland.windows[owner].output = output
			}
			if opcode == 1 && wayland.windows[owner].output == output {
				// leave(output)
				wayland.windows[owner].output = u32(0)
			}
		}
		return false
	}
	if kind == .wm_base {
		if opcode == 0 && args_len >= 4 {
			// ping(serial) - answer pong(serial)
			wayland.request_u(wayland.wm_base, 3, binary.read_le_u32_ptr(args, 0))
		}
		return false
	}
	if kind == .buffer {
		if opcode == 0 && owner >= 0 && owner < wayland.windows.len {
			// release() - the compositor is done reading this buffer
			if wayland.windows[owner].buffers[0] == object {
				wayland.windows[owner].is_buffer_in_use[0] = false
			}
			if wayland.windows[owner].buffers[1] == object {
				wayland.windows[owner].is_buffer_in_use[1] = false
			}
		}
		return false
	}
	if kind == .xdg_surface {
		if opcode == 0 && args_len >= 4 {
			// configure(serial) - ack it, then apply any pending resize
			wayland.request_u(object, 4, binary.read_le_u32_ptr(args, 0))
			if owner >= 0 && owner < wayland.windows.len {
				wayland.windows[owner].is_configured = true
				if wayland.windows[owner].state == .alive && wayland.windows[owner].pending_width > 0 {
					c.wl_resize_window(wayland, owner)
				}
			}
		}
		return false
	}
	if kind == .seat {
		if opcode == 0 && args_len >= 4 {
			// capabilities(caps), 1 is pointer, 2 keyboard and 4 touch
			capabilities :: binary.read_le_u32_ptr(args, 0)
			if (capabilities & u32(1)) != u32(0) && wayland.pointer == u32(0) {
				wayland.pointer = wayland.alloc_id(.pointer, 0)
				wayland.request_u(wayland.seat, 0, wayland.pointer) // get_pointer
			}
			if (capabilities & u32(2)) != u32(0) && wayland.keyboard == u32(0) {
				wayland.keyboard = wayland.alloc_id(.keyboard, 0)
				wayland.request_u(wayland.seat, 1, wayland.keyboard) // get_keyboard
			}
			if (capabilities & u32(4)) != u32(0) && wayland.touch == u32(0) {
				wayland.touch = wayland.alloc_id(.touch, 0)
				wayland.request_u(wayland.seat, 2, wayland.touch) // get_touch
			}
		}
		return false
	}
	if kind == .pointer {
		wayland.handle_pointer_event(opcode, args, args_len)
		return false
	}
	if kind == .keyboard {
		wayland.handle_keyboard_event(opcode, args, args_len)
		return false
	}
	if kind == .touch {
		wayland.handle_touch_event(opcode, args, args_len)
		return false
	}
	if kind == .data_device {
		c.wl_handle_data_device_event(wayland, opcode, args, args_len)
		return false
	}
	if kind == .toplevel {
		if opcode == 0 && args_len >= 8 {
			// configure(width, height, states) - `0` means the client decides
			width :: int(binary.read_le_u32_ptr(args, 0))
			height :: int(binary.read_le_u32_ptr(args, 4))
			if owner >= 0 && owner < wayland.windows.len {
				window_slot := &wayland.windows[owner]
				was_fullscreen :: window_slot.is_fullscreen
				window_slot.is_fullscreen = wl_has_toplevel_state(args, args_len, c_wl_toplevel_state_fullscreen)
				if width > 0 && height > 0 {
					window_slot.pending_width = width
					window_slot.pending_height = height
				} else if was_fullscreen && !window_slot.is_fullscreen {
					window_slot.pending_width = window_slot.windowed_width
					window_slot.pending_height = window_slot.windowed_height
				}
			}
		}
		if opcode == 1 {
			// close()
			if owner >= 0 && owner < wayland.windows.len && wayland.windows[owner].state == .alive {
				wayland.windows[owner].should_close = true
				wayland.push_event(input.Event{
					type:   .window_close
					window: (u32(wayland.windows[owner].generation) << u32(16)) | u32(owner + 1)
				})
			}
		}
		return false
	}
	return false
}

// handle_output_event handles the `geometry`, `mode`, `scale` and `name` events of output `index`.
fn (s &WaylandState) handle_output_event(index int, opcode int, args &u8, args_len int) {
	output := &s.outputs[index]
	if opcode == 0 && args_len >= 28 {
		// geometry(x, y, physical_width, physical_height, subpixel, make, model, transform)
		output.x = int(i32(binary.read_le_u32_ptr(args, 0)))
		output.y = int(i32(binary.read_le_u32_ptr(args, 4)))
		make_offset :: 20
		model_offset :: make_offset + 4 + wl_padded_len(int(binary.read_le_u32_ptr(args, make_offset)))
		if model_offset + 4 > args_len {
			return
		}
		transform_offset :: model_offset + 4 + wl_padded_len(int(binary.read_le_u32_ptr(args, model_offset)))
		if transform_offset + 4 <= args_len {
			output.transform = int(binary.read_le_u32_ptr(args, transform_offset))
		}
		return
	}
	if opcode == 1 && args_len >= 16 {
		// mode(flags, width, height, refresh), flag 1 is the current mode
		if (binary.read_le_u32_ptr(args, 0) & u32(1)) != u32(0) {
			output.mode_width = int(binary.read_le_u32_ptr(args, 4))
			output.mode_height = int(binary.read_le_u32_ptr(args, 8))
		}
		return
	}
	if opcode == 3 && args_len >= 4 {
		// scale(factor)
		output.scale = int(binary.read_le_u32_ptr(args, 0))
		return
	}
	if opcode == 4 && args_len >= 4 {
		// name(name), the wire length includes the NUL
		name_wire_len :: int(binary.read_le_u32_ptr(args, 0))
		if name_wire_len > 0 && 4 + name_wire_len <= args_len {
			output.name_len = if name_wire_len - 1 < c_display_name_max { name_wire_len - 1 } else { c_display_name_max }
			mem.memcpy(&output.name_bytes[0], args + 4, isize(output.name_len))
		}
	}
}

// remove_output removes the output of global `global_name` from `outputs` and returns `true`, or `false` if there
// is none.
fn (s &WaylandState) remove_output(global_name u32) bool {
	for i := 0; i < s.outputs.len; i++ {
		if s.outputs[i].global_name != global_name {
			continue
		}
		object :: s.outputs[i].object
		for slot := 0; slot < s.windows.len; slot++ {
			if s.windows[slot].output == object {
				s.windows[slot].output = u32(0)
			}
		}
		s.forget_id(object)
		if s.outputs[i].xdg_output != u32(0) {
			s.request(s.outputs[i].xdg_output, 0) // zxdg_output_v1.destroy
		}
		s.outputs.delete(i)
		// the owner of output objects is the output index
		for j := i; j < s.outputs.len; j++ {
			s.owner_slot_by_object_id[int(s.outputs[j].object)] = u16(j)
			if s.outputs[j].xdg_output != u32(0) {
				s.owner_slot_by_object_id[int(s.outputs[j].xdg_output)] = u16(j)
			}
		}
		return true
	}
	return false
}

// handle_touch_event handles `wl_touch` down, up and motion events, frame and cancel are ignored.
// Coordinates are 24.8 fixed point surface local pixels.
fn (s &WaylandState) handle_touch_event(opcode int, args &u8, args_len int) {
	if opcode == 0 && args_len >= 24 {
		// down(serial, time, surface, id, x, y)
		s.last_input_serial = binary.read_le_u32_ptr(args, 0)
		slot :: s.surface_window(binary.read_le_u32_ptr(args, 8))
		touch_id :: int(binary.read_le_u32_ptr(args, 12))
		x :: wl_fixed_to_f32(binary.read_le_u32_ptr(args, 16))
		y :: wl_fixed_to_f32(binary.read_le_u32_ptr(args, 20))
		s.push_window_event(slot, .touch_down, x, y, .mouse_none, .key_none, touch_id)
		return
	}
	if opcode == 1 && args_len >= 12 {
		// up(serial, time, id)
		touch_id :: int(binary.read_le_u32_ptr(args, 8))
		// `up` carries no surface, deliver it to the first live window
		s.push_touch_up(touch_id)
		return
	}
	if opcode == 2 && args_len >= 16 {
		// motion(time, id, x, y)
		touch_id :: int(binary.read_le_u32_ptr(args, 4))
		x :: wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8))
		y :: wl_fixed_to_f32(binary.read_le_u32_ptr(args, 12))
		s.push_touch_move(touch_id, x, y)
		return
	}
}

// push_touch_up queues a `touch_up` for point `touch_id` on the first live window.
fn (s &WaylandState) push_touch_up(touch_id int) {
	for slot := 0; slot < s.windows.len; slot++ {
		if s.windows[slot].state == .alive {
			s.push_window_event(slot, .touch_up, 0.0, 0.0, .mouse_none, .key_none, touch_id)
			return
		}
	}
}

// push_touch_move queues a `touch_move` for point `touch_id` on the first live window.
fn (s &WaylandState) push_touch_move(touch_id int, x f32, y f32) {
	for slot := 0; slot < s.windows.len; slot++ {
		if s.windows[slot].state == .alive {
			s.push_window_event(slot, .touch_move, x, y, .mouse_none, .key_none, touch_id)
			return
		}
	}
}

fn (s &WaylandState) handle_pointer_event(opcode int, args &u8, args_len int) {
	if opcode == 0 && args_len >= 16 {
		// enter(serial, surface, x, y)
		surface :: binary.read_le_u32_ptr(args, 4)
		s.pointer_focus_slot = s.surface_window(surface)
		s.pointer_x = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8))
		s.pointer_y = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 12))
		s.push_window_event(s.pointer_focus_slot, .mouse_move, s.pointer_x, s.pointer_y, .mouse_none, .key_none, 0)
		return
	}
	if opcode == 1 {
		// leave(serial, surface)
		s.pointer_focus_slot = -1
		return
	}
	if opcode == 2 && args_len >= 12 {
		// motion(time, x, y)
		s.pointer_x = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 4))
		s.pointer_y = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8))
		s.push_window_event(s.pointer_focus_slot, .mouse_move, s.pointer_x, s.pointer_y, .mouse_none, .key_none, 0)
		return
	}
	if opcode == 3 && args_len >= 16 {
		// button(serial, time, button, state)
		s.last_input_serial = binary.read_le_u32_ptr(args, 0)
		button_code :: int(binary.read_le_u32_ptr(args, 8))
		is_pressed :: binary.read_le_u32_ptr(args, 12) == u32(1)
		// evdev button codes BTN_LEFT, BTN_RIGHT, BTN_MIDDLE, BTN_SIDE and BTN_EXTRA
		button := input.MouseButton.mouse_none
		if button_code == 0x110 {
			button = .mouse_left
		}
		if button_code == 0x111 {
			button = .mouse_right
		}
		if button_code == 0x112 {
			button = .mouse_middle
		}
		if button_code == 0x113 {
			button = .mouse_x1
		}
		if button_code == 0x114 {
			button = .mouse_x2
		}
		event_type :: if is_pressed { input.EventType.mouse_down } else { .mouse_up }
		s.push_window_event(s.pointer_focus_slot, event_type, s.pointer_x, s.pointer_y, button, .key_none, 0)
		return
	}
	if opcode == 4 && args_len >= 12 {
		// axis(time, axis, value), axis 0 is vertical and 1 horizontal, a positive value scrolls down or right
		axis :: binary.read_le_u32_ptr(args, 4)
		scroll_steps :: wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8)) / 10.0
		if axis == u32(0) {
			// scrolling up is positive, like on the other window systems
			s.push_window_event(s.pointer_focus_slot, .scroll, 0.0, -scroll_steps, .mouse_none, .key_none, 0)
		} else {
			s.push_window_event(s.pointer_focus_slot, .scroll, scroll_steps, 0.0, .mouse_none, .key_none, 0)
		}
	}
}

// queue_key_repeats queues the due `key_down` repeats of the held key. Wayland leaves key repeat to the client.
fn (s &WaylandState) queue_key_repeats() {
	if s.repeat_key == .key_none || s.repeat_rate <= 0 {
		return
	}
	now :: time.sys_mono_now()
	interval_ns :: u64(1000000000 / s.repeat_rate)
	for count := 0; now >= s.next_repeat_ns; count++ {
		if count == c_wl_max_repeat_catch_up {
			s.next_repeat_ns = now + interval_ns
			break
		}
		if s.repeat_slot < 0 || s.repeat_slot >= s.windows.len || s.windows[s.repeat_slot].state != .alive {
			s.repeat_key = .key_none
			return
		}
		s.push_event(input.Event{
			type:      .key_down
			window:    (u32(s.windows[s.repeat_slot].generation) << u32(16)) | u32(s.repeat_slot + 1)
			key:       s.repeat_key
			is_repeat: true
		})
		s.next_repeat_ns += interval_ns
	}
}

fn (s &WaylandState) handle_keyboard_event(opcode int, args &u8, args_len int) {
	if opcode == 5 && args_len >= 8 {
		// repeat_info(rate, delay), a rate of `0` turns repeats off
		s.repeat_rate = int(i32(binary.read_le_u32_ptr(args, 0)))
		s.repeat_delay_ms = int(i32(binary.read_le_u32_ptr(args, 4)))
		return
	}
	if opcode == 1 && args_len >= 8 {
		// enter(serial, surface, keys)
		s.keyboard_focus_slot = s.surface_window(binary.read_le_u32_ptr(args, 4))
		s.push_window_event(s.keyboard_focus_slot, .focus_in, 0.0, 0.0, .mouse_none, .key_none, 0)
		return
	}
	if opcode == 2 && args_len >= 8 {
		// leave(serial, surface)
		s.push_window_event(s.keyboard_focus_slot, .focus_out, 0.0, 0.0, .mouse_none, .key_none, 0)
		s.keyboard_focus_slot = -1
		s.repeat_key = .key_none
		return
	}
	if opcode == 3 && args_len >= 16 {
		// key(serial, time, key, state)
		key_code :: int(binary.read_le_u32_ptr(args, 8))
		is_pressed :: binary.read_le_u32_ptr(args, 12) == u32(1)
		event_type :: if is_pressed { input.EventType.key_down } else { .key_up }
		key :: input.key_from_code(key_code)
		s.push_window_event(s.keyboard_focus_slot, event_type, 0.0, 0.0, .mouse_none, key, 0)
		// only the last pressed key repeats
		if is_pressed && s.repeat_rate > 0 {
			s.repeat_key = key
			s.repeat_slot = s.keyboard_focus_slot
			s.next_repeat_ns = time.sys_mono_now() + (u64(s.repeat_delay_ms) * u64(1000000))
		} else if !is_pressed && key == s.repeat_key {
			s.repeat_key = .key_none
		}
	}
	// keymap(0) and modifiers(4) are ignored
}

// handle_data_offer_event handles the `offer` event of a `wl_data_offer`, `source_actions` and `action` are ignored.
fn (s &WaylandState) handle_data_offer_event(object u32, opcode int, args &u8, args_len int) {
	index :: s.data_offer_index(object)
	if index < 0 || opcode != 0 || args_len < 4 {
		return
	}
	// offer(mime_type)
	if wl_is_interface(args, 4, int(binary.read_le_u32_ptr(args, 0)), c_wl_uri_list_mime) {
		s.data_offers[index].has_uri_list = true
	}
}

// data_offer_index returns the index of `wl_data_offer` `id` in `data_offers`, or `-1`.
fn (s &WaylandState) data_offer_index(id u32) int {
	for i, offer in s.data_offers {
		if offer.id == id {
			return i
		}
	}
	return -1
}

// destroy_data_offer destroys `wl_data_offer` `id` and removes it from `data_offers`.
fn (s &WaylandState) destroy_data_offer(id u32) {
	index :: s.data_offer_index(id)
	if index < 0 {
		return
	}
	s.request(id, 2) // wl_data_offer.destroy
	s.data_offers.delete(index)
	if s.drag_offer == id {
		s.drag_offer = u32(0)
	}
}

// wl_handle_data_device_event handles the drag and drop events of the `wl_data_device`. Only drags offering
// `text/uri-list` over a window are accepted, their drop queues the dropped files.
fn (c &Context) wl_handle_data_device_event(wayland &WaylandState, opcode int, args &u8, args_len int) {
	if opcode == 0 && args_len >= 4 {
		// data_offer(id), the `offer` events of its mime types follow
		wayland.data_offers << WaylandDataOffer{
			id: binary.read_le_u32_ptr(args, 0)
		}
		return
	}
	if opcode == 1 && args_len >= 20 {
		// enter(serial, surface, x, y, id)
		serial :: binary.read_le_u32_ptr(args, 0)
		slot :: wayland.surface_window(binary.read_le_u32_ptr(args, 4))
		offer :: binary.read_le_u32_ptr(args, 16)
		if wayland.drag_offer != u32(0) && wayland.drag_offer != offer {
			wayland.destroy_data_offer(wayland.drag_offer)
		}
		wayland.drag_offer = offer
		wayland.drag_slot = -1
		offer_index :: wayland.data_offer_index(offer)
		if offer_index < 0 {
			return
		}
		if slot < 0 || !wayland.data_offers[offer_index].has_uri_list {
			wayland.request_us(offer, 0, serial, '') // accept(serial, null), nothing to drop here
			return
		}
		wayland.request_us(offer, 0, serial, c_wl_uri_list_mime) // accept
		if wayland.data_device_manager_version >= u32(3) {
			// set_actions(dnd_actions, preferred_action), a file manager may only offer to move files
			wayland.request_uu(offer, 4, c_wl_dnd_action_copy | c_wl_dnd_action_move, c_wl_dnd_action_copy)
		}
		wayland.drag_slot = slot
		wayland.drag_x = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8))
		wayland.drag_y = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 12))
		wayland.push_window_event(slot, .drag_enter, wayland.drag_x, wayland.drag_y, .mouse_none, .key_none, 0)
		return
	}
	if opcode == 2 {
		// leave(), also after a drop, which ends the drag itself
		if wayland.drag_slot >= 0 {
			wayland.push_window_event(wayland.drag_slot, .drag_leave, wayland.drag_x, wayland.drag_y, .mouse_none, .key_none, 0)
			wayland.drag_slot = -1
		}
		if wayland.drag_offer != u32(0) {
			wayland.destroy_data_offer(wayland.drag_offer)
		}
		return
	}
	if opcode == 3 && args_len >= 12 {
		// motion(time, x, y)
		if wayland.drag_slot >= 0 {
			wayland.drag_x = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 4))
			wayland.drag_y = wl_fixed_to_f32(binary.read_le_u32_ptr(args, 8))
			wayland.push_window_event(wayland.drag_slot, .drag_move, wayland.drag_x, wayland.drag_y, .mouse_none, .key_none, 0)
		}
		return
	}
	if opcode == 4 {
		// drop()
		c.wl_receive_drop(wayland)
		return
	}
	if opcode == 5 && args_len >= 4 {
		// selection(id), the clipboard is not used
		selection :: binary.read_le_u32_ptr(args, 0)
		if selection != u32(0) && selection != wayland.drag_offer {
			wayland.destroy_data_offer(selection)
		}
	}
}

// wl_receive_drop reads the `text/uri-list` of the dropped offer through a pipe and queues the dropped files.
fn (c &Context) wl_receive_drop(wayland &WaylandState) {
	slot :: wayland.drag_slot
	offer :: wayland.drag_offer
	wayland.drag_slot = -1
	if slot < 0 || offer == u32(0) {
		return
	}
	uri_list := c.wl_read_offer(wayland, offer, c_wl_uri_list_mime)
	if wayland.data_device_manager_version >= u32(3) {
		wayland.request(offer, 3) // finish
	}
	wayland.destroy_data_offer(offer)
	paths := file_uri_list_paths(uri_list, c.allocator)
	c.allocator.free(uri_list.str)
	window :: (u32(wayland.windows[slot].generation) << u32(16)) | u32(slot + 1)
	c.queue_drop(wayland.events, window, wayland.drag_x, wayland.drag_y, paths)
	paths.free()
}

// wl_read_offer returns the data of `wl_data_offer` `offer` as `mime_type`, or an empty string if the source
// sends none in time.
fn (c &Context) wl_read_offer(wayland &WaylandState, offer u32, mime_type string) string {
	pipe_fds := [2]i32{}
	if wl_pipe2(&pipe_fds[0], c_wl_o_cloexec) != 0 {
		return ''
	}
	read_fd :: int(pipe_fds[0])
	write_fd :: int(pipe_fds[1])
	// receive(mime_type, fd), the source writes to the pipe and closes it
	string_wire_len :: int(mime_type.len) + 1
	message_size :: 8 + 4 + wl_padded_len(string_wire_len)
	message := []u8{len: message_size, @allocator: c.allocator}
	binary.write_le_u32(&message, 0, offer)
	binary.write_le_u32(&message, 4, (u32(message_size) << u32(16)) | u32(1))
	binary.write_le_u32(&message, 8, u32(string_wire_len))
	mem.memcpy(&u8(message.data) + 12, mime_type.str, isize(mime_type.len))
	wayland.send_with_fd(&u8(message.data), message_size, write_fd) or {}
	message.free()
	wl_close(write_fd)
	data := []u8{len: 4096, @allocator: c.allocator}
	data_len := 0
	for {
		poll_request := pollfd{
			fd:     read_fd
			events: i16(1) // POLLIN
		}
		if wl_poll(&poll_request, u64(1), c_wl_drop_read_timeout_ms) <= 0 {
			break
		}
		if data_len == data.len {
			bigger := []u8{len: data.len * 2, @allocator: c.allocator}
			mem.memcpy(bigger.data, data.data, isize(data_len))
			data.free()
			data = bigger
		}
		received :: int(wl_read(read_fd, &u8(data.data) + data_len, usize(data.len - data_len)))
		if received <= 0 {
			break
		}
		data_len += received
	}
	wl_close(read_fd)
	text :: string{
		str: &u8(data.data)
		len: u32(data_len)
	}.clone(c.allocator)
	data.free()
	return text
}

// surface_window returns the window slot index owning wl_surface `surface`, or `-1`.
fn (s &WaylandState) surface_window(surface u32) int {
	if int(surface) >= s.kind_by_object_id.len {
		return -1
	}
	if WaylandObjectKind(int(s.kind_by_object_id[int(surface)])) != .surface {
		return -1
	}
	return int(s.owner_slot_by_object_id[int(surface)])
}

fn (s &WaylandState) push_window_event(slot int, event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key, touch_id int) {
	if slot < 0 || slot >= s.windows.len || s.windows[slot].state != .alive {
		return
	}
	s.push_event(input.Event{
		type:   event_type
		window: (u32(s.windows[slot].generation) << u32(16)) | u32(slot + 1)
		x:      x
		y:      y
		button: button
		key:    key
		num:    touch_id
	})
}

// wl_fixed_to_f32 converts a signed 24.8 wire fixed point value to `f32`.
fn wl_fixed_to_f32(fixed u32) f32 {
	value := i64(fixed)
	if value >= i64(0x80000000) {
		value -= i64(0x100000000)
	}
	return f32(value) / 256.0
}

fn wl_is_interface(args &u8, string_offset int, string_wire_len int, name string) bool {
	if string_wire_len - 1 != int(name.len) {
		return false
	}
	return mem.memcmp(args + string_offset, name.str, isize(name.len)) == 0
}

// wl_has_toplevel_state returns `true` if the `states` array of `xdg_toplevel.configure` arguments `args` has `state`.
fn wl_has_toplevel_state(args &u8, args_len int, state u32) bool {
	if args_len < 12 {
		return false
	}
	states_len :: int(binary.read_le_u32_ptr(args, 8))
	for offset := 12; offset + 4 <= args_len && offset + 4 <= 12 + states_len; offset += 4 {
		if binary.read_le_u32_ptr(args, offset) == state {
			return true
		}
	}
	return false
}

// wl_padded_len returns the wire length of a string argument of `wire_len` bytes, padded to 4 bytes.
fn wl_padded_len(wire_len int) int {
	return ((wire_len + 3) / 4) * 4
}

fn wl_min_u32(first u32, second u32) u32 {
	if first < second {
		return first
	}
	return second
}
