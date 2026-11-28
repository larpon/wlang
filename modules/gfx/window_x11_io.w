// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os.input
$import time
$import encoding.binary

// X11 SETofEVENT mask bits
c_x_key_press_mask :: u32(0x00000001)
c_x_key_release_mask :: u32(0x00000002)
c_x_button_press_mask :: u32(0x00000004)
c_x_button_release_mask :: u32(0x00000008)
c_x_pointer_motion_mask :: u32(0x00000040)
c_x_exposure_mask :: u32(0x00008000)
c_x_structure_notify_mask :: u32(0x00020000)
c_x_property_change_mask :: u32(0x00400000)
c_x_substructure_notify_mask :: u32(0x00080000)
c_x_substructure_redirect_mask :: u32(0x00100000)

c_x_prop_mode_replace :: u8(0)
c_x_prop_mode_append :: u8(2)
c_x_selection_chunk_words :: 16384 // 4 byte words per GetProperty of dropped data
c_x_xkb_use_extension :: u8(0)
c_x_xkb_per_client_flags :: u8(21)
c_x_xkb_detectable_auto_repeat :: u32(1)
// RandR minor opcodes
c_x_randr_query_version :: u8(0)
c_x_randr_select_input :: u8(4)
c_x_randr_get_monitors :: u8(42)
c_x_event_size :: 32
c_x_net_wm_moveresize_move :: 8

// x_send_raw writes `size` bytes of `bytes` to the server, marking the connection dead on failure.
fn x_send_raw(x11 &XState, bytes &u8, size int) {
	if x11.is_dead {
		return
	}
	sent := 0
	for sent < size {
		sent_now :: int(x_send(x11.socket_fd, bytes + sent, usize(size - sent), 0))
		if sent_now <= 0 {
			x11.is_dead = true
			x11.dead_reason = 'send failed'
			return
		}
		sent += sent_now
	}
}

// x_read_at_least reads until the receive buffer contains at least `min_len` bytes, or returns `false`.
fn x_read_at_least(x11 &XState, min_len int) bool {
	for x11.received_len < min_len {
		if x11.received_len >= x11.receive_buffer.len {
			return false
		}
		received :: int(x_recv(x11.socket_fd, &u8(x11.receive_buffer.data) + x11.received_len, usize(x11.receive_buffer.len - x11.received_len), 0))
		if received <= 0 {
			return false
		}
		x11.received_len += received
	}
	return true
}

fn x_consume_bytes(x11 &XState, count int) {
	if count >= x11.received_len {
		x11.received_len = 0
		return
	}
	mem.memmove(x11.receive_buffer.data, &u8(x11.receive_buffer.data) + count, isize(x11.received_len - count))
	x11.received_len -= count
}

fn (c &Context) x_intern_atom(x11 &XState, name string) !u32 {
	name_len :: int(name.len)
	request_len :: 8 + (((name_len + 3) / 4) * 4)
	request := []u8{len: request_len, @allocator: c.allocator}
	request[0] = c_x_intern_atom
	request[1] = u8(0) // only-if-exists = false
	binary.write_le_u16(&request, 2, u16(request_len / 4))
	binary.write_le_u16(&request, 4, u16(name_len))
	mem.memcpy(&u8(request.data) + 8, name.str, isize(name_len))
	x_send_raw(x11, &u8(request.data), request_len)
	request.free()
	reply_len :: c.x_read_reply(x11, 'InternAtom')!
	atom :: binary.read_le_u32_ptr(&u8(x11.receive_buffer.data), 8)
	x_consume_bytes(x11, reply_len)
	return atom
}

// x_read_reply reads the receive buffer and returns the byte length of the reply of last/most recent request.
fn (c &Context) x_read_reply(x11 &XState, request_name string) !int {
	for {
		if !x_read_at_least(x11, c_x_event_size) {
			return error('gfx: X server closed while waiting for the ${request_name} reply'@error)
		}
		reply :: &u8(x11.receive_buffer.data)
		reply_type :: reply[0]
		if reply_type == u8(1) {
			reply_len :: c_x_event_size + (int(binary.read_le_u32_ptr(reply, 4)) * 4)
			if !x_read_at_least(x11, reply_len) {
				return error('gfx: short X ${request_name} reply'@error)
			}
			return reply_len
		}
		if reply_type == u8(0) {
			error_code :: reply[1]
			x_consume_bytes(x11, c_x_event_size)
			return error('gfx: X error ${error_code} on ${request_name}'@error)
		}
		c.x_handle_event(x11, reply)
		x_consume_bytes(x11, c_x_event_size)
	}
	return 0
}

// x_watch_displays finds RandR 1.5 and selects the root window events of display and work area changes.
fn (c &Context) x_watch_displays(x11 &XState) {
	c.x_find_randr(x11) or { x11.randr_opcode = u8(0) }
	if x11.randr_opcode != u8(0) {
		// RRSelectInput of screen, crtc and output changes
		request := [12]u8{}
		request[0] = x11.randr_opcode
		request[1] = c_x_randr_select_input
		binary.write_le_u16_ptr(&request[0], 2, u16(3))
		binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
		binary.write_le_u16_ptr(&request[0], 8, u16(1 | 2 | 4))
		x_send_raw(x11, &request[0], 12)
	}
	// ChangeWindowAttributes of the root window event mask, `_NET_WORKAREA` changes arrive as PropertyNotify
	request := [16]u8{}
	request[0] = c_x_change_window_attributes
	binary.write_le_u16_ptr(&request[0], 2, u16(4))
	binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
	binary.write_le_u32_ptr(&request[0], 8, u32(0x00000800)) // value mask CWEventMask
	binary.write_le_u32_ptr(&request[0], 12, c_x_property_change_mask)
	x_send_raw(x11, &request[0], 16)
}

// x_find_randr sets `randr_opcode` and `randr_first_event` if the server has RandR 1.5.
fn (c &Context) x_find_randr(x11 &XState) ! {
	name :: 'RANDR'
	request := [16]u8{}
	request[0] = c_x_query_extension
	binary.write_le_u16_ptr(&request[0], 2, u16(4)) // 2 fixed words + padded name
	binary.write_le_u16_ptr(&request[0], 4, u16(name.len))
	mem.memcpy(&request[8], name.str, isize(name.len))
	x_send_raw(x11, &request[0], 16)
	reply_len :: c.x_read_reply(x11, 'QueryExtension')!
	reply :: &u8(x11.receive_buffer.data)
	is_present :: reply[8] != u8(0)
	opcode :: reply[9]
	first_event :: int(reply[10])
	x_consume_bytes(x11, reply_len)
	if !is_present {
		return
	}
	// RRQueryVersion(1, 5), a server answers with the version both support
	version_request := [12]u8{}
	version_request[0] = opcode
	version_request[1] = c_x_randr_query_version
	binary.write_le_u16_ptr(&version_request[0], 2, u16(3))
	binary.write_le_u32_ptr(&version_request[0], 4, u32(1))
	binary.write_le_u32_ptr(&version_request[0], 8, u32(5))
	x_send_raw(x11, &version_request[0], 12)
	version_reply_len :: c.x_read_reply(x11, 'RRQueryVersion')!
	major_version :: binary.read_le_u32_ptr(&u8(x11.receive_buffer.data), 8)
	minor_version :: binary.read_le_u32_ptr(&u8(x11.receive_buffer.data), 12)
	x_consume_bytes(x11, version_reply_len)
	if major_version > u32(1) || (major_version == u32(1) && minor_version >= u32(5)) {
		x11.randr_opcode = opcode
		x11.randr_first_event = first_event
	}
}

