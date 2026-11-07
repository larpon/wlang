// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum Method {
	unknown
	get
	head
	post
	put
	delete
	connect
	options
	trace
	patch
}

pub fn (m Method) name() string {
	return match m {
		.unknown { '' }
		.get { 'GET' }
		.head { 'HEAD' }
		.post { 'POST' }
		.put { 'PUT' }
		.delete { 'DELETE' }
		.connect { 'CONNECT' }
		.options { 'OPTIONS' }
		.trace { 'TRACE' }
		.patch { 'PATCH' }
	}
}

// has_body returns `true` for request methods that usually has a request body.
pub fn (m Method) has_body() bool {
	return m == .post || m == .put || m == .patch
}

// is_safe returns `true` for methods defined as read only.
pub fn (m Method) is_safe() bool {
	return m == .get || m == .head || m == .options || m == .trace
}

// parse_method returns `Method` in the first `n` bytes at `p`, or `.unknown`.
pub fn parse_method(p &u8, n int) Method {
	if n < 3 || n > 7 {
		return .unknown
	}
	c :: p[0]
	if n == 3 {
		if c == u8(`G`) && p[1] == u8(`E`) && p[2] == u8(`T`) {
			return .get
		}
		if c == u8(`P`) && p[1] == u8(`U`) && p[2] == u8(`T`) {
			return .put
		}
		return .unknown
	}
	if n == 4 {
		if c == u8(`H`) && p[1] == u8(`E`) && p[2] == u8(`A`) && p[3] == u8(`D`) {
			return .head
		}
		if c == u8(`P`) && p[1] == u8(`O`) && p[2] == u8(`S`) && p[3] == u8(`T`) {
			return .post
		}
		return .unknown
	}
	rest :: raw_str(p, n)
	return match rest {
		'PATCH' { .patch }
		'TRACE' { .trace }
		'DELETE' { .delete }
		'OPTIONS' { .options }
		'CONNECT' { .connect }
		else { .unknown }
	}
}
