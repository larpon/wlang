// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

// NOTE: W has no struct embedding, the generators declare these fields themselves
pub struct PRNGBuffer {
	bytes_left int
	buffer     u64
}
