// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// attributes checks the `key: value` lines of a `$test { ... }` block
$import mem
$import w

// check_test_block_attributes checks the `key: value` lines of a `$test {}` block body.
pub fn check_test_block_attributes(text string, al mem.Allocator) ! {
	keys := []string{@allocator: al}
	for _, line in text.split_into_lines(al) {
		l := strip_test_block_comment(line, al).trim_space(al)
		if l == '' {
			continue
		}
		colon := l.index(':') or { return error('expected `key: value` in `$test {}`, got `${l}`'@error) }
		key := l.substr(0, colon, al).trim_space(al)
		if key != 'backends' && key != 'w_flags' && key != 'os' && key != 'retry' && key != 'skip' && key != 'compare' {
			return error('unknown `$test {}` key `${key}`, use one of backends, w_flags, os, retry, skip, compare'@error)
		}
		if key in keys {
			return error('duplicate `$test {}` key `${key}`'@error)
		}
		keys << key
		check_test_block_attribute(key, l.substr(colon + 1, int(l.len), al).trim_space(al), al)!
	}
}

// check_test_block_attribute checks the value of the `$test {}` key `key`.
fn check_test_block_attribute(key string, value string, al mem.Allocator) ! {
	if key == 'backends' {
		names := value.replace(',', ' ', al).fields(al)
		if names.len == 0 {
			return error('`$test {}` key `backends` expects `vm`, `c` or both'@error)
		}
		for _, name in names {
			if name !in w.c_supported_backends {
				return error('unknown backend `${name}` in `$test {}` key `backends`, use `vm`, `c` or both'@error)
			}
		}
	} else if key == 'retry' {
		if value == '' || !value.contains_only('0123456789') {
			return error('`$test {}` key `retry` expects a non-negative integer, got `${value}`'@error)
		}
	} else if key == 'compare' {
		if value != 'true' && value != 'false' {
			return error('`$test {}` key `compare` expects `true` or `false`, got `${value}`'@error)
		}
	}
}

// strip_test_block_comment returns `line` without its `//` comment.
pub fn strip_test_block_comment(line string, a mem.Allocator) string {
	quote := u8(0)
	for i in 0..int(line.len) {
		c := line.str[i]
		if quote != 0 {
			if c == quote {
				quote = 0
			}
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `/` && i + 1 < line.len && line.str[i + 1] == `/`
			&& (i == 0 || line.str[i - 1] == ` ` || line.str[i - 1] == `\t`) {
			return line.substr(0, i, a)
		}
	}
	return line
}
