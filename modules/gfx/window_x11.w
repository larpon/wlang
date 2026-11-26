// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os
$import os.input
$import encoding.binary

@[typedef]
struct x_sockaddr_un {
	sun_family u16
	sun_path   [108]u8
}

libc_x :: $system_library 'libc'

$c libc_x {
	#include <sys/socket.h>
	#include <sys/un.h>
	$flag .ld -lc
}

fn x_socket(domain int, type int, protocol int) int $foreign libc_x 'socket'
fn x_connect(fd int, addr &x_sockaddr_un, addrlen u32) int $foreign libc_x 'connect'
fn x_send(fd int, buf &void, len usize, flags int) isize $foreign libc_x 'send'
fn x_recv(fd int, buf &void, len usize, flags int) isize $foreign libc_x 'recv'
fn x_close(fd int) int $foreign libc_x 'close'

c_x_af_unix :: 1
c_x_sock_stream :: 1
c_x_msg_dontwait :: 0x40

// X11 core request opcodes
c_x_create_window :: u8(1)
c_x_destroy_window :: u8(4)
c_x_map_window :: u8(8)
c_x_configure_window :: u8(12)
c_x_intern_atom :: u8(16)
c_x_change_property :: u8(18)
c_x_delete_property :: u8(19)
c_x_convert_selection :: u8(24)
c_x_translate_coordinates :: u8(40)
c_x_send_event :: u8(25)
c_x_change_window_attributes :: u8(2)
c_x_get_atom_name :: u8(17)
c_x_get_property :: u8(20)
c_x_query_pointer :: u8(38)
c_x_create_gc :: u8(55)
c_x_put_image :: u8(72)
c_x_query_extension :: u8(98)

// X11 event codes
c_x_key_press :: 2
c_x_key_release :: 3
c_x_button_press :: 4
c_x_button_release :: 5
c_x_motion_notify :: 6
c_x_expose :: 12
c_x_configure_notify :: 22
c_x_property_notify :: 28
c_x_selection_notify :: 31
c_x_client_message :: 33

// X11 predefined atoms
c_x_atom_atom :: u32(4)
c_x_atom_cardinal :: u32(6)
c_x_atom_string :: u32(31)
c_x_atom_wm_name :: u32(39)
c_x_atom_wm_normal_hints :: u32(40)
c_x_atom_wm_size_hints :: u32(41)
c_x_atom_window :: u32(33)

c_x_recv_buffer_size :: 262144

// XWinSlot is one preallocated X11 window pool entry.
struct XWinSlot {
	generation          u16
	state               ResourceState
	width               int
	height              int
	image               Image
	x_window_id         u32
	graphics_context_id u32
	screen_x            int
	screen_y            int
	is_decorated        bool
	is_vsync            bool
	next_present_ns     u64 // monotonic, `0` presents at once
	is_fullscreen       bool
	is_fullscreen_stale bool // `_NET_WM_STATE` changed, `poll_event` reads it again
	windowed            Rect // position and size before a fullscreen without window manager
	should_close        bool
}

// XDragState is the XDND drag over a window, with the steps `poll_event` still has to answer.
struct XDragState {
	source               u32 // window of the drag source, `0` if there is no drag
	version              int
	slot_index           int = -1
	has_uri_list         bool
	needs_type_list      bool // the source has more than 3 types, they are in its `XdndTypeList`
	has_entered          bool // `drag_enter` is queued
	is_position_pending  bool
	is_drop_pending      bool
	is_selection_pending bool // the `text/uri-list` of a drop is requested
	is_selection_ready   bool
	selection_property   u32
	root_x               int
	root_y               int
	x                    f32
	y                    f32
	drop_time            u32
}