// x_read_displays returns the RandR monitors with the usable bounds of `_NET_WORKAREA`. Without RandR the root
// window is the only display.
fn (c &Context) x_read_displays(x11 &XState) []DisplayInfo {
	infos := []DisplayInfo{@allocator: c.allocator}
	if x11.randr_opcode != u8(0) {
		c.x_read_randr_monitors(x11, &infos) or { infos.clear() }
	}
	if infos.len == 0 {
		infos << DisplayInfo{
			display:      Display{
				id: u32(1)
			}
			bounds:       Rect{
				w: x11.root_width
				h: x11.root_height
			}
			pixel_width:  x11.root_width
			pixel_height: x11.root_height
			is_primary:   true
		}
	}
	workarea :: c.x_read_workarea(x11) or { Rect{} }
	for i := 0; i < infos.len; i++ {
		usable_bounds :: rect_intersection(infos[i].bounds, workarea)
		infos[i].usable_bounds = if usable_bounds.w > 0 && usable_bounds.h > 0 { usable_bounds } else { infos[i].bounds }
	}
	return infos
}

// x_update_displays reads the displays again and queues the events of their changes.
fn (c &Context) x_update_displays(x11 &XState) {
	x11.are_displays_stale = false
	infos :: c.x_read_displays(x11)
	queue_display_events(x11.events, x11.displays, infos)
	x11.displays.free()
	x11.displays = infos
}

// x_read_randr_monitors appends the active monitors of `RRGetMonitors` to `infos`. The id of a display is the
// atom of its name.
fn (c &Context) x_read_randr_monitors(x11 &XState, infos &[]DisplayInfo) ! {
	request := [12]u8{}
	request[0] = x11.randr_opcode
	request[1] = c_x_randr_get_monitors
	binary.write_le_u16_ptr(&request[0], 2, u16(3))
	binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
	request[8] = u8(1) // get-active
	x_send_raw(x11, &request[0], 12)
	reply_len :: c.x_read_reply(x11, 'RRGetMonitors')!
	reply :: &u8(x11.receive_buffer.data)
	monitor_count :: int(binary.read_le_u32_ptr(reply, 12))
	// MONITORINFO is name, primary, automatic, output count, x, y, width, height, mm sizes and the outputs
	offset := c_x_event_size
	for i := 0; i < monitor_count && offset + 24 <= reply_len; i++ {
		width :: int(binary.read_le_u16_ptr(reply, offset + 12))
		height :: int(binary.read_le_u16_ptr(reply, offset + 14))
		infos << DisplayInfo{
			display:      Display{
				id: binary.read_le_u32_ptr(reply, offset)
			}
			bounds:       Rect{
				x: x_read_le_i16(reply, offset + 8)
				y: x_read_le_i16(reply, offset + 10)
				w: width
				h: height
			}
			pixel_width:  width
			pixel_height: height
			is_primary:   reply[offset + 4] != u8(0)
		}
		offset += 24 + (int(binary.read_le_u16_ptr(reply, offset + 6)) * 4)
	}
	x_consume_bytes(x11, reply_len)
	for i := 0; i < infos.len; i++ {
		c.x_read_atom_name(x11, &infos[i])!
	}
}

// x_read_atom_name sets the name of `info` to the name of the atom of its id.
fn (c &Context) x_read_atom_name(x11 &XState, info &DisplayInfo) ! {
	request := [8]u8{}
	request[0] = c_x_get_atom_name
	binary.write_le_u16_ptr(&request[0], 2, u16(2))
	binary.write_le_u32_ptr(&request[0], 4, info.display.id)
	x_send_raw(x11, &request[0], 8)
	reply_len :: c.x_read_reply(x11, 'GetAtomName')!
	reply :: &u8(x11.receive_buffer.data)
	name_len :: int(binary.read_le_u16_ptr(reply, 8))
	if c_x_event_size + name_len <= reply_len {
		info.set_name(reply + c_x_event_size, name_len)
	}
	x_consume_bytes(x11, reply_len)
}

// x_read_workarea returns the `_NET_WORKAREA` of the current desktop, or an empty `Rect` without a window manager.
fn (c &Context) x_read_workarea(x11 &XState) !Rect {
	desktop := 0
	desktop_reply_len :: c.x_get_cardinal_property(x11, x11.net_current_desktop_atom, 0, 1)!
	desktop_reply :: &u8(x11.receive_buffer.data)
	if x_property_value_count(desktop_reply) >= 1 {
		desktop = int(binary.read_le_u32_ptr(desktop_reply, c_x_event_size))
	}
	x_consume_bytes(x11, desktop_reply_len)
	// `_NET_WORKAREA` is x, y, width and height of each desktop
	reply_len :: c.x_get_cardinal_property(x11, x11.net_workarea_atom, desktop * 4, 4)!
	reply :: &u8(x11.receive_buffer.data)
	workarea := Rect{}
	if x_property_value_count(reply) >= 4 {
		workarea = Rect{
			x: int(i32(binary.read_le_u32_ptr(reply, c_x_event_size)))
			y: int(i32(binary.read_le_u32_ptr(reply, c_x_event_size + 4)))
			w: int(binary.read_le_u32_ptr(reply, c_x_event_size + 8))
			h: int(binary.read_le_u32_ptr(reply, c_x_event_size + 12))
		}
	}
	x_consume_bytes(x11, reply_len)
	return workarea
}

// x_get_cardinal_property requests `length` CARDINALs from `offset` of root window property `property` and
// returns the byte length of the reply, read to the start of the receive buffer.
fn (c &Context) x_get_cardinal_property(x11 &XState, property u32, offset int, length int) !int {
	return c.x_get_property(x11, x11.root_window, property, c_x_atom_cardinal, offset, length)
}

