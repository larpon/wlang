// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub c_default_mime :: 'application/octet-stream' // content type of a file with an unknown extension

// mime_of returns the content type for lower case file name extension `ext` (dot excluded)
pub fn mime_of(ext string) string {
	return match ext {
		'html', 'htm' { 'text/html; charset=utf-8' }
		'css' { 'text/css; charset=utf-8' }
		'js', 'mjs' { 'text/javascript; charset=utf-8' }
		'json' { 'application/json' }
		'xml' { 'application/xml' }
		'txt', 'md' { 'text/plain; charset=utf-8' }
		'csv' { 'text/csv; charset=utf-8' }
		'svg' { 'image/svg+xml' }
		'png' { 'image/png' }
		'jpg', 'jpeg' { 'image/jpeg' }
		'gif' { 'image/gif' }
		'webp' { 'image/webp' }
		'avif' { 'image/avif' }
		'ico' { 'image/vnd.microsoft.icon' }
		'woff' { 'font/woff' }
		'woff2' { 'font/woff2' }
		'ttf' { 'font/ttf' }
		'otf' { 'font/otf' }
		'pdf' { 'application/pdf' }
		'zip' { 'application/zip' }
		'gz' { 'application/gzip' }
		'wasm' { 'application/wasm' }
		'mp3' { 'audio/mpeg' }
		'mp4' { 'video/mp4' }
		'webm' { 'video/webm' }
		'wav' { 'audio/wav' }
		else { c_default_mime }
	}
}

fn has_upper(p &u8, n int) bool {
	for i in 0..n {
		c :: p[i]
		if c >= u8(`A`) && c <= u8(`Z`) {
			return true
		}
	}
	return false
}

// mime_of_path returns the content type for path in the first `n` bytes at `p` by extension.
pub fn mime_of_path(p &u8, n int) string {
	e :: ext_of(p, n)
	if e.len == 0 || e.len > 5 {
		return c_default_mime
	}
	ext_ptr :: p + e.off
	if !has_upper(ext_ptr, e.len) {
		return mime_of(raw_str(ext_ptr, e.len))
	}
	lowered := [5]u8{}
	for i in 0..e.len {
		lowered[i] = ext_ptr[i].to_lower()
	}
	return mime_of(raw_str(&u8(&lowered), e.len))
}
