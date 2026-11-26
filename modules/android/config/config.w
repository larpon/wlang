// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

c_density_medium :: 160 // ACONFIGURATION_DENSITY_MEDIUM, dpi of scale 1.0

// Config is the device configuration of the activity.
pub struct Config {
	density     int = c_density_medium // screen dpi
	sdk_version int // API level, `0` on other platforms
	language    [2]u8 // ISO 639-1 code like `en`, zeros if unknown
	country     [2]u8 // ISO 3166-1 code like `US`, zeros if unknown
}

// density_scale returns screen pixels per density independent pixel (`density / 160`).
pub fn (c &Config) density_scale() f32 {
	return f32(c.density) / f32(c_density_medium)
}

// locale returns `language-country` like `en-US`, `language` if country is unknown or an empty string.
pub fn (c &Config) locale(a mem.Allocator) string {
	text := [5]u8{c.language[0], c.language[1], `-`, c.country[0], c.country[1]}
	text_len :: if c.language[0] == u8(0) {
		0
	} else if c.country[0] == u8(0) {
		2
	} else {
		5
	}
	view :: string{
		str: &text[0]
		len: u32(text_len)
	}
	return view.clone(a)
}

$if @os.android {
	$load './config_android.w'
} $else {
	pub fn current() Config {
		return Config{}
	}
}