// x_get_property requests `length` 4 byte words from word `offset` of property `property` of type `type` (`0` for
// all types) of `x_window_id` and returns the byte length of the reply, read to the start of the receive buffer.
fn (c &Context) x_get_property(x11 &XState, x_window_id u32, property u32, type u32, offset int, length int) !int {
	request := [24]u8{}
	request[0] = c_x_get_property
	request[1] = u8(0) // delete = false
	binary.write_le_u16_ptr(&request[0], 2, u16(6))
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, property)
	binary.write_le_u32_ptr(&request[0], 12, type)
	binary.write_le_u32_ptr(&request[0], 16, u32(offset))
	binary.write_le_u32_ptr(&request[0], 20, u32(length))
	x_send_raw(x11, &request[0], 24)
	return c.x_read_reply(x11, 'GetProperty')
}

// x_change_property sets property `property` of `x_window_id` to `unit_count` values of `format` bits at `data`.
// Values beyond the max request length are appended by more requests.
fn x_change_property(x11 &XState, x_window_id u32, property u32, type u32, format int, data &u8, unit_count int) {
	unit_bytes :: format / 8
	max_request_bytes :: if x11.max_request_bytes > 24 { x11.max_request_bytes } else { 16384 }
	chunk_units :: (((max_request_bytes - 24) / unit_bytes) / 4) * 4
	sent_units := 0
	for {
		units := unit_count - sent_units
		if units > chunk_units {
			units = chunk_units
		}
		data_len :: units * unit_bytes
		padded_data_len :: ((data_len + 3) / 4) * 4
		header := [24]u8{}
		header[0] = c_x_change_property
		header[1] = if sent_units == 0 { c_x_prop_mode_replace } else { c_x_prop_mode_append }
		binary.write_le_u16_ptr(&header[0], 2, u16((24 + padded_data_len) / 4))
		binary.write_le_u32_ptr(&header[0], 4, x_window_id)
		binary.write_le_u32_ptr(&header[0], 8, property)
		binary.write_le_u32_ptr(&header[0], 12, type)
		header[16] = u8(format)
		binary.write_le_u32_ptr(&header[0], 20, u32(units))
		x_send_raw(x11, &header[0], 24)
		x_send_raw(x11, data + (sent_units * unit_bytes), data_len)
		if padded_data_len > data_len {
			padding := [4]u8{}
			x_send_raw(x11, &padding[0], padded_data_len - data_len)
		}
		sent_units += units
		if sent_units >= unit_count {
			break
		}
	}
}

fn x_delete_property(x11 &XState, x_window_id u32, property u32) {
	request := [12]u8{}
	request[0] = c_x_delete_property
	binary.write_le_u16_ptr(&request[0], 2, u16(3))
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, property)
	x_send_raw(x11, &request[0], 12)
}

// x_send_client_message sends a 32 bit format ClientMessage of `type` about `x_window_id` with `data` to window
// `destination`, to the clients selecting `event_mask` on it (`0` for its owner).
fn x_send_client_message(x11 &XState, destination u32, event_mask u32, x_window_id u32, type u32, data [5]u32) {
	request := [44]u8{}
	request[0] = c_x_send_event
	request[1] = u8(0) // propagate = false
	binary.write_le_u16_ptr(&request[0], 2, u16(11))
	binary.write_le_u32_ptr(&request[0], 4, destination)
	binary.write_le_u32_ptr(&request[0], 8, event_mask)
	request[12] = u8(c_x_client_message)
	request[13] = u8(32) // format
	binary.write_le_u32_ptr(&request[0], 16, x_window_id)
	binary.write_le_u32_ptr(&request[0], 20, type)
	for i := 0; i < 5; i++ {
		binary.write_le_u32_ptr(&request[0], 24 + (i * 4), data[i])
	}
	x_send_raw(x11, &request[0], 44)
}

// x_has_window_manager returns `true` if an EWMH window manager runs, it sets `_NET_SUPPORTING_WM_CHECK` on the root.
fn (c &Context) x_has_window_manager(x11 &XState) bool {
	reply_len :: c.x_get_property(x11, x11.root_window, x11.net_supporting_wm_check_atom, c_x_atom_window, 0, 1) or {
		return false
	}
	has_check_window :: x_property_value_count(&u8(x11.receive_buffer.data)) >= 1
	x_consume_bytes(x11, reply_len)
	return has_check_window
}

// x_cover_display moves window `slot_index` over its whole display if `is_fullscreen`, or back to its position and
// size before. It is fullscreen without a window manager.
fn (c &Context) x_cover_display(x11 &XState, slot_index int, is_fullscreen bool) ! {
	window := &x11.windows[slot_index]
	if window.is_fullscreen == is_fullscreen {
		return
	}
	bounds := window.windowed
	if is_fullscreen {
		window.windowed = Rect{
			x: window.screen_x
			y: window.screen_y
			w: window.width
			h: window.height
		}
		info :: c.display_info(c.window_display(x_window_handle(x11, slot_index))) or {
			c.display_info(c.primary_display())!
		}
		bounds = info.bounds
	}
	// ConfigureWindow of x, y, width, height and stack mode Above
	request := [32]u8{}
	request[0] = c_x_configure_window
	binary.write_le_u16_ptr(&request[0], 2, u16(8)) // 3 fixed words + 5 values
	binary.write_le_u32_ptr(&request[0], 4, window.x_window_id)
	binary.write_le_u16_ptr(&request[0], 8, u16(0x004f))
	binary.write_le_u32_ptr(&request[0], 12, u32(bounds.x))
	binary.write_le_u32_ptr(&request[0], 16, u32(bounds.y))
	binary.write_le_u32_ptr(&request[0], 20, u32(bounds.w))
	binary.write_le_u32_ptr(&request[0], 24, u32(bounds.h))
	binary.write_le_u32_ptr(&request[0], 28, u32(0))
	x_send_raw(x11, &request[0], 32)
	if is_fullscreen {
		x_change_property(x11, window.x_window_id, x11.net_wm_state_atom, c_x_atom_atom, 32, &u8(&x11.net_wm_state_fullscreen_atom), 1)
	} else {
		x_delete_property(x11, window.x_window_id, x11.net_wm_state_atom)
	}
	window.is_fullscreen = is_fullscreen
}

// x_read_fullscreen sets `is_fullscreen` of window `slot_index` from its `_NET_WM_STATE`.
fn (c &Context) x_read_fullscreen(x11 &XState, slot_index int) {
	window := &x11.windows[slot_index]
	window.is_fullscreen_stale = false
	reply_len :: c.x_get_property(x11, window.x_window_id, x11.net_wm_state_atom, c_x_atom_atom, 0, 64) or { return }
	reply :: &u8(x11.receive_buffer.data)
	is_fullscreen := false
	for i := 0; i < x_property_value_count(reply) && c_x_event_size + (i * 4) + 4 <= reply_len; i++ {
		if binary.read_le_u32_ptr(reply, c_x_event_size + (i * 4)) == x11.net_wm_state_fullscreen_atom {
			is_fullscreen = true
		}
	}
	x_consume_bytes(x11, reply_len)
	window.is_fullscreen = is_fullscreen
}

