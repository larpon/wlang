// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum Status {
	continue_               = 100
	switching_protocols     = 101
	ok                      = 200
	created                 = 201
	accepted                = 202
	no_content              = 204
	partial_content         = 206
	moved_permanently       = 301
	found                   = 302
	see_other               = 303
	not_modified            = 304
	temporary_redirect      = 307
	permanent_redirect      = 308
	bad_request             = 400
	unauthorized            = 401
	forbidden               = 403
	not_found               = 404
	method_not_allowed      = 405
	not_acceptable          = 406
	request_timeout         = 408
	conflict                = 409
	gone                    = 410
	length_required         = 411
	payload_too_large       = 413
	uri_too_long            = 414
	unsupported_media_type  = 415
	range_not_satisfiable   = 416
	expectation_failed      = 417
	im_a_teapot             = 418 // RFC 2324, reserved by RFC 9110 15.5.19
	unprocessable_content   = 422
	upgrade_required        = 426
	too_many_requests       = 429
	header_fields_too_large = 431
	internal_server_error   = 500
	not_implemented         = 501
	bad_gateway             = 502
	service_unavailable     = 503
	gateway_timeout         = 504
	version_not_supported   = 505
}

// code returns the numeric form of `s`.
pub fn (s Status) code() int {
	return int(s)
}

pub fn (s Status) reason() string {
	return match s {
		.continue_ { 'Continue' }
		.switching_protocols { 'Switching Protocols' }
		.ok { 'OK' }
		.created { 'Created' }
		.accepted { 'Accepted' }
		.no_content { 'No Content' }
		.partial_content { 'Partial Content' }
		.moved_permanently { 'Moved Permanently' }
		.found { 'Found' }
		.see_other { 'See Other' }
		.not_modified { 'Not Modified' }
		.temporary_redirect { 'Temporary Redirect' }
		.permanent_redirect { 'Permanent Redirect' }
		.bad_request { 'Bad Request' }
		.unauthorized { 'Unauthorized' }
		.forbidden { 'Forbidden' }
		.not_found { 'Not Found' }
		.method_not_allowed { 'Method Not Allowed' }
		.not_acceptable { 'Not Acceptable' }
		.request_timeout { 'Request Timeout' }
		.conflict { 'Conflict' }
		.gone { 'Gone' }
		.length_required { 'Length Required' }
		.payload_too_large { 'Payload Too Large' }
		.uri_too_long { 'URI Too Long' }
		.unsupported_media_type { 'Unsupported Media Type' }
		.range_not_satisfiable { 'Range Not Satisfiable' }
		.expectation_failed { 'Expectation Failed' }
		.im_a_teapot { "I'm a teapot" }
		.unprocessable_content { 'Unprocessable Content' }
		.upgrade_required { 'Upgrade Required' }
		.too_many_requests { 'Too Many Requests' }
		.header_fields_too_large { 'Request Header Fields Too Large' }
		.internal_server_error { 'Internal Server Error' }
		.not_implemented { 'Not Implemented' }
		.bad_gateway { 'Bad Gateway' }
		.service_unavailable { 'Service Unavailable' }
		.gateway_timeout { 'Gateway Timeout' }
		.version_not_supported { 'HTTP Version Not Supported' }
	}
}

// has_body returns `false` for status responses that does not have a body.
pub fn (s Status) has_body() bool {
	c :: int(s)
	if c >= 100 && c < 200 {
		return false
	}
	return c != 204 && c != 304
}

// status_of returns the `Status` with the numeric code `code`, or `none` (if e.g. module has none).
pub fn status_of(code int) ?Status {
	return match code {
		100 { .continue_ }
		101 { .switching_protocols }
		200 { .ok }
		201 { .created }
		202 { .accepted }
		204 { .no_content }
		206 { .partial_content }
		301 { .moved_permanently }
		302 { .found }
		303 { .see_other }
		304 { .not_modified }
		307 { .temporary_redirect }
		308 { .permanent_redirect }
		400 { .bad_request }
		401 { .unauthorized }
		403 { .forbidden }
		404 { .not_found }
		405 { .method_not_allowed }
		406 { .not_acceptable }
		408 { .request_timeout }
		409 { .conflict }
		410 { .gone }
		411 { .length_required }
		413 { .payload_too_large }
		414 { .uri_too_long }
		415 { .unsupported_media_type }
		416 { .range_not_satisfiable }
		417 { .expectation_failed }
		418 { .im_a_teapot }
		422 { .unprocessable_content }
		426 { .upgrade_required }
		429 { .too_many_requests }
		431 { .header_fields_too_large }
		500 { .internal_server_error }
		501 { .not_implemented }
		502 { .bad_gateway }
		503 { .service_unavailable }
		504 { .gateway_timeout }
		505 { .version_not_supported }
		else { none }
	}
}