// XState is the per `Context` state of the pure W X11 window backend, which uses the X11 core wire protocol
// over the display socket without libX11/xcb.
struct XState {
	socket_fd                    int
	resource_id_base             u32
	resource_id_mask             u32
	next_resource_id             u32
	root_window                  u32
	root_visual                  u32
	root_depth                   u8
	root_width                   int
	root_height                  int
	displays                     []DisplayInfo
	randr_opcode                 u8 // major opcode of RandR 1.5, `0` if server does not have one
	randr_first_event            int
	net_workarea_atom            u32
	net_current_desktop_atom     u32
	are_displays_stale           bool // a display or work area change arrived, `poll_event` reads the displays again
	wm_protocols_atom            u32
	wm_delete_window_atom        u32
	net_wm_moveresize_atom       u32
	motif_wm_hints_atom          u32
	net_wm_name_atom             u32
	utf8_string_atom             u32
	net_wm_icon_atom             u32
	net_wm_state_atom            u32
	net_wm_state_fullscreen_atom u32
	net_supporting_wm_check_atom u32
	xdnd_aware_atom              u32
	xdnd_enter_atom              u32
	xdnd_position_atom           u32
	xdnd_status_atom             u32
	xdnd_leave_atom              u32
	xdnd_drop_atom               u32
	xdnd_finished_atom           u32
	xdnd_selection_atom          u32
	xdnd_type_list_atom          u32
	xdnd_action_copy_atom        u32
	uri_list_atom                u32
	drag                         XDragState
	max_request_bytes            int
	held_keys                    [256]bool // key codes of held keys, a press of a held key is an auto-repeat
	pointer_root_x               int
	pointer_root_y               int
	receive_buffer               []u8
	received_len                 int
	readback_scratch             []u8
	events                       &input.Input
	windows                      []XWinSlot
	is_dead                      bool
	dead_reason                  string
}

fn (c &Context) window_shutdown() {
	if c.window_state == nil {
		return
	}
	x11 := &XState(c.window_state)
	for i := 0; i < x11.windows.len; i++ {
		if x11.windows[i].state == .alive {
			c.x_destroy_window(x11, i)
		}
	}
	if x11.socket_fd >= 0 {
		x_close(x11.socket_fd)
	}
	x11.receive_buffer.free()
	if x11.readback_scratch.len > 0 {
		x11.readback_scratch.free()
	}
	x11.events.free()
	x11.windows.free()
	x11.displays.free()
	c.allocator.free(x11)
	c.window_state = nil
}