// x_enable_detectable_repeat asks XKB for detectable auto-repeat, a held key repeats as presses only.
fn (c &Context) x_enable_detectable_repeat(x11 &XState) ! {
	name :: 'XKEYBOARD'
	request := [20]u8{}
	request[0] = c_x_query_extension
	binary.write_le_u16_ptr(&request[0], 2, u16(5)) // 2 fixed words + padded name
	binary.write_le_u16_ptr(&request[0], 4, u16(name.len))
	mem.memcpy(&request[8], name.str, isize(name.len))
	x_send_raw(x11, &request[0], 20)
	reply_len :: c.x_read_reply(x11, 'QueryExtension')!
	is_present :: x11.receive_buffer[8] != u8(0)
	opcode :: x11.receive_buffer[9]
	x_consume_bytes(x11, reply_len)
	if !is_present {
		return error('gfx: no XKEYBOARD extension'@error)
	}
	// XkbUseExtension(1, 0) must come first
	use_request := [8]u8{}
	use_request[0] = opcode
	use_request[1] = c_x_xkb_use_extension
	binary.write_le_u16_ptr(&use_request[0], 2, u16(2))
	binary.write_le_u16_ptr(&use_request[0], 4, u16(1))
	x_send_raw(x11, &use_request[0], 8)
	x_consume_bytes(x11, c.x_read_reply(x11, 'XkbUseExtension')!)
	// XkbPerClientFlags of the core keyboard (0x100), change and value DetectableAutoRepeat
	flags_request := [28]u8{}
	flags_request[0] = opcode
	flags_request[1] = c_x_xkb_per_client_flags
	binary.write_le_u16_ptr(&flags_request[0], 2, u16(7))
	binary.write_le_u16_ptr(&flags_request[0], 4, u16(0x100))
	binary.write_le_u32_ptr(&flags_request[0], 8, c_x_xkb_detectable_auto_repeat)
	binary.write_le_u32_ptr(&flags_request[0], 12, c_x_xkb_detectable_auto_repeat)
	x_send_raw(x11, &flags_request[0], 28)
	x_consume_bytes(x11, c.x_read_reply(x11, 'XkbPerClientFlags')!)
}

// x_set_icon sets `_NET_WM_ICON` of `x_window_id`, width, height and the ARGB pixels of all icons in `icons`.
fn (c &Context) x_set_icon(x11 &XState, x_window_id u32, icons []WindowIcon) {
	if icons.len == 0 {
		x_delete_property(x11, x_window_id, x11.net_wm_icon_atom)
		return
	}
	value_count := 0
	for icon in icons {
		value_count += 2 + (icon.width * icon.height)
	}
	values := []u8{len: value_count * 4, @allocator: c.allocator}
	offset := 0
	for icon in icons {
		binary.write_le_u32(&values, offset, u32(icon.width))
		binary.write_le_u32(&values, offset + 4, u32(icon.height))
		offset += 8
		for i := 0; i < icon.width * icon.height; i++ {
			// rgba8 to little endian `a r g b`, bytes `b g r a`
			values[offset] = icon.pixels[(i * 4) + 2]
			values[offset + 1] = icon.pixels[(i * 4) + 1]
			values[offset + 2] = icon.pixels[i * 4]
			values[offset + 3] = icon.pixels[(i * 4) + 3]
			offset += 4
		}
	}
	x_change_property(x11, x_window_id, x11.net_wm_icon_atom, c_x_atom_cardinal, 32, &u8(values.data), value_count)
	values.free()
}

// x_process_drag answers the XDND messages `x_handle_drag_message` saved, `XdndStatus` to positions,
// the `text/uri-list` request of a drop and `XdndFinished` once its files are queued.
fn (c &Context) x_process_drag(x11 &XState) {
	drag := &x11.drag
	if drag.source == u32(0) || drag.slot_index < 0 {
		return
	}
	window := &x11.windows[drag.slot_index]
	if drag.needs_type_list {
		drag.needs_type_list = false
		reply_len :: c.x_get_property(x11, drag.source, x11.xdnd_type_list_atom, c_x_atom_atom, 0, 1024) or { 0 }
		if reply_len > 0 {
			reply :: &u8(x11.receive_buffer.data)
			for i := 0; i < x_property_value_count(reply) && c_x_event_size + (i * 4) + 4 <= reply_len; i++ {
				if binary.read_le_u32_ptr(reply, c_x_event_size + (i * 4)) == x11.uri_list_atom {
					drag.has_uri_list = true
				}
			}
			x_consume_bytes(x11, reply_len)
		}
	}
	window_id :: x_window_handle(x11, drag.slot_index).id
	if drag.is_position_pending {
		drag.is_position_pending = false
		c.x_translate_drag_position(x11, window.x_window_id)
		if drag.has_uri_list {
			event_type :: if drag.has_entered { input.EventType.drag_move } else { .drag_enter }
			x11.events.push(input.Event{
				type:   event_type
				window: window_id
				x:      drag.x
				y:      drag.y
			})
			drag.has_entered = true
		}
		// XdndStatus(target, flags accept and send all positions, no rectangle, action)
		accept_flags :: if drag.has_uri_list { u32(3) } else { u32(2) }
		action :: if drag.has_uri_list { x11.xdnd_action_copy_atom } else { u32(0) }
		x_send_client_message(x11, drag.source, 0, drag.source, x11.xdnd_status_atom, [5]u32{window.x_window_id, accept_flags, 0, 0, action})
	}
	if drag.is_drop_pending {
		drag.is_drop_pending = false
		if !drag.has_uri_list {
			c.x_finish_drag(x11, false)
			return
		}
		// ConvertSelection(requestor, selection, target, property, time), a SelectionNotify answers
		request := [24]u8{}
		request[0] = c_x_convert_selection
		binary.write_le_u16_ptr(&request[0], 2, u16(6))
		binary.write_le_u32_ptr(&request[0], 4, window.x_window_id)
		binary.write_le_u32_ptr(&request[0], 8, x11.xdnd_selection_atom)
		binary.write_le_u32_ptr(&request[0], 12, x11.uri_list_atom)
		binary.write_le_u32_ptr(&request[0], 16, x11.xdnd_selection_atom)
		binary.write_le_u32_ptr(&request[0], 20, drag.drop_time)
		x_send_raw(x11, &request[0], 24)
		drag.is_selection_pending = true
	}
	if drag.is_selection_ready {
		drag.is_selection_ready = false
		drag.is_selection_pending = false
		uri_list := c.x_read_selection(x11, window.x_window_id, drag.selection_property)
		paths := file_uri_list_paths(uri_list, c.allocator)
		c.allocator.free(uri_list.str)
		c.queue_drop(x11.events, window_id, drag.x, drag.y, paths)
		paths.free()
		c.x_finish_drag(x11, true)
	}
}

