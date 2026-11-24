// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import sdl
$import strings
$load './tools/amiga.w'

// Hunks of `Dogfight v1.1` Amiga exe / load file
enum HunkDF {
	sprites    = 8
	icons      = 9
	sound      = 10
	background = 11
	panel      = 13
}

fn (h HunkDF) int() int {
	return int(h)
}

assets_format :: 1
assets_magic :: 'DFA1'

// put_u16 appends `v` *big endian* (Amiga stores everything BE)
fn put_u16(sb strings.Builder, v int) {
	sb.write_byte(u8((v >> 8) & 0xff))
	sb.write_byte(u8(v & 0xff))
}

// put_u32 appends `v` *big endian*
fn put_u32(sb strings.Builder, v int) {
	sb.write_byte(u8((v >> 24) & 0xff))
	sb.write_byte(u8((v >> 16) & 0xff))
	sb.write_byte(u8((v >> 8) & 0xff))
	sb.write_byte(u8(v & 0xff))
}

// put_palette appends a color count + 4 bytes (red, green, blue, alpha) per color to `sb`.
fn put_palette(sb strings.Builder, pal []u8) {
	put_u16(sb, int(pal.len) / 4)
	sb.write_bytes(pal)
}

fn put_picture(sb strings.Builder, p Picture) {
	put_u16(sb, p.w)
	put_u16(sb, p.h)
	sb.write_bytes(p.px)
}

fn put_bank(sb strings.Builder, bank Bank) {
	n :: int(bank.images.len)
	put_u16(sb, n)
	for i := 0; i < n; i++ {
		im :: bank.images[i]
		put_u16(sb, im.w)
		put_u16(sb, im.h)
		put_u16(sb, im.hot_x)
		put_u16(sb, im.hot_y)
	}
	for i := 0; i < n; i++ {
		sb.write_bytes(bank.images[i].px)
	}
}

fn extract_assets(archive []u8) !string {
	exe := lha_entry(archive, 'Dogfight v1.1')!

	// Sprite bank contains the game's palette
	// There's also palettes for each packed screen? Not sure those are used by the Amiga version?
	sprites := read_sprite_bank(hunk_bytes(exe, HunkDF.sprites.int())!)!
	icons := read_sprite_bank(hunk_bytes(exe, HunkDF.icons.int())!)!
	background := read_pacpic(hunk_bytes(exe, HunkDF.background.int())!)!
	panel := read_pacpic(hunk_bytes(exe, HunkDF.panel.int())!)!
	sound := hunk_bytes(exe, HunkDF.sound.int())!

	sb := strings.new_builder(400000)
	defer {
		exe.free()
		sound.free()
		sb.free()
	}
	sb.write_string(assets_magic)
	put_palette(sb, sprites.palette)
	put_palette(sb, panel.palette)
	put_picture(sb, background)
	put_picture(sb, panel)
	put_bank(sb, sprites)
	put_bank(sb, icons)
	// 16 byte AMOS header ?? should not be part of audio
	samples :: int(sound.len) - amos_bank_data
	put_u32(sb, samples)
	sb.write_ptr(&u8(sound.data) + amos_bank_data, samples)

	free_bank(&sprites)
	free_bank(&icons)
	free_picture(&background)
	free_picture(&panel)
	return sb.clone()
}

fn cache_path(archive_len int) string {
	dir :: os.join_path_single(os.w_tmp_dir(), 'dogfight-assets')
	os.mkdir_all(dir) or {}
	return os.join_path_single(dir, 'assets-v${assets_format}-${archive_len}.blob')
}

fn archive_file() string {
	return '${@code.root}/Dogfight11.lha'
}

