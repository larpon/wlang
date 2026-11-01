// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE
// See examples/ports/v/LICENCE
$import encoding.utf8.validate as impl

// validate_str reports if str consists of valid UTF-8 runes
pub fn validate_str(str string) bool {
	return impl.utf8_string(str)
}

// validate reports if data consists of valid UTF-8 runes
pub fn validate(data &u8, len int) bool {
	return impl.utf8_data(data, len)
}