// x_state returns the connection state, connecting to the X server on first use.
fn (c &Context) x_state() !&XState {
	if c.window_state != nil {
		x11 := &XState(c.window_state)
		if x11.is_dead {
			return error('gfx: the X11 connection is dead: ${x11.dead_reason}'@error)
		}
		return x11
	}
	display :: os.getenv('DISPLAY', c.allocator) or {
		return error('gfx: DISPLAY is not set - no X server to connect to'@error)
	}
	display_number :: x_display_number(display)
	if display_number < 0 {
		message :: 'gfx: can not parse DISPLAY "${display}"'@error
		c.allocator.free(display.str)
		return error(message)
	}
	c.allocator.free(display.str)
	socket_fd :: x_socket(c_x_af_unix, c_x_sock_stream, 0)
	if socket_fd < 0 {
		return error('gfx: can not create a unix socket for the X connection'@error)
	}
	socket_path :: '/tmp/.X11-unix/X${display_number}'@temp
	socket_address := x_sockaddr_un{
		sun_family: u16(c_x_af_unix)
	}
	mem.memcpy(&socket_address.sun_path[0], socket_path.str, isize(socket_path.len))
	socket_address_len :: u32(2 + 108)
	if x_connect(socket_fd, &socket_address, socket_address_len) != 0 {
		x_close(socket_fd)
		return error('gfx: can not connect to the X server at ${socket_path}'@error)
	}
	x11 := &XState{
		socket_fd:        socket_fd
		next_resource_id: u32(0)
		receive_buffer:   []u8{len: c_x_recv_buffer_size, @allocator: c.allocator}
		events:           input.new(event_queue_size: c_event_queue_capacity, allocator: c.allocator)!
		windows:          []XWinSlot{len: c_max_windows, @allocator: c.allocator}
		displays:         []DisplayInfo{@allocator: c.allocator}
		@allocator:       c.allocator
	}
	c.window_state = x11
	c.x_handshake(x11, display_number)!
	x11.wm_protocols_atom = c.x_intern_atom(x11, 'WM_PROTOCOLS')!
	x11.wm_delete_window_atom = c.x_intern_atom(x11, 'WM_DELETE_WINDOW')!
	x11.motif_wm_hints_atom = c.x_intern_atom(x11, '_MOTIF_WM_HINTS')!
	x11.net_wm_moveresize_atom = c.x_intern_atom(x11, '_NET_WM_MOVERESIZE')!
	x11.net_workarea_atom = c.x_intern_atom(x11, '_NET_WORKAREA')!
	x11.net_current_desktop_atom = c.x_intern_atom(x11, '_NET_CURRENT_DESKTOP')!
	x11.net_wm_name_atom = c.x_intern_atom(x11, '_NET_WM_NAME')!
	x11.utf8_string_atom = c.x_intern_atom(x11, 'UTF8_STRING')!
	x11.net_wm_icon_atom = c.x_intern_atom(x11, '_NET_WM_ICON')!
	x11.net_wm_state_atom = c.x_intern_atom(x11, '_NET_WM_STATE')!
	x11.net_wm_state_fullscreen_atom = c.x_intern_atom(x11, '_NET_WM_STATE_FULLSCREEN')!
	x11.net_supporting_wm_check_atom = c.x_intern_atom(x11, '_NET_SUPPORTING_WM_CHECK')!
	x11.xdnd_aware_atom = c.x_intern_atom(x11, 'XdndAware')!
	x11.xdnd_enter_atom = c.x_intern_atom(x11, 'XdndEnter')!
	x11.xdnd_position_atom = c.x_intern_atom(x11, 'XdndPosition')!
	x11.xdnd_status_atom = c.x_intern_atom(x11, 'XdndStatus')!
	x11.xdnd_leave_atom = c.x_intern_atom(x11, 'XdndLeave')!
	x11.xdnd_drop_atom = c.x_intern_atom(x11, 'XdndDrop')!
	x11.xdnd_finished_atom = c.x_intern_atom(x11, 'XdndFinished')!
	x11.xdnd_selection_atom = c.x_intern_atom(x11, 'XdndSelection')!
	x11.xdnd_type_list_atom = c.x_intern_atom(x11, 'XdndTypeList')!
	x11.xdnd_action_copy_atom = c.x_intern_atom(x11, 'XdndActionCopy')!
	x11.uri_list_atom = c.x_intern_atom(x11, 'text/uri-list')!
	x11.drag.slot_index = -1
	// without detectable auto-repeat a held key repeats as release and press pairs
	c.x_enable_detectable_repeat(x11) or {}
	c.x_watch_displays(x11)
	x11.displays.free()
	x11.displays = c.x_read_displays(x11)
	return x11
}

// x_display_number returns the display number of a `:N` or `host:N.S` DISPLAY, or `-1`.
fn x_display_number(display string) int {
	colon_index := -1
	for i := 0; i < int(display.len); i++ {
		if display[i] == `:` {
			colon_index = i
		}
	}
	if colon_index < 0 {
		return -1
	}
	number := 0
	has_digit := false
	for i := colon_index + 1; i < int(display.len); i++ {
		ch :: display[i]
		if ch == `.` {
			break
		}
		if ch < `0` || ch > `9` {
			return -1
		}
		number = (number * 10) + (int(ch) - int(`0`))
		has_digit = true
	}
	if !has_digit {
		return -1
	}
	return number
}

// x_auth_cookie returns MIT-MAGIC-COOKIE-1 of `display_number` from `$XAUTHORITY` or `$HOME/.Xauthority`, or an
// empty array. Only display numbers are compared, an entry without one matches all displays.
fn x_auth_cookie(display_number int, allocator mem.Allocator) []u8 {
	path := ''
	if os.issetenv('XAUTHORITY') {
		path = os.getenv('XAUTHORITY', allocator) or { return []u8{} }
	} else {
		home :: os.home_dir(allocator)
		if home.len == 0 {
			return []u8{}
		}
		path = '${home}/.Xauthority'@(allocator)
		allocator.free(home.str)
	}
	if path.len == 0 {
		allocator.free(path.str)
		return []u8{}
	}
	data :: os.read_file(path, allocator) or {
		allocator.free(path.str)
		return []u8{}
	}
	allocator.free(path.str)
	cookie :: x_auth_parse(data, display_number, allocator)
	allocator.free(data.str)
	return cookie
}