fn build_assets() string {
	archive_path :: archive_file()
	archive := os.read_bytes(archive_path) or {
		eprintln('dogfight: can not read ${archive_path}: ${err.msg()}')
		return ''
	}
	path :: cache_path(int(archive.len))
	cached :: os.read_bytes(path) or { []u8{} }
	if cached.len > 4 {
		archive.free()
		// TODO: miserable way to handover a buffer directly... Copying is ~6s of compile time with the VM on all builds :(
		// This should be returned as []u8 anyway, can not remember if this was a W bug ... *sigh*
		return string{
			str: &u8(cached.data)
			len: u32(cached.len)
		}
	}
	eprintln('dogfight: extracting the original assets from "${archive_path}" to "${path}"')
	blob := extract_assets(archive) or {
		eprintln('dogfight: ${err.msg()}')
		return ''
	}
	archive.free()
	os.write_file(path, blob) or { eprintln('dogfight: can not cache to ${path}: ${err.msg()}') }
	eprintln('dogfight: ${blob.len} bytes of assets')
	return blob
}

// Pack the original asset into this executable (W comptime rocks!)
packed_assets :: $run build_assets()

struct AssetReader {
	at int
}

fn (r &AssetReader) read_u8() u8 {
	v :: packed_assets[r.at]
	r.at = r.at + 1
	return v
}

fn (r &AssetReader) read_u16() int {
	hi :: int(r.read_u8())
	return (hi << 8) | int(r.read_u8())
}

fn (r &AssetReader) read_u32() int {
	hi :: r.read_u16()
	return (hi << 16) | r.read_u16()
}

fn (r &AssetReader) read_palette() []u8 {
	n :: r.read_u16() * 4
	pal := []u8{len: n}
	for i := 0; i < n; i++ {
		pal[i] = r.read_u8()
	}
	return pal
}

fn (r &AssetReader) read_pixels(n int) &u8 {
	px :: &u8(packed_assets.str) + r.at
	r.at = r.at + n
	return px
}

water_cycle_at :: 28
water_cycle_len :: 4

fn rotate_palette(pal []u8, at int, n int, by int) []u8 {
	out := []u8{len: pal.len}
	for i := 0; i < int(pal.len); i++ {
		out[i] = pal[i]
	}
	for i := 0; i < n; i++ {
		src :: at + (((i + by) % n) + n) % n
		for k := 0; k < 4; k++ {
			out[(at + i) * 4 + k] = pal[src * 4 + k]
		}
	}
	return out
}

fn (r &AssetReader) read_background(ren &sdl.Renderer, palette []u8) []Sprite {
	w :: r.read_u16()
	h :: r.read_u16()
	px :: r.read_pixels(w * h)
	out := []Sprite{}
	for f := 0; f < water_cycle_len; f++ {
		pal := rotate_palette(palette, water_cycle_at, water_cycle_len, f)
		out << upload_indices(ren, w, h, px, pal, sky_key_index)
		pal.free()
	}
	return out
}

fn (r &AssetReader) read_picture(ren &sdl.Renderer, palette []u8, key int) Sprite {
	w :: r.read_u16()
	h :: r.read_u16()
	return upload_indices(ren, w, h, r.read_pixels(w * h), palette, key)
}

fn (r &AssetReader) read_bank(ren &sdl.Renderer, palette []u8, hot &[]int) []Sprite {
	n :: r.read_u16()
	ws := []int{len: n}
	hs := []int{len: n}
	for i := 0; i < n; i++ {
		ws[i] = r.read_u16()
		hs[i] = r.read_u16()
		hot << r.read_u16()
		hot << r.read_u16()
	}
	out := []Sprite{len: n}
	for i := 0; i < n; i++ {
		out[i] = make_sprite(ren, ws[i], hs[i], r.read_pixels(ws[i] * hs[i]), palette)
	}
	ws.free()
	hs.free()
	return out
}

struct Assets {
	sprites        []Sprite
	icons          []Sprite
	sprite_hot     []int
	icon_hot       []int
	background     []Sprite // one per water cycle step
	panel          Sprite
	samples        []u8
	screen_palette []u8
	panel_palette  []u8
	ready          bool
}

fn new_assets() &Assets {
	return &Assets{
		sprites:        []Sprite{}
		icons:          []Sprite{}
		sprite_hot:     []int{}
		icon_hot:       []int{}
		background:     []Sprite{}
		panel:          no_sprite()
		samples:        []u8{}
		screen_palette: []u8{}
		panel_palette:  []u8{}
		ready:          false
	}
}

