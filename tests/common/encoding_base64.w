$import encoding.base64

struct TestPair {
	decoded string
	encoded string
}

man_decoded :: 'Man is distinguished, not only by his reason, but by this singular passion from other animals, which is a lust of the mind, that by a perseverance of delight in the continued and indefatigable generation of knowledge, exceeds the short vehemence of any carnal pleasure.'
man_encoded :: 'TWFuIGlzIGRpc3Rpbmd1aXNoZWQsIG5vdCBvbmx5IGJ5IGhpcyByZWFzb24sIGJ1dCBieSB0aGlzIHNpbmd1bGFyIHBhc3Npb24gZnJvbSBvdGhlciBhbmltYWxzLCB3aGljaCBpcyBhIGx1c3Qgb2YgdGhlIG1pbmQsIHRoYXQgYnkgYSBwZXJzZXZlcmFuY2Ugb2YgZGVsaWdodCBpbiB0aGUgY29udGludWVkIGFuZCBpbmRlZmF0aWdhYmxlIGdlbmVyYXRpb24gb2Yga25vd2xlZGdlLCBleGNlZWRzIHRoZSBzaG9ydCB2ZWhlbWVuY2Ugb2YgYW55IGNhcm5hbCBwbGVhc3VyZS4='

fn pairs() []TestPair {
	return [
		// RFC 3548 examples
		TestPair{decoded: '\x14\xfb\x9c\x03\xd9\x7e', encoded: 'FPucA9l+'},
		TestPair{decoded: '\x14\xfb\x9c\x03\xd9', encoded: 'FPucA9k='},
		TestPair{decoded: '\x14\xfb\x9c\x03', encoded: 'FPucAw=='},
		// RFC 4648 examples
		TestPair{decoded: '', encoded: ''},
		TestPair{decoded: 'f', encoded: 'Zg=='},
		TestPair{decoded: 'fo', encoded: 'Zm8='},
		TestPair{decoded: 'foo', encoded: 'Zm9v'},
		TestPair{decoded: 'foob', encoded: 'Zm9vYg=='},
		TestPair{decoded: 'fooba', encoded: 'Zm9vYmE='},
		TestPair{decoded: 'foobar', encoded: 'Zm9vYmFy'},
		// Wikipedia examples
		TestPair{decoded: 'sure.', encoded: 'c3VyZS4='},
		TestPair{decoded: 'sure', encoded: 'c3VyZQ=='},
		TestPair{decoded: 'sur', encoded: 'c3Vy'},
		TestPair{decoded: 'su', encoded: 'c3U='},
		TestPair{decoded: 'leasure.', encoded: 'bGVhc3VyZS4='},
		TestPair{decoded: 'easure.', encoded: 'ZWFzdXJlLg=='},
		TestPair{decoded: 'asure.', encoded: 'YXN1cmUu'},
	]
}

fn test_encode_decode() {
	ps := pairs()
	defer {
		ps.free()
	}
	for p in ps {
		enc := base64.encode_str(p.decoded)
		assert enc == p.encoded
		dec := base64.decode_str(p.encoded)
		assert dec == p.decoded
		bytes := base64.decode(p.encoded)
		assert int(bytes.len) == int(p.decoded.len)
		for i in 0..bytes.len {
			assert bytes[i] == p.decoded[i]
		}
		assert base64.encode(bytes) == p.encoded
	}
	assert base64.encode_str(man_decoded) == man_encoded
	assert base64.decode_str(man_encoded) == man_decoded
}

fn test_decode_incorrect_padding() {
	assert base64.decode_str('aGk') == ''
	assert base64.decode_str('aGk=') == 'hi'
	assert base64.decode_str('aGk==') == ''
	empty := base64.decode('aGk')
	assert empty.len == 0
}

fn test_url() {
	assert base64.url_encode_str('Hello Base64Url encoding!') == 'SGVsbG8gQmFzZTY0VXJsIGVuY29kaW5nIQ'
	assert base64.url_decode_str('SGVsbG8gQmFzZTY0VXJsIGVuY29kaW5nIQ') == 'Hello Base64Url encoding!'
	assert base64.url_encode_str('\xfb\xff\xbf') == '-_-_'
	assert base64.url_decode_str('-_-_') == '\xfb\xff\xbf'
	fo := base64.url_decode('Zm8')
	assert fo.len == 2
}

fn test_null_bytes() {
	assert base64.encode_str('\0') == 'AA=='
	assert base64.decode_str('AA==') == '\0'
	assert base64.encode([u8(0), 0, 0]) == 'AAAA'
}

// TODO: turn into a W _test.w
fn main() {
	test_encode_decode()
	test_decode_incorrect_padding()
	test_url()
	test_null_bytes()
	println('base64 ok')
}
