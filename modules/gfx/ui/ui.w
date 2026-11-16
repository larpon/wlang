// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `gfx.ui` is a CLAY style immediate mode layout engine. Declare an element tree with `begin`, `open`, `close` and
// `end` each frame, `draw` paints the solved sizes and positions with a `gfx.paint.Painter`.
//
// In terminal mode the UI paints to terminal, also via the painter device.
//
// ```w
// $import gfx
// $import gfx.paint
// $import gfx.ui
//
// u := ui.new() or { panic(err.msg()) }
// u.set_painter(painter)
// u.begin(320, 240)
// u.open(dir: .left_to_right, gap: 8.0, padding: ui.pad_all(16.0))
// u.open(width: ui.fixed(96.0), height: ui.grow(), color: gfx.rgb(40, 40, 60))
// u.close()
// u.open(width: ui.grow(), height: ui.grow(), color: gfx.rgb(24, 24, 32))
// u.close()
// u.close()
// u.end()
// painter.begin(clear_color: gfx.rgb(0, 0, 0))!
// u.draw(painter)
// painter.end()
// ```
$import gfx
$import gfx.paint
$import mem
$import os.input

c_ui_max_elements :: $if @d.gfx_ui_max_elems {
	@d.gfx_ui_max_elems
} $else {
	1024
}

c_ui_max_depth :: $if @d.gfx_ui_max_depth {
	@d.gfx_ui_max_depth
} $else {
	64
}

// SizingKind is used to describe how an element sizes along one axis
pub enum SizingKind {
	fit // wrap children
	grow // share parent's leftover space
	fixed // exact `value` pixels
	percent // `value` (0.0-1.0) of parent's inner size
}

pub struct Sizing {
	kind  SizingKind
	value f32
}

// fit returns `Sizing` that wraps element children.
pub fn fit() Sizing {
	return Sizing{
		kind: .fit
	}
}

// grow returns `Sizing` that shares parent's leftover space.
pub fn grow() Sizing {
	return Sizing{
		kind: .grow
	}
}

// fixed returns a `Sizing` of exactly `px` pixels.
pub fn fixed(px f32) Sizing {
	return Sizing{
		kind:  .fixed
		value: px
	}
}

// percent returns a `Sizing` of `fraction` (0.0-1.0) of parent's inner size.
pub fn percent(fraction f32) Sizing {
	return Sizing{
		kind:  .percent
		value: fraction
	}
}

pub enum LayoutDirection {
	left_to_right
	top_to_bottom
}

pub enum AlignX {
	left
	center
	right
}

pub enum AlignY {
	top
	center
	bottom
}

pub struct Pad {
	left   f32
	top    f32
	right  f32
	bottom f32
}

// pad_all returns a `Pad` with `padding` on all sides.
pub fn pad_all(padding f32) Pad {
	return Pad{
		left:   padding
		top:    padding
		right:  padding
		bottom: padding
	}
}

// pad_xy returns a `Pad` with `x` left/right and `y` top/bottom.
pub fn pad_xy(x f32, y f32) Pad {
	return Pad{
		left:   x
		top:    y
		right:  x
		bottom: y
	}
}

pub struct RectF {
	x f32
	y f32
	w f32
	h f32
}

@[params]
pub struct ElemConfig {
	id           string // optional, for `element_rect` lookups and interaction
	width        Sizing // `fit()` per default
	height       Sizing
	dir          LayoutDirection
	padding      Pad
	gap          f32 // space between children along `dir`
	align_x      AlignX
	align_y      AlignY
	color        gfx.Color // background fill, zero alpha = nothing
	border       f32 // border thickness in pixels, `0.0` = no border
	border_color gfx.Color
	text         string
	text_color   gfx.Color // zero alpha = white
	text_size    f32 // line height in pixels, `0.0` = `UI.text_size`
}

struct Element {
	id           string
	width        Sizing
	height       Sizing
	dir          LayoutDirection
	padding      Pad
	gap          f32
	align_x      AlignX
	align_y      AlignY
	color        gfx.Color
	border       f32
	border_color gfx.Color
	text         string
	text_color   gfx.Color
	text_size    f32
	parent       int
	child_count  int
	x            f32
	y            f32
	w            f32
	h            f32
}