fn (a &Assets) load(ren &sdl.Renderer) bool {
	if a.ready {
		return true
	}
	if int(packed_assets.len) < 8 || packed_assets.substr(0, 4) != assets_magic {
		eprintln('dogfight: missing original assets? Is it not packaged? See assets.w')
		return false
	}
	r := AssetReader{
		at: 4
	}
	a.screen_palette = r.read_palette()
	a.panel_palette = r.read_palette()
	a.background = r.read_background(ren, a.screen_palette)
	a.panel = r.read_picture(ren, a.panel_palette, no_key)
	a.sprites = r.read_bank(ren, a.screen_palette, &a.sprite_hot)
	a.icons = r.read_bank(ren, a.panel_palette, &a.icon_hot)
	n :: r.read_u32()
	bank :: []u8{len: n}
	mem.memcpy(bank.data, &void(r.read_pixels(n)), isize(n))
	a.samples = bank
	a.ready = true
	return true
}

fn (a &Assets) free() {
	if a.ready {
		for i := 0; i < a.sprites.len; i++ {
			a.sprites[i].free()
		}
		for i := 0; i < a.icons.len; i++ {
			a.icons[i].free()
		}
		a.sprites.free()
		a.icons.free()
		a.sprite_hot.free()
		a.icon_hot.free()
		a.samples.free()
		a.screen_palette.free()
		a.panel_palette.free()
		for i := 0; i < a.background.len; i++ {
			a.background[i].free()
		}
		a.background.free()
		a.panel.free()
		a.background = []Sprite{}
		a.panel = no_sprite()
		a.ready = false
	}
	context.@allocator.free(&void(a))
}

fn (a &Assets) bob(i int) Sprite {
	if i < 0 || i >= a.sprites.len {
		return no_sprite()
	}
	return a.sprites[i]
}

fn (a &Assets) icon(i int) Sprite {
	if i < 0 || i >= a.icons.len {
		return no_sprite()
	}
	return a.icons[i]
}

fn (a &Assets) bob_hot_x(i int) int {
	if i < 0 || i * 2 + 1 >= a.sprite_hot.len {
		return 0
	}
	return a.sprite_hot[i * 2]
}

fn (a &Assets) bob_hot_y(i int) int {
	if i < 0 || i * 2 + 1 >= a.sprite_hot.len {
		return 0
	}
	return a.sprite_hot[i * 2 + 1]
}

fn (a &Assets) draw_bob(ren &sdl.Renderer, i int, x f32, y f32) {
	s :: a.bob(i)
	if s.tex == nil {
		return
	}
	s.draw(ren, x - f32(a.bob_hot_x(i)), y - f32(a.bob_hot_y(i)))
}

fn (a &Assets) draw_icon(ren &sdl.Renderer, i int, x f32, y f32) {
	s :: a.icon(i)
	if s.tex == nil {
		return
	}
	s.draw(ren, x, y)
}

bob_plane_gb :: 0
bob_plane_de :: 16
plane_frames :: 16

bob_spin_gb :: 32
bob_spin_de :: 39
spin_frames :: 7

bob_trail_smoke :: 46

bob_plane_shadow :: 49

bob_bullet :: 48
bob_bomb :: 80

bob_boom_plane_gb :: 50
bob_boom_plane_de :: 59
boom_plane_frames :: 9

bob_boom_ground :: 68
boom_ground_frames :: 7

bob_hangar_gb :: 75
bob_hangar_de :: 76
bob_tree :: 77
bob_cloud :: 78
bob_haze :: 79

bob_splash :: 81
splash_frames :: 18

bob_zeppelin_gb :: 99
bob_zeppelin_de :: 100
bob_zeppelin_boom :: 101

zeppelin_boom_frames :: 22

bob_sub_gb :: 123
bob_sub_de :: 127
sub_surface_frames :: 4

bob_sub_boom :: 131
sub_boom_frames :: 13

bob_small_boom :: 144
small_boom_frames :: 5

bob_big_boom :: 158
big_boom_frames :: 9

bob_flak :: 153
flak_frames :: 5

