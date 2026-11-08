// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

c_method_len_max :: 17 // longest method (`UPDATEREDIRECTREF`)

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
	acl
	baseline_control
	bind
	checkin
	checkout
	copy
	label
	link
	lock
	merge
	mkactivity
	mkcalendar
	mkcol
	mkredirectref
	mkworkspace
	move
	orderpatch
	pri
	propfind
	proppatch
	rebind
	report
	search
	unbind
	uncheckout
	unlink
	unlock
	update
	updateredirectref
	version_control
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
		.acl { 'ACL' }
		.baseline_control { 'BASELINE-CONTROL' }
		.bind { 'BIND' }
		.checkin { 'CHECKIN' }
		.checkout { 'CHECKOUT' }
		.copy { 'COPY' }
		.label { 'LABEL' }
		.link { 'LINK' }
		.lock { 'LOCK' }
		.merge { 'MERGE' }
		.mkactivity { 'MKACTIVITY' }
		.mkcalendar { 'MKCALENDAR' }
		.mkcol { 'MKCOL' }
		.mkredirectref { 'MKREDIRECTREF' }
		.mkworkspace { 'MKWORKSPACE' }
		.move { 'MOVE' }
		.orderpatch { 'ORDERPATCH' }
		.pri { 'PRI' }
		.propfind { 'PROPFIND' }
		.proppatch { 'PROPPATCH' }
		.rebind { 'REBIND' }
		.report { 'REPORT' }
		.search { 'SEARCH' }
		.unbind { 'UNBIND' }
		.uncheckout { 'UNCHECKOUT' }
		.unlink { 'UNLINK' }
		.unlock { 'UNLOCK' }
		.update { 'UPDATE' }
		.updateredirectref { 'UPDATEREDIRECTREF' }
		.version_control { 'VERSION-CONTROL' }
	}
}

// has_body returns `true` for request methods that usually has a request body.
pub fn (m Method) has_body() bool {
	return m == .post || m == .put || m == .patch
}

// is_safe returns `true` for methods defined as read only.
pub fn (m Method) is_safe() bool {
	return m == .get || m == .head || m == .options || m == .trace || m == .propfind || m == .report || m == .search
}

// parse_method returns `Method` in the first `n` bytes at `p`, or `.unknown`.
pub fn parse_method(p &u8, n int) Method {
	if n < 3 || n > c_method_len_max {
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
	} else if n == 4 {
		if c == u8(`H`) && p[1] == u8(`E`) && p[2] == u8(`A`) && p[3] == u8(`D`) {
			return .head
		}
		if c == u8(`P`) && p[1] == u8(`O`) && p[2] == u8(`S`) && p[3] == u8(`T`) {
			return .post
		}
	}
	return match raw_str(p, n) {
		'DELETE' { .delete }
		'CONNECT' { .connect }
		'OPTIONS' { .options }
		'TRACE' { .trace }
		'PATCH' { .patch }
		'ACL' { .acl }
		'BASELINE-CONTROL' { .baseline_control }
		'BIND' { .bind }
		'CHECKIN' { .checkin }
		'CHECKOUT' { .checkout }
		'COPY' { .copy }
		'LABEL' { .label }
		'LINK' { .link }
		'LOCK' { .lock }
		'MERGE' { .merge }
		'MKACTIVITY' { .mkactivity }
		'MKCALENDAR' { .mkcalendar }
		'MKCOL' { .mkcol }
		'MKREDIRECTREF' { .mkredirectref }
		'MKWORKSPACE' { .mkworkspace }
		'MOVE' { .move }
		'ORDERPATCH' { .orderpatch }
		'PRI' { .pri }
		'PROPFIND' { .propfind }
		'PROPPATCH' { .proppatch }
		'REBIND' { .rebind }
		'REPORT' { .report }
		'SEARCH' { .search }
		'UNBIND' { .unbind }
		'UNCHECKOUT' { .uncheckout }
		'UNLINK' { .unlink }
		'UNLOCK' { .unlock }
		'UPDATE' { .update }
		'UPDATEREDIRECTREF' { .updateredirectref }
		'VERSION-CONTROL' { .version_control }
		else { .unknown }
	}
}
