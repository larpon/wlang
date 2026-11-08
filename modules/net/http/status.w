// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum Status {
	continue_                       = 100
	switching_protocols             = 101
	processing                      = 102
	early_hints                     = 103
	ok                              = 200
	created                         = 201
	accepted                        = 202
	non_authoritative_information   = 203
	no_content                      = 204
	reset_content                   = 205
	partial_content                 = 206
	multi_status                    = 207
	already_reported                = 208
	im_used                         = 226
	multiple_choices                = 300
	moved_permanently               = 301
	found                           = 302
	see_other                       = 303
	not_modified                    = 304
	use_proxy                       = 305
	switch_proxy                    = 306 // unused since RFC 7231
	temporary_redirect              = 307
	permanent_redirect              = 308
	bad_request                     = 400
	unauthorized                    = 401
	payment_required                = 402
	forbidden                       = 403
	not_found                       = 404
	method_not_allowed              = 405
	not_acceptable                  = 406
	proxy_authentication_required   = 407
	request_timeout                 = 408
	conflict                        = 409
	gone                            = 410
	length_required                 = 411
	precondition_failed             = 412
	payload_too_large               = 413
	uri_too_long                    = 414
	unsupported_media_type          = 415
	range_not_satisfiable           = 416
	expectation_failed              = 417
	im_a_teapot                     = 418 // RFC 2324, reserved by RFC 9110 15.5.19
	misdirected_request             = 421
	unprocessable_content           = 422
	locked                          = 423
	failed_dependency               = 424
	too_early                       = 425
	upgrade_required                = 426
	precondition_required           = 428
	too_many_requests               = 429
	header_fields_too_large         = 431
	unavailable_for_legal_reasons   = 451
	client_closed_request           = 499 // nginx, not in RFC 9110
	internal_server_error           = 500
	not_implemented                 = 501
	bad_gateway                     = 502
	service_unavailable             = 503
	gateway_timeout                 = 504
	version_not_supported           = 505
	variant_also_negotiates         = 506
	insufficient_storage            = 507
	loop_detected                   = 508
	bandwidth_limit_exceeded        = 509 // Apache, not in RFC 9110
	not_extended                    = 510
	network_authentication_required = 511
}

// code returns the numeric form of `s`.
pub fn (s Status) code() int {
	return int(s)
}

pub fn (s Status) reason() string {
	return match s {
		.continue_ { 'Continue' }
		.switching_protocols { 'Switching Protocols' }
		.processing { 'Processing' }
		.early_hints { 'Early Hints' }
		.ok { 'OK' }
		.created { 'Created' }
		.accepted { 'Accepted' }
		.non_authoritative_information { 'Non-Authoritative Information' }
		.no_content { 'No Content' }
		.reset_content { 'Reset Content' }
		.partial_content { 'Partial Content' }
		.multi_status { 'Multi-Status' }
		.already_reported { 'Already Reported' }
		.im_used { 'IM Used' }
		.multiple_choices { 'Multiple Choices' }
		.moved_permanently { 'Moved Permanently' }
		.found { 'Found' }
		.see_other { 'See Other' }
		.not_modified { 'Not Modified' }
		.use_proxy { 'Use Proxy' }
		.switch_proxy { 'Switch Proxy' }
		.temporary_redirect { 'Temporary Redirect' }
		.permanent_redirect { 'Permanent Redirect' }
		.bad_request { 'Bad Request' }
		.unauthorized { 'Unauthorized' }
		.payment_required { 'Payment Required' }
		.forbidden { 'Forbidden' }
		.not_found { 'Not Found' }
		.method_not_allowed { 'Method Not Allowed' }
		.not_acceptable { 'Not Acceptable' }
		.proxy_authentication_required { 'Proxy Authentication Required' }
		.request_timeout { 'Request Timeout' }
		.conflict { 'Conflict' }
		.gone { 'Gone' }
		.length_required { 'Length Required' }
		.precondition_failed { 'Precondition Failed' }
		.payload_too_large { 'Payload Too Large' }
		.uri_too_long { 'URI Too Long' }
		.unsupported_media_type { 'Unsupported Media Type' }
		.range_not_satisfiable { 'Range Not Satisfiable' }
		.expectation_failed { 'Expectation Failed' }
		.im_a_teapot { "I'm a teapot" }
		.misdirected_request { 'Misdirected Request' }
		.unprocessable_content { 'Unprocessable Content' }
		.locked { 'Locked' }
		.failed_dependency { 'Failed Dependency' }
		.too_early { 'Too Early' }
		.upgrade_required { 'Upgrade Required' }
		.precondition_required { 'Precondition Required' }
		.too_many_requests { 'Too Many Requests' }
		.header_fields_too_large { 'Request Header Fields Too Large' }
		.unavailable_for_legal_reasons { 'Unavailable For Legal Reasons' }
		.client_closed_request { 'Client Closed Request' }
		.internal_server_error { 'Internal Server Error' }
		.not_implemented { 'Not Implemented' }
		.bad_gateway { 'Bad Gateway' }
		.service_unavailable { 'Service Unavailable' }
		.gateway_timeout { 'Gateway Timeout' }
		.version_not_supported { 'HTTP Version Not Supported' }
		.variant_also_negotiates { 'Variant Also Negotiates' }
		.insufficient_storage { 'Insufficient Storage' }
		.loop_detected { 'Loop Detected' }
		.bandwidth_limit_exceeded { 'Bandwidth Limit Exceeded' }
		.not_extended { 'Not Extended' }
		.network_authentication_required { 'Network Authentication Required' }
	}
}

