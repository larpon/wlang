// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub c_default_type :: 'application/octet-stream'
pub c_ext_len_max :: 24 // max length any extension can be in `db.txt`

pub struct Type {
	source       string // `iana`, `apache` or `nginx` or empty if unknown
	extensions   string // space separated file name extensions
	compressible bool
	charset      string // default charset, can be empty
}

// type_of returns the MIME type for lower case file name extension `ext` (dot excluded), or an empty string.
pub fn type_of(ext string) string {
	i :: find_sorted(&c_db.exts[0], c_db.exts.len, ext)
	return if i < 0 { '' } else { c_db.types[c_db.ext_type_indexes[i]] }
}

// content_type_of returns the `Content-Type` value for `mime_type`, or an empty string if `mime_type` is unknown.
pub fn content_type_of(mime_type string) string {
	i :: find_sorted(&c_db.types[0], c_db.types.len, mime_type)
	return if i < 0 { '' } else { c_db.type_content_types[i] }
}

// exists returns `true` if `mime_type` exists in W's known MIME types.
pub fn exists(mime_type string) bool {
	return find_sorted(&c_db.types[0], c_db.types.len, mime_type) >= 0
}

// default_ext returns the first file name extension of `mime_type`, or an empty string.
pub fn default_ext(mime_type string) string {
	i :: find_sorted(&c_db.types[0], c_db.types.len, mime_type)
	if i < 0 {
		return ''
	}
	exts :: c_db.type_exts[i]
	end := 0
	for end < int(exts.len) && exts.at(end) != u8(` `) {
		end++
	}
	return raw_str(exts.str, end)
}

// find_type returns the description of `mime_type`, or `none`.
pub fn find_type(mime_type string) ?Type {
	i :: find_sorted(&c_db.types[0], c_db.types.len, mime_type)
	if i < 0 {
		return none
	}
	return Type{
		source:       c_db.type_sources[i]
		extensions:   c_db.type_exts[i]
		compressible: c_db.type_compressible[i]
		charset:      c_db.type_charsets[i]
	}
}

// find_sorted returns the index of `key` in the `n` sorted strings at `items`, or `-1`.
fn find_sorted(items &string, n int, key string) int {
	lo := 0
	hi := n - 1
	for lo <= hi {
		mid :: (lo + hi) / 2
		cmp :: compare_bytes(items[mid], key)
		if cmp == 0 {
			return mid
		}
		if cmp < 0 {
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return -1
}

// raw_str returns `n` bytes at `p` as a `string`.
// NOTE: memory of the returned string is *borrowed*
fn raw_str(p &u8, n int) string {
	return string{
		str: p
		len: u32(n)
	}
}

fn compare_bytes(a string, b string) int {
	n :: if a.len < b.len { int(a.len) } else { int(b.len) }
	for i in 0..n {
		if a.at(i) != b.at(i) {
			return if a.at(i) < b.at(i) { -1 } else { 1 }
		}
	}
	return int(a.len) - int(b.len)
}

$load './db.w'