pub struct UI {
	allocator        mem.Allocator
	elements         []Element
	element_count    int
	open_stack       []int
	open_depth       int
	frame_width      f32
	frame_height     f32
	has_overflowed   bool
	pointer_x        f32
	pointer_y        f32
	is_pointer_down  bool
	was_pointer_down bool
	active_id        string
	text_size        f32 = 2.0 // line height of text in pixels
	painter          &paint.Painter = nil
}

// new returns a new heap allocated `UI` instance. Element pool is preallocated via `desc.allocator`.
pub fn new(desc gfx.Desc) !&UI {
	allocator :: __pick_allocator(desc.allocator, context.@allocator)
	return &UI{
		allocator:  allocator
		elements:   []Element{len: c_ui_max_elements, @allocator: allocator}
		open_stack: []int{len: c_ui_max_depth, @allocator: allocator}
		@allocator: allocator
	}
}

// free releases the `UI` resources.
pub fn (u &UI) free() {
	if u.active_id.len > 0 {
		u.allocator.free(u.active_id.str)
	}
	u.elements.free()
	u.open_stack.free()
	u.allocator.free(u)
}

// begin starts a new frame of `w` x `h` layout pixels.
pub fn (u &UI) begin(w int, h int) {
	if u.is_pointer_down && !u.was_pointer_down {
		u.set_active_id(u.top_id())
	} else if !u.is_pointer_down {
		u.set_active_id('')
	}
	u.element_count = 0
	u.open_depth = 0
	u.has_overflowed = false
	u.frame_width = f32(w)
	u.frame_height = f32(h)
	u.was_pointer_down = u.is_pointer_down
}

// set_pointer sets the (virtual) pointer position, in window pixels.
// (used for button state, hover/clicked state etc. queries during a frame)
pub fn (u &UI) set_pointer(x f32, y f32, is_down bool) {
	u.pointer_x = x
	u.pointer_y = y
	u.is_pointer_down = is_down
}

// feed_event feeds `event` to the internal state.
pub fn (u &UI) feed_event(event input.Event) {
	if event.type == .mouse_move {
		u.pointer_x = event.x
		u.pointer_y = event.y
	}
	if event.type == .mouse_down && event.button == .mouse_left {
		u.pointer_x = event.x
		u.pointer_y = event.y
		u.is_pointer_down = true
	}
	if event.type == .mouse_up && event.button == .mouse_left {
		u.pointer_x = event.x
		u.pointer_y = event.y
		u.is_pointer_down = false
	}
}

// apply_input reads pointer state of `input_state`.
// apply_input is an alternative to per event `feed_event` calls.
// It is useful for calling *between* pushing a frame's events and `begin`.
pub fn (u &UI) apply_input(input_state &input.Input) {
	u.set_pointer(input_state.pointer_x(), input_state.pointer_y(), input_state.button_down(.mouse_left))
}

// open declares an element as a child of *current* open element.
// NOTE: All `open` calls need a matching `close`
pub fn (u &UI) open(cfg ElemConfig) {
	if u.element_count >= u.elements.len || u.open_depth >= u.open_stack.len {
		u.has_overflowed = true
		return
	}
	parent := -1
	if u.open_depth > 0 {
		parent = u.open_stack[u.open_depth - 1]
		u.elements[parent].child_count++
	}
	index :: u.element_count
	u.elements[index] = Element{
		id:           cfg.id
		width:        cfg.width
		height:       cfg.height
		dir:          cfg.dir
		padding:      cfg.padding
		gap:          cfg.gap
		align_x:      cfg.align_x
		align_y:      cfg.align_y
		color:        cfg.color
		border:       cfg.border
		border_color: cfg.border_color
		text:         cfg.text
		text_color:   cfg.text_color
		text_size:    if cfg.text_size > 0.0 { cfg.text_size } else { u.text_size }
		parent:       parent
	}
	u.element_count++
	u.open_stack[u.open_depth] = index
	u.open_depth++
}

// close finishes the currently open element.
pub fn (u &UI) close() {
	if u.open_depth > 0 {
		u.open_depth--
	}
}