// x_auth_parse returns MIT-MAGIC-COOKIE-1 of `display_number` in Xauthority bytes `data`. All entries are
// `family u16` and four fields with big endian u16 lengths: address, display number, name and data.
fn x_auth_parse(data string, display_number int, allocator mem.Allocator) []u8 {
	wanted_number :: '${display_number}'@(allocator)
	cookie_name :: 'MIT-MAGIC-COOKIE-1'
	cookie := []u8{}
	data_end :: int(data.len)
	offset := 0
	for offset + 2 <= data_end && cookie.len == 0 {
		family_len :: 2
		offset += family_len
		if offset + 2 > data_end {
			break
		}
		address_len :: int(binary.read_be_u16_ptr(data.str, offset))
		offset += 2 + address_len
		if offset + 2 > data_end {
			break
		}
		number_len :: int(binary.read_be_u16_ptr(data.str, offset))
		offset += 2
		number_offset :: offset
		offset += number_len
		if offset + 2 > data_end {
			break
		}
		name_len :: int(binary.read_be_u16_ptr(data.str, offset))
		offset += 2
		name_offset :: offset
		offset += name_len
		if offset + 2 > data_end {
			break
		}
		cookie_len :: int(binary.read_be_u16_ptr(data.str, offset))
		offset += 2
		cookie_offset :: offset
		offset += cookie_len
		if offset > data_end {
			break
		}
		if name_len != int(cookie_name.len) || !x_is_bytes_equal(data.str + name_offset, cookie_name.str, name_len) {
			continue
		}
		if number_len != 0
			&& (number_len != int(wanted_number.len) || !x_is_bytes_equal(data.str + number_offset, wanted_number.str, number_len)) {
			continue
		}
		cookie = []u8{len: cookie_len, @allocator: allocator}
		mem.memcpy(cookie.data, data.str + cookie_offset, isize(cookie_len))
	}
	allocator.free(wanted_number.str)
	return cookie
}

fn x_is_bytes_equal(left &u8, right &u8, count int) bool {
	for i := 0; i < count; i++ {
		if left[i] != right[i] {
			return false
		}
	}
	return true
}

// x_handshake sets up the X11 connection and reads the server reply. A desktop X server refuses connections
// without cookie, so Xauthority MIT-MAGIC-COOKIE-1 of the display is sent if there is one.
fn (c &Context) x_handshake(x11 &XState, display_number int) ! {
	cookie := x_auth_cookie(display_number, c.allocator)
	cookie_name :: 'MIT-MAGIC-COOKIE-1'
	// byte order 'l', protocol 11.0, then auth name and data, padded to 4 bytes
	request := [64]u8{}
	request[0] = u8(`l`)
	binary.write_le_u16_ptr(&request[0], 2, u16(11))
	binary.write_le_u16_ptr(&request[0], 4, u16(0))
	request_len := 12
	if cookie.len > 0 && cookie.len <= 32 {
		binary.write_le_u16_ptr(&request[0], 6, u16(cookie_name.len))
		binary.write_le_u16_ptr(&request[0], 8, u16(cookie.len))
		padded_name_len :: ((int(cookie_name.len) + 3) / 4) * 4
		mem.memcpy(&request[12], cookie_name.str, isize(cookie_name.len))
		mem.memcpy(&request[12 + padded_name_len], cookie.data, isize(cookie.len))
		request_len = 12 + padded_name_len + (((cookie.len + 3) / 4) * 4)
	}
	if cookie.len > 0 {
		cookie.free()
	}
	x_send_raw(x11, &request[0], request_len)
	reply_prefix_len :: 8
	if !x_read_at_least(x11, reply_prefix_len) {
		return error('gfx: the X server closed the connection during setup'@error)
	}
	reply :: &u8(x11.receive_buffer.data)
	status :: reply[0]
	additional_words :: int(binary.read_le_u16_ptr(reply, 6))
	reply_len :: reply_prefix_len + (additional_words * 4)
	if status != u8(1) {
		// failed(0)/authenticate(2) carry a reason text after the prefix
		reason_len := int(reply[1])
		reason := ''
		if reason_len > 0 && x_read_at_least(x11, reply_len) {
			reason_text :: reply + reply_prefix_len
			for reason_len > 0 && (reason_text[reason_len - 1] == u8(10) || reason_text[reason_len - 1] == u8(13)) {
				reason_len--
			}
			reason = string{
				str: reason_text
				len: u32(reason_len)
			}
		}
		return error('gfx: the X server refused the connection (code ${status}): ${reason}'@error)
	}
	if !x_read_at_least(x11, reply_len) {
		return error('gfx: short X setup reply'@error)
	}
	x11.resource_id_base = binary.read_le_u32_ptr(reply, 12)
	x11.resource_id_mask = binary.read_le_u32_ptr(reply, 16)
	x11.max_request_bytes = int(binary.read_le_u16_ptr(reply, 26)) * 4
	vendor_len :: int(binary.read_le_u16_ptr(reply, 24))
	pixmap_format_count :: int(reply[29])
	// the first screen follows the 40 byte header, the padded vendor and the 8 byte pixmap formats
	screen_offset :: 40 + (((vendor_len + 3) / 4) * 4) + (pixmap_format_count * 8)
	x11.root_window = binary.read_le_u32_ptr(reply, screen_offset)
	x11.root_visual = binary.read_le_u32_ptr(reply, screen_offset + 32)
	x11.root_width = int(binary.read_le_u16_ptr(reply, screen_offset + 20))
	x11.root_height = int(binary.read_le_u16_ptr(reply, screen_offset + 22))
	x11.root_depth = reply[screen_offset + 38]
	x_consume_bytes(x11, reply_len)
}