// x_translate_drag_position sets the window position of the drag from its root window position.
fn (c &Context) x_translate_drag_position(x11 &XState, x_window_id u32) {
	request := [16]u8{}
	request[0] = c_x_translate_coordinates
	binary.write_le_u16_ptr(&request[0], 2, u16(4))
	binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
	binary.write_le_u32_ptr(&request[0], 8, x_window_id)
	binary.write_le_u16_ptr(&request[0], 12, u16(x11.drag.root_x))
	binary.write_le_u16_ptr(&request[0], 14, u16(x11.drag.root_y))
	x_send_raw(x11, &request[0], 16)
	reply_len :: c.x_read_reply(x11, 'TranslateCoordinates') or { return }
	x11.drag.x = f32(x_read_le_i16(&u8(x11.receive_buffer.data), 12))
	x11.drag.y = f32(x_read_le_i16(&u8(x11.receive_buffer.data), 14))
	x_consume_bytes(x11, reply_len)
}

// x_read_selection returns the converted selection in property `property` of `x_window_id` and deletes it, or an
// empty string if the conversion failed.
// NOTE: data larger than a request (an INCR transfer) is not read
fn (c &Context) x_read_selection(x11 &XState, x_window_id u32, property u32) string {
	data := []u8{@allocator: c.allocator}
	if property != u32(0) {
		offset := 0
		for {
			reply_len :: c.x_get_property(x11, x_window_id, property, 0, offset, c_x_selection_chunk_words) or { break }
			reply :: &u8(x11.receive_buffer.data)
			format :: int(reply[1])
			bytes_after :: int(binary.read_le_u32_ptr(reply, 12))
			byte_count :: int(binary.read_le_u32_ptr(reply, 16)) * (format / 8)
			is_incr :: binary.read_le_u32_ptr(reply, 8) != x11.uri_list_atom
			if format == 8 && !is_incr && c_x_event_size + byte_count <= reply_len {
				for i := 0; i < byte_count; i++ {
					data << reply[c_x_event_size + i]
				}
			}
			x_consume_bytes(x11, reply_len)
			offset += byte_count / 4
			if bytes_after == 0 || byte_count == 0 || is_incr {
				break
			}
		}
		x_delete_property(x11, x_window_id, property)
	}
	text :: string{
		str: &u8(data.data)
		len: u32(data.len)
	}.clone(c.allocator)
	data.free()
	return text
}

// x_finish_drag sends `XdndFinished` to the drag source and ends the drag.
fn (c &Context) x_finish_drag(x11 &XState, is_accepted bool) {
	window := &x11.windows[x11.drag.slot_index]
	accepted_flag :: if is_accepted { u32(1) } else { u32(0) }
	action :: if is_accepted { x11.xdnd_action_copy_atom } else { u32(0) }
	x_send_client_message(x11, x11.drag.source, 0, x11.drag.source, x11.xdnd_finished_atom, [5]u32{window.x_window_id, accepted_flag, action, 0, 0})
	if !is_accepted && x11.drag.has_entered {
		x_queue_event(x11, x11.drag.slot_index, .drag_leave, x11.drag.x, x11.drag.y, .mouse_none, .key_none)
	}
	x11.drag = XDragState{
		slot_index: -1
	}
}

// x_handle_drag_message saves the state of XDND client message `event` of `type` for `x_process_drag`.
fn x_handle_drag_message(x11 &XState, event &u8, type u32) {
	drag := &x11.drag
	source :: binary.read_le_u32_ptr(event, 12)
	if type == x11.xdnd_enter_atom {
		slot_index :: x_window_slot_index(x11, binary.read_le_u32_ptr(event, 4))
		if slot_index < 0 {
			return
		}
		flags :: binary.read_le_u32_ptr(event, 16)
		*drag = XDragState{
			source:          source
			version:         int(flags >> u32(24))
			slot_index:      slot_index
			needs_type_list: (flags & u32(1)) != u32(0)
		}
		for i := 0; i < 3; i++ {
			if binary.read_le_u32_ptr(event, 20 + (i * 4)) == x11.uri_list_atom {
				drag.has_uri_list = true
			}
		}
		return
	}
	if source != drag.source || drag.slot_index < 0 {
		return
	}
	if type == x11.xdnd_position_atom {
		root_position :: binary.read_le_u32_ptr(event, 20)
		drag.root_x = x_read_le_i16(&u8(&root_position), 2)
		drag.root_y = x_read_le_i16(&u8(&root_position), 0)
		drag.is_position_pending = true
		return
	}
	if type == x11.xdnd_drop_atom {
		drag.drop_time = binary.read_le_u32_ptr(event, 20)
		drag.is_drop_pending = true
		return
	}
	if type == x11.xdnd_leave_atom {
		if drag.has_entered {
			x_queue_event(x11, drag.slot_index, .drag_leave, drag.x, drag.y, .mouse_none, .key_none)
		}
		*drag = XDragState{
			slot_index: -1
		}
	}
}

// x_is_repeat_release returns `true` if KeyRelease `event` is followed by `next_event`, a KeyPress of the same key
// at the same time. Without detectable auto-repeat that pair is a key repeat.
fn x_is_repeat_release(event &u8, next_event &u8) bool {
	if next_event == nil || (int(event[0]) & 0x7f) != c_x_key_release || (int(next_event[0]) & 0x7f) != c_x_key_press {
		return false
	}
	return event[1] == next_event[1] && binary.read_le_u32_ptr(event, 4) == binary.read_le_u32_ptr(next_event, 4)
}

// x_property_value_count returns the 32 bit value count of GetProperty reply `reply`, or `0` for another format.
fn x_property_value_count(reply &u8) int {
	if reply[1] != u8(32) {
		return 0
	}
	return int(binary.read_le_u32_ptr(reply, 16))
}

// rect_intersection returns the overlap of `a` and `b`, with a width or height `<= 0` if there is none.
fn rect_intersection(a Rect, b Rect) Rect {
	left :: if a.x > b.x { a.x } else { b.x }
	top :: if a.y > b.y { a.y } else { b.y }
	right :: if a.x + a.w < b.x + b.w { a.x + a.w } else { b.x + b.w }
	bottom :: if a.y + a.h < b.y + b.h { a.y + a.h } else { b.y + b.h }
	return Rect{
		x: left
		y: top
		w: right - left
		h: bottom - top
	}
}

// x_set_title sets UTF-8 `_NET_WM_NAME` and `WM_NAME` of `x_window_id` to `title`.
fn x_set_title(x11 &XState, x_window_id u32, title string) {
	x_change_property(x11, x_window_id, x11.net_wm_name_atom, x11.utf8_string_atom, 8, title.str, int(title.len))
	x_change_property(x11, x_window_id, c_x_atom_wm_name, c_x_atom_string, 8, title.str, int(title.len))
}