// end solves the complete built UI tree.
pub fn (u &UI) end() ! {
	if u.has_overflowed {
		return error('gfx.ui: element pool overflow (${u.elements.len} elements, ${u.open_stack.len} depth; tweak with `-d gfx_ui_max_elems=N`)'@error)
	}
	if u.open_depth != 0 {
		return error('gfx.ui: ${u.open_depth} unclosed `open` calls at `end`'@error)
	}
	// children are declared after their parents so walking backwards sizes children first
	for i := u.element_count - 1; i >= 0; i-- {
		u.fit_axis(i, true)
		u.fit_axis(i, false)
	}
	for i := 0; i < u.element_count; i++ {
		if u.elements[i].parent >= 0 {
			continue
		}
		u.size_root(i)
		u.place_children(i)
	}
	return
}

fn (u &UI) set_active_id(id string) {
	if u.active_id.len > 0 {
		u.allocator.free(u.active_id.str)
	}
	u.active_id = if id.len > 0 { id.clone(u.allocator) } else { '' }
}

fn (u &UI) fit_axis(index int, is_horizontal bool) {
	sizing :: if is_horizontal { u.elements[index].width } else { u.elements[index].height }
	if sizing.kind == .fixed {
		u.set_size(index, is_horizontal, sizing.value)
		return
	}
	if sizing.kind != .fit {
		return // grow and percent resolve top-down in `place_children`
	}
	dir :: u.elements[index].dir
	is_layout_axis :: (is_horizontal && dir == .left_to_right) || (!is_horizontal && dir == .top_to_bottom)
	children_total := f32(0.0)
	largest_child := f32(0.0)
	num_children := 0
	for child := index + 1; child < u.element_count; child++ {
		if u.elements[child].parent != index {
			continue
		}
		num_children++
		child_size :: u.get_size(child, is_horizontal)
		children_total += child_size
		if child_size > largest_child {
			largest_child = child_size
		}
	}
	content_size := largest_child
	if is_layout_axis {
		content_size = children_total + (u.elements[index].gap * f32(num_children - 1))
	}
	if num_children == 0 {
		content_size = 0.0
	}
	text :: u.elements[index].text
	if text.len > 0 {
		text_size :: u.elements[index].text_size
		text_extent :: if is_horizontal { u.text_width(text, text_size) } else { text_size }
		if text_extent > content_size {
			content_size = text_extent
		}
	}
	padding :: if is_horizontal {
		u.elements[index].padding.left + u.elements[index].padding.right
	} else {
		u.elements[index].padding.top + u.elements[index].padding.bottom
	}
	u.set_size(index, is_horizontal, content_size + padding)
}

fn (u &UI) size_root(index int) {
	if u.elements[index].width.kind == .grow {
		u.elements[index].w = u.frame_width
	}
	if u.elements[index].width.kind == .percent {
		u.elements[index].w = u.frame_width * u.elements[index].width.value
	}
	if u.elements[index].height.kind == .grow {
		u.elements[index].h = u.frame_height
	}
	if u.elements[index].height.kind == .percent {
		u.elements[index].h = u.frame_height * u.elements[index].height.value
	}
	u.elements[index].x = 0.0
	u.elements[index].y = 0.0
}

