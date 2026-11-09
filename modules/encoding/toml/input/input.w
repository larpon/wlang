// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

// Config configures input to the toml module.
// Only one of the fields `text` and `file_path` is allowed to be set at time of configuration.
pub struct Config {
	text      string // TOML text
	file_path string // '/path/to/file.toml'
}

// read_input returns either `Config.text` or the file contents of `Config.file_path`,
// depending on which one is not empty.
pub fn (c &Config) read_input(a mem.Allocator) !string {
	if c.file_path != '' && c.text != '' {
		return error('toml.input.Config.read_input Config should contain only one of the fields `file_path` OR `text` filled out'@error)
	}
	if c.file_path == '' && c.text == '' {
		return ''
	}
	if c.text != '' {
		return c.text
	}
	text := os.read_file(c.file_path, a) or {
		return error('toml.input.Config.read_input could not read "${c.file_path}": "${err.msg()}"'@error)
	}
	return text
}