bob_aa_gun_gb :: 149
bob_aa_gun_flak_gb :: 150
bob_aa_gun_de :: 151
bob_aa_gun_flak_de :: 152

fn aa_gun_bob(side Side, flak bool) int {
	if side == .gb {
		return if flak { bob_aa_gun_flak_gb } else { bob_aa_gun_gb }
	}
	return if flak { bob_aa_gun_flak_de } else { bob_aa_gun_de }
}

// Amiga (Paula chip) played ~8363 Hz (AMOS default??).
// NOTE: This is a guessed value
sample_rate :: 8363

// For some reason the engine sound is *not* a whole / clean waveform? Maybe we f***ed up extraction, encoding or
// something else... but there is a *crackle* sound towards the end of the engine sound
// (this can also be heard/observed if dumped and opened in a sample editor like Audacity).
sample_engine_at :: 0
sample_engine_len :: 9846

sample_engine_clean :: 7594

sample_engine_loop_at :: 73
sample_engine_loop_len :: 745

sample_gun_at :: 9846
sample_gun_len :: 2038

sample_boom_at :: 11884
sample_boom_len :: 4736

sample_smash_at :: 16620
sample_smash_len :: 10468

fn (a &Assets) background_frame(tick u32, hz f32, back bool) Sprite {
	if a.background.len == 0 {
		return no_sprite()
	}
	n :: a.background.len
	step := int(f32(tick) * tick_dt * hz) % n
	if back {
		step = (n - step) % n
	}
	return a.background[step]
}

fn (a &Assets) sample_signed(i int) int {
	if i < 0 || i >= a.samples.len {
		return 0
	}
	b :: int(a.samples[i])
	if b > 127 {
		return b - 256
	}
	return b
}

// sample_at returns the bank value at `base` + `pos` interpolated between neighbours.
//
// Straight nearest-neighbour reading of a 8363 Hz sample at 22050 turns the engine drone into a buzz.
fn (a &Assets) sample_at(base int, pos f32) f32 {
	i :: int(pos)
	frac :: pos - f32(i)
	lo :: f32(a.sample_signed(base + i))
	hi :: f32(a.sample_signed(base + i + 1))
	return (lo + (hi - lo) * frac) / 128.0
}

// engine_sample reads the engine loop at `pos`.
fn (a &Assets) engine_sample(pos f32) f32 {
	return f32(a.sample_signed(sample_engine_loop_at + int(pos))) / 128.0
}

icon_digit :: 0
icon_amos :: 10

icon_bomb_row :: 11
icon_bomb_blank :: 12
bomb_marker_pitch :: 19

fn boom_plane_bob(side Side) int {
	if side == .gb {
		return bob_boom_plane_gb
	}
	return bob_boom_plane_de
}

fn boom_frames(bob int) int {
	if bob == bob_boom_plane_gb || bob == bob_boom_plane_de {
		return boom_plane_frames
	}
	if bob == bob_zeppelin_boom {
		return zeppelin_boom_frames
	}
	if bob == bob_sub_boom {
		return sub_boom_frames
	}
	if bob == bob_splash {
		return splash_frames
	}
	if bob == bob_big_boom {
		return big_boom_frames
	}
	if bob == bob_small_boom {
		return small_boom_frames
	}
	if bob == bob_flak {
		return flak_frames
	}
	return boom_ground_frames
}

fn (t &Tune) explosion_life_of(bob int) f32 {
	return t.explosion_life * f32(boom_frames(bob)) / f32(boom_ground_frames)
}

fn plane_frame_index(angle f32) int {
	a := -angle
	for a < 0.0 {
		a = a + twopi
	}
	for a >= twopi {
		a = a - twopi
	}
	i :: int(a * f32(plane_frames) / twopi + 0.5)
	if i >= plane_frames {
		return 0
	}
	return i
}

fn plane_bob(side Side, angle f32) int {
	base :: if side == .gb { bob_plane_gb } else { bob_plane_de }
	return base + plane_frame_index(angle)
}

fn spin_bob(side Side, tick u32) int {
	base :: if side == .gb { bob_spin_gb } else { bob_spin_de }
	return base + int((tick / u32(3)) % u32(spin_frames))
}