// place_children resolves grow/percent children of `index` and positions them,
// then recurses. `index` has its final size and position.
fn (u &UI) place_children(index int) {
	is_horizontal :: u.elements[index].dir == .left_to_right
	inner_width :: u.elements[index].w - u.elements[index].padding.left - u.elements[index].padding.right
	inner_height :: u.elements[index].h - u.elements[index].padding.top - u.elements[index].padding.bottom
	// resolve percent and cross axis grow sizes, count the growing children along the layout axis
	used_along_layout_axis := f32(0.0)
	num_growing := 0
	num_children := 0
	for child := index + 1; child < u.element_count; child++ {
		if u.elements[child].parent != index {
			continue
		}
		num_children++
		if u.elements[child].width.kind == .percent {
			u.elements[child].w = inner_width * u.elements[child].width.value
		}
		if u.elements[child].height.kind == .percent {
			u.elements[child].h = inner_height * u.elements[child].height.value
		}
		if u.elements[child].width.kind == .grow && !is_horizontal {
			u.elements[child].w = inner_width
		}
		if u.elements[child].height.kind == .grow && is_horizontal {
			u.elements[child].h = inner_height
		}
		if is_horizontal {
			if u.elements[child].width.kind == .grow {
				num_growing++
			} else {
				used_along_layout_axis += u.elements[child].w
			}
		} else {
			if u.elements[child].height.kind == .grow {
				num_growing++
			} else {
				used_along_layout_axis += u.elements[child].h
			}
		}
	}
	if num_children == 0 {
		return
	}
	total_gap :: u.elements[index].gap * f32(num_children - 1)
	layout_axis_inner :: if is_horizontal { inner_width } else { inner_height }
	leftover := layout_axis_inner - used_along_layout_axis - total_gap
	if leftover < 0.0 {
		leftover = 0.0
	}
	if num_growing > 0 {
		grow_size :: leftover / f32(num_growing)
		for child := index + 1; child < u.element_count; child++ {
			if u.elements[child].parent != index {
				continue
			}
			if is_horizontal && u.elements[child].width.kind == .grow {
				u.elements[child].w = grow_size
			}
			if !is_horizontal && u.elements[child].height.kind == .grow {
				u.elements[child].h = grow_size
			}
		}
		leftover = 0.0
	}
	// position children with alignment inside leftover space
	cursor := if is_horizontal {
		u.elements[index].x + u.elements[index].padding.left + u.align_offset_x(index, leftover)
	} else {
		u.elements[index].y + u.elements[index].padding.top + u.align_offset_y(index, leftover)
	}
	for child := index + 1; child < u.element_count; child++ {
		if u.elements[child].parent != index {
			continue
		}
		if is_horizontal {
			u.elements[child].x = cursor
			offset_y :: u.across_offset_y(index, inner_height - u.elements[child].h)
			u.elements[child].y = u.elements[index].y + u.elements[index].padding.top + offset_y
			cursor += u.elements[child].w + u.elements[index].gap
		} else {
			u.elements[child].y = cursor
			offset_x :: u.across_offset_x(index, inner_width - u.elements[child].w)
			u.elements[child].x = u.elements[index].x + u.elements[index].padding.left + offset_x
			cursor += u.elements[child].h + u.elements[index].gap
		}
	}
	for child := index + 1; child < u.element_count; child++ {
		if u.elements[child].parent == index {
			u.place_children(child)
		}
	}
}

fn (u &UI) align_offset_x(index int, leftover f32) f32 {
	if u.elements[index].align_x == .center {
		return leftover / 2.0
	}
	if u.elements[index].align_x == .right {
		return leftover
	}
	return 0.0
}

fn (u &UI) align_offset_y(index int, leftover f32) f32 {
	if u.elements[index].align_y == .center {
		return leftover / 2.0
	}
	if u.elements[index].align_y == .bottom {
		return leftover
	}
	return 0.0
}

fn (u &UI) across_offset_x(index int, space f32) f32 {
	if space <= 0.0 {
		return 0.0
	}
	return u.align_offset_x(index, space)
}

fn (u &UI) across_offset_y(index int, space f32) f32 {
	if space <= 0.0 {
		return 0.0
	}
	return u.align_offset_y(index, space)
}

fn (u &UI) set_size(index int, is_horizontal bool, size f32) {
	if is_horizontal {
		u.elements[index].w = size
		return
	}
	u.elements[index].h = size
}

fn (u &UI) get_size(index int, is_horizontal bool) f32 {
	if is_horizontal {
		return u.elements[index].w
	}
	return u.elements[index].h
}

// element_rect returns solved rectangle of element declared with `id`, or a "zero" `RectF`.
pub fn (u &UI) element_rect(id string) RectF {
	for i := 0; i < u.element_count; i++ {
		if u.elements[i].id == id {
			return RectF{
				x: u.elements[i].x
				y: u.elements[i].y
				w: u.elements[i].w
				h: u.elements[i].h
			}
		}
	}
	return RectF{}
}

// is_hovered returns `true` if the pointer is inside solved rectangle of element `id`.
// NOTE: Only to be used after calling `end()`
pub fn (u &UI) is_hovered(id string) bool {
	for i := 0; i < u.element_count; i++ {
		if u.elements[i].id != id {
			continue
		}
		return u.is_pointer_inside(i)
	}
	return false
}

// is_clicked returns `true` if left button is pressed during the frame while hovering element `id` (edge *inclusive*).
pub fn (u &UI) is_clicked(id string) bool {
	return u.is_pointer_down && !u.was_pointer_down && u.is_hovered(id)
}