// x_set_wm_protocols registers WM_DELETE_WINDOW, so the close button arrives as a ClientMessage.
fn x_set_wm_protocols(x11 &XState, x_window_id u32) {
	request := [28]u8{}
	request[0] = c_x_change_property
	request[1] = c_x_prop_mode_replace
	binary.write_le_u16_ptr(&request[0], 2, u16(7))
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, x11.wm_protocols_atom)
	binary.write_le_u32_ptr(&request[0], 12, c_x_atom_atom)
	request[16] = u8(32) // format
	binary.write_le_u32_ptr(&request[0], 20, u32(1)) // one atom
	binary.write_le_u32_ptr(&request[0], 24, x11.wm_delete_window_atom)
	x_send_raw(x11, &request[0], 28)
}

// x_set_motif_decorations writes `_MOTIF_WM_HINTS` on `x_window_id`, asking the window
// manager for a full frame if `is_decorated`, or for none.
fn x_set_motif_decorations(x11 &XState, x_window_id u32, is_decorated bool) {
	if x11.motif_wm_hints_atom == u32(0) {
		return
	}
	// MWM hints are flags, functions, decorations, input_mode and status, only flag MWM_HINTS_DECORATIONS is set
	request := [44]u8{}
	request[0] = c_x_change_property
	request[1] = c_x_prop_mode_replace
	binary.write_le_u16_ptr(&request[0], 2, u16(11)) // 6 fixed words + 5 values
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, x11.motif_wm_hints_atom)
	binary.write_le_u32_ptr(&request[0], 12, x11.motif_wm_hints_atom) // type is the hint atom itself
	request[16] = u8(32) // format
	binary.write_le_u32_ptr(&request[0], 20, u32(5))
	binary.write_le_u32_ptr(&request[0], 24, u32(2))
	binary.write_le_u32_ptr(&request[0], 28, u32(0))
	binary.write_le_u32_ptr(&request[0], 32, if is_decorated { u32(1) } else { u32(0) })
	binary.write_le_u32_ptr(&request[0], 36, u32(0))
	binary.write_le_u32_ptr(&request[0], 40, u32(0))
	x_send_raw(x11, &request[0], 44)
}

// x_set_position_hint writes `WM_NORMAL_HINTS` with a user specified position (`x`, `y`).
fn x_set_position_hint(x11 &XState, x_window_id u32, x int, y int) {
	// WM_SIZE_HINTS is 18 CARD32s, flags USPosition and PPosition, then x and y
	request := [96]u8{}
	request[0] = c_x_change_property
	request[1] = c_x_prop_mode_replace
	binary.write_le_u16_ptr(&request[0], 2, u16(24)) // 6 fixed words + 18 values
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u32_ptr(&request[0], 8, c_x_atom_wm_normal_hints)
	binary.write_le_u32_ptr(&request[0], 12, c_x_atom_wm_size_hints)
	request[16] = u8(32) // format
	binary.write_le_u32_ptr(&request[0], 20, u32(18))
	binary.write_le_u32_ptr(&request[0], 24, u32(1 | 4))
	binary.write_le_u32_ptr(&request[0], 28, u32(x))
	binary.write_le_u32_ptr(&request[0], 32, u32(y))
	x_send_raw(x11, &request[0], 96)
}

fn x_moveresize_direction(edge ResizeEdge) int {
	if edge == .top_left {
		return 0
	}
	if edge == .top {
		return 1
	}
	if edge == .top_right {
		return 2
	}
	if edge == .right {
		return 3
	}
	if edge == .bottom_right {
		return 4
	}
	if edge == .bottom {
		return 5
	}
	if edge == .bottom_left {
		return 6
	}
	if edge == .left {
		return 7
	}
	return c_x_net_wm_moveresize_move
}

// x_moveresize sends the `_NET_WM_MOVERESIZE` client message asking the window
// manager to drag `x_window_id` from the current pointer position.
fn (c &Context) x_moveresize(x11 &XState, x_window_id u32, direction int) {
	if x11.net_wm_moveresize_atom == u32(0) {
		return
	}
	// SendEvent to the root window carrying a 32 byte ClientMessage
	request := [44]u8{}
	request[0] = c_x_send_event
	request[1] = u8(0) // propagate = false
	binary.write_le_u16_ptr(&request[0], 2, u16(11))
	binary.write_le_u32_ptr(&request[0], 4, x11.root_window)
	binary.write_le_u32_ptr(&request[0], 8, c_x_substructure_notify_mask | c_x_substructure_redirect_mask)
	request[12] = u8(c_x_client_message)
	request[13] = u8(32) // format
	binary.write_le_u32_ptr(&request[0], 16, x_window_id)
	binary.write_le_u32_ptr(&request[0], 20, x11.net_wm_moveresize_atom)
	binary.write_le_u32_ptr(&request[0], 24, u32(x11.pointer_root_x))
	binary.write_le_u32_ptr(&request[0], 28, u32(x11.pointer_root_y))
	binary.write_le_u32_ptr(&request[0], 32, u32(direction))
	binary.write_le_u32_ptr(&request[0], 36, u32(1)) // button 1
	binary.write_le_u32_ptr(&request[0], 40, u32(1)) // source application
	x_send_raw(x11, &request[0], 44)
	c.x_flush_reads(x11)
}

fn x_move_window(x11 &XState, x_window_id u32, x int, y int) {
	request := [20]u8{}
	request[0] = c_x_configure_window
	binary.write_le_u16_ptr(&request[0], 2, u16(5)) // 3 fixed words + 2 values
	binary.write_le_u32_ptr(&request[0], 4, x_window_id)
	binary.write_le_u16_ptr(&request[0], 8, u16(0x0003)) // value mask X | Y
	binary.write_le_u32_ptr(&request[0], 12, u32(x))
	binary.write_le_u32_ptr(&request[0], 16, u32(y))
	x_send_raw(x11, &request[0], 20)
}

fn x_create_gc(x11 &XState, graphics_context_id u32, drawable u32) {
	request := [16]u8{}
	request[0] = c_x_create_gc
	binary.write_le_u16_ptr(&request[0], 2, u16(4))
	binary.write_le_u32_ptr(&request[0], 4, graphics_context_id)
	binary.write_le_u32_ptr(&request[0], 8, drawable)
	binary.write_le_u32_ptr(&request[0], 12, u32(0)) // value mask
	x_send_raw(x11, &request[0], 16)
}

c_x_frame_hz :: $if @d.gfx_vsync_hz { // frame rate `present` paces to with vsync on
	@d.gfx_vsync_hz
} $else {
	60
}
c_x_frame_ns :: u64(1000000000 / c_x_frame_hz)