// is_success returns `true` for a `2xx` status.
pub fn (s Status) is_success() bool {
	return int(s) >= 200 && int(s) < 300
}

// is_redirect returns `true` for a `3xx` status.
pub fn (s Status) is_redirect() bool {
	return int(s) >= 300 && int(s) < 400
}

// is_error returns `true` for a `4xx` or `5xx` status.
pub fn (s Status) is_error() bool {
	return int(s) >= 400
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
		102 { .processing }
		103 { .early_hints }
		200 { .ok }
		201 { .created }
		202 { .accepted }
		203 { .non_authoritative_information }
		204 { .no_content }
		205 { .reset_content }
		206 { .partial_content }
		207 { .multi_status }
		208 { .already_reported }
		226 { .im_used }
		300 { .multiple_choices }
		301 { .moved_permanently }
		302 { .found }
		303 { .see_other }
		304 { .not_modified }
		305 { .use_proxy }
		306 { .switch_proxy }
		307 { .temporary_redirect }
		308 { .permanent_redirect }
		400 { .bad_request }
		401 { .unauthorized }
		402 { .payment_required }
		403 { .forbidden }
		404 { .not_found }
		405 { .method_not_allowed }
		406 { .not_acceptable }
		407 { .proxy_authentication_required }
		408 { .request_timeout }
		409 { .conflict }
		410 { .gone }
		411 { .length_required }
		412 { .precondition_failed }
		413 { .payload_too_large }
		414 { .uri_too_long }
		415 { .unsupported_media_type }
		416 { .range_not_satisfiable }
		417 { .expectation_failed }
		418 { .im_a_teapot }
		421 { .misdirected_request }
		422 { .unprocessable_content }
		423 { .locked }
		424 { .failed_dependency }
		425 { .too_early }
		426 { .upgrade_required }
		428 { .precondition_required }
		429 { .too_many_requests }
		431 { .header_fields_too_large }
		451 { .unavailable_for_legal_reasons }
		499 { .client_closed_request }
		500 { .internal_server_error }
		501 { .not_implemented }
		502 { .bad_gateway }
		503 { .service_unavailable }
		504 { .gateway_timeout }
		505 { .version_not_supported }
		506 { .variant_also_negotiates }
		507 { .insufficient_storage }
		508 { .loop_detected }
		509 { .bandwidth_limit_exceeded }
		510 { .not_extended }
		511 { .network_authentication_required }
		else { none }
	}
}
