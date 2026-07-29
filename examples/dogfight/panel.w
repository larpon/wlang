// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import sdl
score_box_x :: 5
score_box_y :: 5
score_box_w :: 45
bomb_row_y :: 22

digit_pitch :: 11

fn (a &App) draw_panel() {
	if a.assets.panel.tex == nil {
		return
	}
	a.draw_panel_tex()

	w :: a.world
	left_box :: score_box_x
	right_box :: screen_w - score_box_x - score_box_w
	a.draw_score(left_box, w.scores[side_gb])
	a.draw_score(right_box, w.scores[side_de])

	a.draw_bomb_markers(left_box + 2, w.planes[side_gb].bombs, w.opts.two_bombs)
	a.draw_bomb_markers(right_box + 2, w.planes[side_de].bombs, w.opts.two_bombs)
}

fn (a &App) draw_panel_tex() {
	if a.assets.panel.tex == nil {
		return
	}
	dst :: sdl.FRect{
		x: 0.0
		y: f32(view_h)
		w: f32(screen_w)
		h: f32(panel_h)
	}
	sdl.render_texture(a.ren, a.assets.panel.tex, nil, &dst)
}

// draw_score draws the four figure score on the panel.
fn (a &App) draw_score(box_x int, score int) {
	if a.assets.icons.len < 10 {
		return
	}
	v := score
	if v < 0 {
		v = 0
	}
	// Rightmost figure first
	for i := 3; i >= 0; i-- {
		d :: v % 10
		v = v / 10
		x :: f32(box_x + 1 + i * digit_pitch)
		a.assets.draw_icon(a.ren, icon_digit + d, x, f32(view_h + score_box_y + 1))
	}
}

// draw_bomb_markers draws the bombs on the panel that shows how many bombs are left for each plane.
fn (a &App) draw_bomb_markers(x int, bombs int, limited bool) {
	y :: f32(view_h + bomb_row_y)
	a.assets.draw_icon(a.ren, icon_bomb_row, f32(x), y)
	if !limited {
		return
	}
	for slot := bombs; slot < bombs_per_plane; slot++ {
		a.assets.draw_icon(a.ren, icon_bomb_blank, f32(x + slot * bomb_marker_pitch), y)
	}
}