// x_pace_frame sleeps until the next frame interval of `window` is due. X11 core protocol has no retrace signal,
// so this is a frame limiter, not a real vsync.
fn x_pace_frame(window &XWinSlot) {
	now := time.sys_mono_now()
	if window.next_present_ns == u64(0) || window.next_present_ns < now {
		window.next_present_ns = now + c_x_frame_ns
		return
	}
	time.sleep(time.Duration(i64(window.next_present_ns - now)))
	window.next_present_ns += c_x_frame_ns
}

// present blits the window's rendered image to the X window with PutImage.
pub fn (c &Context) present(window Window) ! {
	slot := c.x_window(window)!
	x11 := &XState(c.window_state)
	if slot.is_vsync {
		x_pace_frame(slot)
	}
	image_slot :: c.image_slot(slot.image)!
	width :: slot.width
	height :: slot.height
	if image_slot.pixels == nil {
		c.window_grow_scratch(&x11.readback_scratch, width * height * 4)
	}
	rgba_pixels :: c.window_present_pixels(slot.image, x11.readback_scratch)!
	// PutImage per horizontal strip to keep each request within the length limit
	rows_per_strip :: x_rows_per_put_image(width)
	bgrx_strip := []u8{len: width * rows_per_strip * 4, @allocator: c.allocator}
	y := 0
	for y < height {
		strip_rows := rows_per_strip
		if y + strip_rows > height {
			strip_rows = height - y
		}
		for row := 0; row < strip_rows; row++ {
			rgba_offset :: ((y + row) * width) * 4
			bgrx_offset :: (row * width) * 4
			for x := 0; x < width; x++ {
				bgrx_strip[bgrx_offset + (x * 4)] = rgba_pixels[rgba_offset + (x * 4) + 2]
				bgrx_strip[bgrx_offset + (x * 4) + 1] = rgba_pixels[rgba_offset + (x * 4) + 1]
				bgrx_strip[bgrx_offset + (x * 4) + 2] = rgba_pixels[rgba_offset + (x * 4)]
				bgrx_strip[bgrx_offset + (x * 4) + 3] = 255
			}
		}
		c.x_put_image(x11, slot.x_window_id, slot.graphics_context_id, width, strip_rows, 0, y, bgrx_strip, x11.root_depth)
		y += strip_rows
	}
	bgrx_strip.free()
	c.x_flush_reads(x11)
}

// x_rows_per_put_image returns how many rows of `width` pixels fit in one bounded PutImage request.
fn x_rows_per_put_image(width int) int {
	// keep data under ~240 KB, within the 256 KB send buffer and the 16 bit request length after the header
	max_bytes :: 240000
	row_bytes :: width * 4
	if row_bytes <= 0 {
		return 1
	}
	rows :: max_bytes / row_bytes
	if rows < 1 {
		return 1
	}
	return rows
}

fn (c &Context) x_put_image(x11 &XState, drawable u32, graphics_context_id u32, width int, height int, dst_x int, dst_y int, pixels []u8, depth u8) {
	pixels_len :: width * height * 4
	padded_pixels_len :: ((pixels_len + 3) / 4) * 4
	header := [24]u8{}
	header[0] = c_x_put_image
	header[1] = u8(2) // ZPixmap
	binary.write_le_u16_ptr(&header[0], 2, u16((24 + padded_pixels_len) / 4))
	binary.write_le_u32_ptr(&header[0], 4, drawable)
	binary.write_le_u32_ptr(&header[0], 8, graphics_context_id)
	binary.write_le_u16_ptr(&header[0], 12, u16(width))
	binary.write_le_u16_ptr(&header[0], 14, u16(height))
	binary.write_le_u16_ptr(&header[0], 16, u16(dst_x))
	binary.write_le_u16_ptr(&header[0], 18, u16(dst_y))
	header[20] = u8(0) // left pad
	header[21] = depth
	x_send_raw(x11, &header[0], 24)
	x_send_raw(x11, &u8(pixels.data), pixels_len)
	if padded_pixels_len > pixels_len {
		padding := [4]u8{}
		x_send_raw(x11, &padding[0], padded_pixels_len - pixels_len)
	}
}

// poll_event pops the next pending event into `event`, pumping the connection first.
pub fn (c &Context) poll_event(event &input.Event) bool {
	if c.window_state == nil {
		return false
	}
	x11 := &XState(c.window_state)
	if x11.is_dead {
		return false
	}
	c.x_flush_reads(x11)
	if x11.are_displays_stale {
		c.x_update_displays(x11)
	}
	for i := 0; i < x11.windows.len; i++ {
		if x11.windows[i].state == .alive && x11.windows[i].is_fullscreen_stale {
			c.x_read_fullscreen(x11, i)
		}
	}
	c.x_process_drag(x11)
	return c.window_poll(x11.events, event)
}

// x_flush_reads reads all pending bytes and handles complete 32 byte events.
fn (c &Context) x_flush_reads(x11 &XState) {
	for {
		free_space :: x11.receive_buffer.len - x11.received_len
		if free_space <= 0 {
			break
		}
		received :: int(x_recv(x11.socket_fd, &u8(x11.receive_buffer.data) + x11.received_len, usize(free_space), c_x_msg_dontwait))
		if received <= 0 {
			break
		}
		x11.received_len += received
	}
	// handle complete events by offset, then drop them in one move, consuming 32 bytes per event would
	// memmove the buffer once per event of a motion flood
	handled_len := 0
	for x11.received_len - handled_len >= c_x_event_size {
		event :: &u8(x11.receive_buffer.data) + handled_len
		next_event :: if x11.received_len - handled_len >= 2 * c_x_event_size { event + c_x_event_size } else { &u8(nil) }
		// the key stays held, so the press after the release is a repeat
		if !x_is_repeat_release(event, next_event) {
			c.x_handle_event(x11, event)
		}
		handled_len += c_x_event_size
	}
	if handled_len > 0 {
		x_consume_bytes(x11, handled_len)
	}
}

