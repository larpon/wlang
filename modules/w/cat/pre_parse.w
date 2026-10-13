// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Ports the host's `cat/pre_parse.v`.
// NOTE: port: no parallel pre-parse cache (the host's `-no-parallel` path)

@[params]
pub struct PreParseConfig {
	include_builtin bool
}

// pre_parse prepares the CAT before the program is parsed.
pub fn (c &Cat) pre_parse(config PreParseConfig) ! {
	if config.include_builtin {
		c.include_builtin()!
	}
}