// set_painter sets `painter`.
// NOTE: This can be useful for measuring text of elements using font and device of the painter
pub fn (u &UI) set_painter(painter &paint.Painter) {
	u.painter = painter
}

// text_width returns the width of `text` at line height `size` in pixels.
pub fn (u &UI) text_width(text string, size f32) f32 {
	if u.painter != nil {
		return u.painter.text_width(text, size: size)
	}
	count := 0
	index := 0
	for index < int(text.len) {
		index += text[index].utf8_char_len()
		count++
	}
	return f32(count) * size / 2.0
}

// is_active returns `true` if left button is pressed on `id` and stay pressed.
// is_active can be used for when the mouse pointer e.g. leaves `id` but button is still pressed to handle
// elements like sliders and other types of drag controls.
// NOTE: Only to be used after calling `end()`
pub fn (u &UI) is_active(id string) bool {
	return u.active_id.len > 0 && u.active_id == id
}

// pointer_relative_x returns the pointer x relative to element `id`.
// 0.0 for left edge
// 1.0 for right edge
// NOTE: value is clamped between 0.0..1.0
pub fn (u &UI) pointer_relative_x(id string) f32 {
	rect :: u.element_rect(id)
	return clamp_fraction(if rect.w > 0.0 { (u.pointer_x - rect.x) / rect.w } else { f32(0.0) })
}

// pointer_relative_y returns the pointer y relative to element `id`.
// 0.0 for top edge
// 1.0 for bottom edge
// NOTE: value is clamped between 0.0..1.0
pub fn (u &UI) pointer_relative_y(id string) f32 {
	rect :: u.element_rect(id)
	return clamp_fraction(if rect.h > 0.0 { (u.pointer_y - rect.y) / rect.h } else { f32(0.0) })
}

fn clamp_fraction(x f32) f32 {
	return if x < 0.0 {
		f32(0.0)
	} else if x > 1.0 {
		f32(1.0)
	} else {
		x
	}
}

// top_id returns `id` of topmost element with `id` under the pointer, or `''`.
// NOTE: elements declared after is drawed on top
pub fn (u &UI) top_id() string {
	for i := u.element_count - 1; i >= 0; i-- {
		if u.elements[i].id.len == 0 {
			continue
		}
		if u.is_pointer_inside(i) {
			return u.elements[i].id
		}
	}
	return ''
}

fn (u &UI) is_pointer_inside(index int) bool {
	element :: u.elements[index]
	return u.pointer_x >= element.x && u.pointer_y >= element.y && u.pointer_x < element.x + element.w && u.pointer_y < element.y + element.h
}

// draw draws the UI using current `painter`.
// NOTE: draw needs to be called between `begin` and `end` of `painter`
pub fn (u &UI) draw(painter &paint.Painter) {
	for i := 0; i < u.element_count; i++ {
		element :: u.elements[i]
		has_fill :: element.color.a > 0
		has_border :: element.border > 0.0 && element.border_color.a > 0
		if has_fill || has_border {
			painter.set_brush(if has_fill { paint.Brush{color: element.color} } else { paint.Brush{style: .none} })
			painter.set_pen(if has_border {
				paint.Pen{color: element.border_color, width: int(element.border)}
			} else {
				paint.Pen{style: .none}
			})
			painter.draw_rect(int(element.x), int(element.y), int(element.w), int(element.h))
		}
		if element.text.len > 0 {
			u.draw_element_text(painter, element)
		}
	}
}

fn (u &UI) draw_element_text(painter &paint.Painter, element Element) {
	width :: u.text_width(element.text, element.text_size)
	inner_x :: element.x + element.padding.left
	inner_w :: element.w - element.padding.left - element.padding.right
	inner_y :: element.y + element.padding.top
	inner_h :: element.h - element.padding.top - element.padding.bottom
	x :: match element.align_x {
		.left { inner_x }
		.center { inner_x + (inner_w - width) / 2.0 }
		.right { inner_x + inner_w - width }
	}
	y :: match element.align_y {
		.top { inner_y }
		.center { inner_y + (inner_h - element.text_size) / 2.0 }
		.bottom { inner_y + inner_h - element.text_size }
	}
	painter.set_pen_color(if element.text_color.a > 0 { element.text_color } else { gfx.rgb(255, 255, 255) })
	painter.draw_text(int(x + 0.5), int(y + 0.5), element.text, size: element.text_size)
}