fn (c &Context) x_handle_event(x11 &XState, event &u8) {
	event_code :: int(event[0]) & 0x7f
	if event_code == 0 {
		return // error replies are ignored
	}
	// RRScreenChangeNotify and RRNotify
	if x11.randr_opcode != u8(0) && (event_code == x11.randr_first_event || event_code == x11.randr_first_event + 1) {
		x11.are_displays_stale = true
		return
	}
	if event_code == c_x_property_notify {
		property_atom :: binary.read_le_u32_ptr(event, 8)
		if property_atom == x11.net_workarea_atom || property_atom == x11.net_current_desktop_atom {
			x11.are_displays_stale = true
		}
		if property_atom == x11.net_wm_state_atom {
			slot_index :: x_window_slot_index(x11, binary.read_le_u32_ptr(event, 4))
			if slot_index >= 0 {
				x11.windows[slot_index].is_fullscreen_stale = true
			}
		}
		return
	}
	if event_code == c_x_selection_notify {
		// SelectionNotify(time, requestor, selection, target, property), property `0` if the conversion failed
		if binary.read_le_u32_ptr(event, 12) == x11.xdnd_selection_atom && x11.drag.is_selection_pending {
			x11.drag.selection_property = binary.read_le_u32_ptr(event, 20)
			x11.drag.is_selection_ready = true
		}
		return
	}
	if event_code == c_x_client_message {
		x_window_id :: binary.read_le_u32_ptr(event, 4)
		message_type :: binary.read_le_u32_ptr(event, 8)
		if message_type == x11.xdnd_enter_atom || message_type == x11.xdnd_position_atom || message_type == x11.xdnd_drop_atom
			|| message_type == x11.xdnd_leave_atom {
			x_handle_drag_message(x11, event, message_type)
			return
		}
		protocol_atom :: binary.read_le_u32_ptr(event, 12)
		if protocol_atom == x11.wm_delete_window_atom {
			slot_index :: x_window_slot_index(x11, x_window_id)
			if slot_index >= 0 {
				x11.windows[slot_index].should_close = true
				x_queue_event(x11, slot_index, .window_close, 0.0, 0.0, .mouse_none, .key_none)
			}
		}
		return
	}
	if event_code == c_x_configure_notify {
		x_window_id :: binary.read_le_u32_ptr(event, 8)
		screen_x :: x_read_le_i16(event, 16)
		screen_y :: x_read_le_i16(event, 18)
		width :: int(binary.read_le_u16_ptr(event, 20))
		height :: int(binary.read_le_u16_ptr(event, 22))
		slot_index :: x_window_slot_index(x11, x_window_id)
		if slot_index < 0 {
			return
		}
		window := &x11.windows[slot_index]
		window.screen_x = screen_x
		window.screen_y = screen_y
		if width > 0 && height > 0 && (width != window.width || height != window.height) {
			c.x_resize_window(x11, slot_index, width, height)
		}
		return
	}
	if event_code == c_x_expose {
		return // the caller presents each frame
	}
	if event_code == c_x_button_press || event_code == c_x_button_release {
		x_window_id :: binary.read_le_u32_ptr(event, 12)
		x11.pointer_root_x = x_read_le_i16(event, 20)
		x11.pointer_root_y = x_read_le_i16(event, 22)
		event_x :: f32(x_read_le_i16(event, 24))
		event_y :: f32(x_read_le_i16(event, 26))
		button_code :: int(event[1])
		slot_index :: x_window_slot_index(x11, x_window_id)
		if slot_index < 0 {
			return
		}
		if button_code >= 4 && button_code <= 7 {
			// X core scroll buttons are 4/5 vertical and 6/7 horizontal
			if event_code == c_x_button_press {
				scroll_y := f32(0.0)
				scroll_x := f32(0.0)
				if button_code == 4 {
					scroll_y = 1.0
				}
				if button_code == 5 {
					scroll_y = -1.0
				}
				// button 6 scrolls left, scrolling right is positive, like on the other window systems
				if button_code == 6 {
					scroll_x = -1.0
				}
				if button_code == 7 {
					scroll_x = 1.0
				}
				x_queue_event(x11, slot_index, .scroll, scroll_x, scroll_y, .mouse_none, .key_none)
			}
			return
		}
		// 1/2/3 are left/middle/right, 8/9 are back/forward
		button := input.MouseButton.mouse_none
		if button_code >= 1 && button_code <= 3 {
			button = input.MouseButton(button_code)
		}
		if button_code == 8 {
			button = .mouse_x1
		}
		if button_code == 9 {
			button = .mouse_x2
		}
		event_type :: if event_code == c_x_button_press { input.EventType.mouse_down } else { .mouse_up }
		x_queue_event(x11, slot_index, event_type, event_x, event_y, button, .key_none)
		return
	}
	if event_code == c_x_motion_notify {
		x_window_id :: binary.read_le_u32_ptr(event, 12)
		x11.pointer_root_x = x_read_le_i16(event, 20)
		x11.pointer_root_y = x_read_le_i16(event, 22)
		event_x :: f32(x_read_le_i16(event, 24))
		event_y :: f32(x_read_le_i16(event, 26))
		slot_index :: x_window_slot_index(x11, x_window_id)
		if slot_index >= 0 {
			x_queue_event(x11, slot_index, .mouse_move, event_x, event_y, .mouse_none, .key_none)
		}
		return
	}
	if event_code == c_x_key_press || event_code == c_x_key_release {
		x_window_id :: binary.read_le_u32_ptr(event, 12)
		keycode :: int(event[1])
		slot_index :: x_window_slot_index(x11, x_window_id)
		// a press of a held key is an auto-repeat
		is_repeat :: event_code == c_x_key_press && x11.held_keys[keycode]
		x11.held_keys[keycode] = event_code == c_x_key_press
		if slot_index >= 0 {
			evdev_keycode :: keycode - 8
			event_type :: if event_code == c_x_key_press { input.EventType.key_down } else { .key_up }
			x11.events.push(input.Event{
				type:      event_type
				window:    x_window_handle(x11, slot_index).id
				key:       input.key_from_code(evdev_keycode)
				is_repeat: is_repeat
			})
		}
		return
	}
}

// x_resize_window rebuilds window slot `slot_index` at the new size, resizing its render target in place.
fn (c &Context) x_resize_window(x11 &XState, slot_index int, width int, height int) {
	image_slot := c.image_slot(x11.windows[slot_index].image) or { return }
	c.backend_discard_image(image_slot)
	image_slot.desc.width = width
	image_slot.desc.height = height
	c.backend_make_image(image_slot) or { return }
	x11.windows[slot_index].width = width
	x11.windows[slot_index].height = height
	x_queue_event(x11, slot_index, .resize, f32(width), f32(height), .mouse_none, .key_none)
}

// x_window_slot_index returns the window slot index owning `x_window_id`, or `-1`.
fn x_window_slot_index(x11 &XState, x_window_id u32) int {
	for i := 0; i < x11.windows.len; i++ {
		if x11.windows[i].state == .alive && x11.windows[i].x_window_id == x_window_id {
			return i
		}
	}
	return -1
}

fn x_queue_event(x11 &XState, slot_index int, event_type input.EventType, x f32, y f32, button input.MouseButton, key input.Key) {
	x11.events.push(input.Event{
		type:   event_type
		window: x_window_handle(x11, slot_index).id
		x:      x
		y:      y
		button: button
		key:    key
	})
}

fn x_read_le_i16(bytes &u8, offset int) int {
	value :: int(binary.read_le_u16_ptr(bytes, offset))
	if value >= 32768 {
		return value - 65536
	}
	return value
}