fn x_new_resource_id(x11 &XState) u32 {
	id :: x11.resource_id_base | (x11.next_resource_id & x11.resource_id_mask)
	x11.next_resource_id++
	return id
}

fn x_window_handle(x11 &XState, slot_index int) Window {
	return Window{
		id: (u32(x11.windows[slot_index].generation) << u32(16)) | u32(slot_index + 1)
	}
}

// make_window opens an X11 window of `desc.width` x `desc.height`.
pub fn (c &Context) make_window(desc WindowDesc) !Window {
	if !c.valid {
		return error('gfx: make_window called on an invalid context'@error)
	}
	if desc.width <= 0 || desc.height <= 0 {
		return error('gfx: make_window needs positive dimensions, got ${desc.width}x${desc.height}'@error)
	}
	check_window_icons(desc.icons)!
	x11 := c.x_state()!
	for i := 0; i < x11.windows.len; i++ {
		if x11.windows[i].state == .free {
			c.x_open_window(x11, i, desc) or {
				c.x_destroy_window(x11, i)
				return err
			}
			x11.windows[i].state = .alive
			if x11.windows[i].generation == u16(0) {
				x11.windows[i].generation = u16(1)
			}
			return x_window_handle(x11, i)
		}
	}
	return error('gfx: window pool exhausted (${x11.windows.len} slots, tweak with `-d gfx_max_windows=N`)'@error)
}

