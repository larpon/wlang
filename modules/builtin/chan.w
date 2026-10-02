// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum ChanState {
	success
	not_ready // push()/pop() should wait, but no_block was requested
	closed
}
