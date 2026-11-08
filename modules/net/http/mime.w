// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import net.http.mime

fn has_upper(p &u8, n int) bool {
	for i in 0..n {
		c :: p[i]
		if c >= u8(`A`) && c <= u8(`Z`) {
			return true
		}
	}
	return false
}

// content_type_of_path returns the `Content-Type` value for path in the first `n` bytes at `p` by extension, or `mime.c_default_type`.
pub fn content_type_of_path(p &u8, n int) string {
	e :: ext_of(p, n)
	if e.len == 0 || e.len > mime.c_ext_len_max {
		return mime.c_default_type
	}
	ext_ptr :: p + e.off
	ext := raw_str(ext_ptr, e.len)
	lowered := [mime.c_ext_len_max]u8{}
	if has_upper(ext_ptr, e.len) {
		for i in 0..e.len {
			lowered[i] = ext_ptr[i].to_lower()
		}
		ext = raw_str(&u8(&lowered), e.len)
	}
	content_type :: mime.content_type_of(mime.type_of(ext))
	return if content_type.len == 0 { mime.c_default_type } else { content_type }
}