fn (c &Context) x_open_window(x11 &XState, slot_index int, desc WindowDesc) ! {
	window := &x11.windows[slot_index]
	image :: c.make_image(width: desc.width, height: desc.height, sample_count: desc.sample_count)!
	window.width = desc.width
	window.height = desc.height
	window.image = image
	window.is_decorated = desc.is_decorated
	window.is_vsync = desc.is_vsync
	window.next_present_ns = u64(0)
	window.should_close = false
	window.is_fullscreen = false
	window.is_fullscreen_stale = false
	x_window_id :: x_new_resource_id(x11)
	window.x_window_id = x_window_id
	place_bounds :: c.window_place_bounds(desc)
	window.screen_x = window_place_coord(desc.x, place_bounds.x, place_bounds.w, desc.width)
	window.screen_y = window_place_coord(desc.y, place_bounds.y, place_bounds.h, desc.height)
	event_mask :: c_x_exposure_mask | c_x_key_press_mask | c_x_key_release_mask | c_x_button_press_mask | c_x_button_release_mask | c_x_pointer_motion_mask | c_x_structure_notify_mask | c_x_property_change_mask
	// CreateWindow with a single CWEventMask value
	request := [36]u8{}
	request[0] = c_x_create_window
	request[1] = x11.root_depth
	binary.write_le_u16_ptr(&request[0], 2, u16(8 + 1)) // length in 4 byte words, 8 fixed and 1 value
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, x11.root_window)
	binary.write_le_u16_ptr(&request[0], 12, u16(window.screen_x))
	binary.write_le_u16_ptr(&request[0], 14, u16(window.screen_y))
	binary.write_le_u16_ptr(&request[0], 16, u16(desc.width))
	binary.write_le_u16_ptr(&request[0], 18, u16(desc.height))
	binary.write_le_u16_ptr(&request[0], 20, u16(0)) // border width
	binary.write_le_u16_ptr(&request[0], 22, u16(1)) // class InputOutput
	binary.write_le_u32_ptr(&request[0], 24, x11.root_visual)
	binary.write_le_u32_ptr(&request[0], 28, u32(0x00000800)) // value mask CWEventMask
	binary.write_le_u32_ptr(&request[0], 32, event_mask)
	x_send_raw(x11, &request[0], 36)
	x_set_title(x11, x_window_id, if desc.title.len > 0 { desc.title } else { 'W gfx' })
	x_set_wm_protocols(x11, x_window_id)
	// XDND version 5
	xdnd_version := u32(5)
	x_change_property(x11, x_window_id, x11.xdnd_aware_atom, c_x_atom_atom, 32, &u8(&xdnd_version), 1)
	if desc.icons.len > 0 {
		c.x_set_icon(x11, x_window_id, desc.icons)
	}
	// a window manager reads the state of a window on map
	has_window_manager :: c.x_has_window_manager(x11)
	if desc.is_fullscreen && has_window_manager {
		x_change_property(x11, x_window_id, x11.net_wm_state_atom, c_x_atom_atom, 32, &u8(&x11.net_wm_state_fullscreen_atom), 1)
		window.is_fullscreen = true
	}
	// without position hint window managers place windows themselves
	if desc.x != c_window_pos_auto || desc.y != c_window_pos_auto {
		x_set_position_hint(x11, x_window_id, window.screen_x, window.screen_y)
	}
	// hint for borderless windows only
	if !desc.is_decorated {
		x_set_motif_decorations(x11, x_window_id, false)
	}
	graphics_context_id :: x_new_resource_id(x11)
	window.graphics_context_id = graphics_context_id
	x_create_gc(x11, graphics_context_id, x_window_id)
	map_request := [8]u8{}
	map_request[0] = c_x_map_window
	binary.write_le_u16_ptr(&map_request[0], 2, u16(2))
	binary.write_le_u32_ptr(&map_request[0], 4, x_window_id)
	x_send_raw(x11, &map_request[0], 8)
	if desc.is_fullscreen && !has_window_manager {
		c.x_cover_display(x11, slot_index, true)!
	}
	c.x_flush_reads(x11)
}

fn (c &Context) x_destroy_window(x11 &XState, slot_index int) {
	window := &x11.windows[slot_index]
	if window.image.id != u32(0) {
		c.destroy_image(window.image)
		window.image = Image{
			id: u32(0)
		}
	}
	if x11.drag.slot_index == slot_index {
		x11.drag = XDragState{
			slot_index: -1
		}
	}
	if window.x_window_id != u32(0) {
		request := [8]u8{}
		request[0] = c_x_destroy_window
		binary.write_le_u16_ptr(&request[0], 2, u16(2))
		binary.write_le_u32_ptr(&request[0], 4, window.x_window_id)
		x_send_raw(x11, &request[0], 8)
		window.x_window_id = u32(0)
	}
	window.state = .free
	window.generation++
	if window.generation == u16(0) {
		window.generation = u16(1)
	}
}

// close_window destroys `window` and its slot. Stale handles are ignored.
pub fn (c &Context) close_window(window Window) {
	x11 := &XState(c.window_state)
	if x11 == nil {
		return
	}
	slot_index :: c.window_index(window) or { return }
	c.x_destroy_window(x11, slot_index)
	x11.events.drop_window(window.id)
}

fn (c &Context) window_index(window Window) !int {
	if c.window_state == nil {
		return error('gfx: no window system connection'@error)
	}
	x11 :: &XState(c.window_state)
	slot_index :: int(window.id & u32(0xffff)) - 1
	generation :: u16(window.id >> u32(16))
	if slot_index < 0 || slot_index >= x11.windows.len {
		return error('gfx: invalid window handle'@error)
	}
	if x11.windows[slot_index].state != .alive || x11.windows[slot_index].generation != generation {
		return error('gfx: stale window handle'@error)
	}
	return slot_index
}

fn (c &Context) x_window(window Window) !&XWinSlot {
	slot_index :: c.window_index(window)!
	x11 := &XState(c.window_state)
	return &x11.windows[slot_index]
}

// window_image returns the render target of `window`.
pub fn (c &Context) window_image(window Window) !Image {
	slot :: c.x_window(window)!
	return slot.image
}

// start_window_move asks the window manager for an interactive move of `window` through `_NET_WM_MOVERESIZE`.
// Nothing happens without a window manager, `set_window_pos` moves windows directly on X11.
pub fn (c &Context) start_window_move(window Window) ! {
	slot :: c.x_window(window)!
	c.x_moveresize(&XState(c.window_state), slot.x_window_id, c_x_net_wm_moveresize_move)
}

// start_window_resize hands the window manager an interactive resize of `window`
// pulling `edge`, the drag a window border would start.
pub fn (c &Context) start_window_resize(window Window, edge ResizeEdge) ! {
	slot :: c.x_window(window)!
	c.x_moveresize(&XState(c.window_state), slot.x_window_id, x_moveresize_direction(edge))
}

// set_window_decorated asks the window manager through `_MOTIF_WM_HINTS` to draw the frame of `window` if `is_decorated`.
// Window managers read the hint on map, so a later change may only apply to the next map.
pub fn (c &Context) set_window_decorated(window Window, is_decorated bool) ! {
	slot := c.x_window(window)!
	x11 := &XState(c.window_state)
	x_set_motif_decorations(x11, slot.x_window_id, is_decorated)
	slot.is_decorated = is_decorated
	c.x_flush_reads(x11)
}

// is_window_decorated returns `true` if `window` asked for a window manager frame.
pub fn (c &Context) is_window_decorated(window Window) bool {
	slot :: c.x_window(window) or { return false }
	return slot.is_decorated
}

// set_window_pos moves `window` to (`x`, `y`) on the screen, in pixels from the top
// left of the root window. A window manager may adjust or ignore the position.
pub fn (c &Context) set_window_pos(window Window, x int, y int) ! {
	slot := c.x_window(window)!
	x11 := &XState(c.window_state)
	x_move_window(x11, slot.x_window_id, x, y)
	slot.screen_x = x
	slot.screen_y = y
	c.x_flush_reads(x11)
}

// window_x returns the last known screen x position of `window`, or `0` for a stale handle.
pub fn (c &Context) window_x(window Window) int {
	slot :: c.x_window(window) or { return 0 }
	return slot.screen_x
}

// window_y returns the last known screen y position of `window`, or `0` for a stale handle.
pub fn (c &Context) window_y(window Window) int {
	slot :: c.x_window(window) or { return 0 }
	return slot.screen_y
}

// display_infos returns the displays, the RandR monitors. `poll_event` reads them again after a change.
fn (c &Context) display_infos() []DisplayInfo {
	x11 :: c.x_state() or { return []DisplayInfo{} }
	return x11.displays
}

// pointer_display returns the display the pointer is on, or 0 `Display`.
pub fn (c &Context) pointer_display() Display {
	x11 := c.x_state() or { return Display{} }
	request := [8]u8{}
	request[0] = c_x_query_pointer
	binary.write_le_u16_ptr(&request[0], 2, u16(2))
	binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
	x_send_raw(x11, &request[0], 8)
	reply_len :: c.x_read_reply(x11, 'QueryPointer') or { return Display{} }
	reply :: &u8(x11.receive_buffer.data)
	pointer_x :: x_read_le_i16(reply, 16)
	pointer_y :: x_read_le_i16(reply, 18)
	x_consume_bytes(x11, reply_len)
	return c.display_at(pointer_x, pointer_y)
}

// window_display returns the display containing the center of `window`, or 0 `Display`.
pub fn (c &Context) window_display(window Window) Display {
	slot :: c.x_window(window) or { return Display{} }
	return c.display_at(slot.screen_x + (slot.width / 2), slot.screen_y + (slot.height / 2))
}

// set_vsync turns frame pacing of `window` on or off. X11 core protocol has no retrace signal, so `present`
// paces to a fixed `c_x_frame_hz` interval, tweak it with `-d gfx_vsync_hz=N`.
pub fn (c &Context) set_vsync(window Window, is_vsync bool) ! {
	slot := c.x_window(window)!
	slot.is_vsync = is_vsync
	slot.next_present_ns = u64(0)
}

// is_vsync returns `true` if `window` paces `present` to the frame interval, or `false` for a stale handle.
pub fn (c &Context) is_vsync(window Window) bool {
	slot :: c.x_window(window) or { return false }
	return slot.is_vsync
}

// set_window_title sets the title of `window`, `_NET_WM_NAME` and `WM_NAME`.
pub fn (c &Context) set_window_title(window Window, title string) ! {
	slot :: c.x_window(window)!
	x11 := &XState(c.window_state)
	x_set_title(x11, slot.x_window_id, title)
	c.x_flush_reads(x11)
}

// set_window_icon sets `_NET_WM_ICON` of `window` to the sizes in `icons`, an empty `icons` removes it.
pub fn (c &Context) set_window_icon(window Window, icons []WindowIcon) ! {
	slot :: c.x_window(window)!
	check_window_icons(icons)!
	x11 := &XState(c.window_state)
	c.x_set_icon(x11, slot.x_window_id, icons)
	c.x_flush_reads(x11)
}

// set_window_fullscreen asks the window manager through `_NET_WM_STATE` to show `window` fullscreen if `is_fullscreen`,
// or to restore it. Without a window manager the window covers its display itself. A `resize` event follows.
pub fn (c &Context) set_window_fullscreen(window Window, is_fullscreen bool) ! {
	slot_index :: c.window_index(window)!
	x11 := &XState(c.window_state)
	slot := &x11.windows[slot_index]
	if !c.x_has_window_manager(x11) {
		c.x_cover_display(x11, slot_index, is_fullscreen)!
		c.x_flush_reads(x11)
		return
	}
	// `_NET_WM_STATE` client message of action remove (0) or add (1), the first property and source application (1)
	action :: if is_fullscreen { u32(1) } else { u32(0) }
	x_send_client_message(x11, x11.root_window, c_x_substructure_notify_mask | c_x_substructure_redirect_mask, slot.x_window_id, x11.net_wm_state_atom, [5]u32{action, x11.net_wm_state_fullscreen_atom, 0, 1, 0})
	slot.is_fullscreen = is_fullscreen
	c.x_flush_reads(x11)
}

// is_window_fullscreen returns `true` if `window` is fullscreen.
pub fn (c &Context) is_window_fullscreen(window Window) bool {
	slot :: c.x_window(window) or { return false }
	return slot.is_fullscreen
}

// window_events returns the event queue of `window`.
fn (c &Context) window_events(window Window) !&input.Input {
	c.window_index(window)!
	return (&XState(c.window_state)).events
}

// window_should_close returns `true` after the user asked `window` to close.
pub fn (c &Context) window_should_close(window Window) bool {
	slot :: c.x_window(window) or { return true }
	return slot.should_close
}

// window_width returns the current width of `window` in pixels.
pub fn (c &Context) window_width(window Window) int {
	slot :: c.x_window(window) or { return 0 }
	return slot.width
}

// window_height returns the current height of `window` in pixels.
pub fn (c &Context) window_height(window Window) int {
	slot :: c.x_window(window) or { return 0 }
	return slot.height
}

$load './window_x11_io.w'
