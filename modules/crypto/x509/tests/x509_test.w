$import os
$import crypto.x509
$import encoding.asn1
$import encoding.hex
$import crypto.rsa
$import time

fn read_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, name)) or { panic(err.msg()) }
}

fn test_parse_keytool_certificate() ! {
	// keytool -genkeypair -keyalg RSA -validity 10000 -dname "CN=,OU=,O=,L=,S=,C=US" (JDK 17), `keytool -printcert`
	cert := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		cert.free()
	}
	assert cert.version == 3
	assert hex.encode(cert.serial) == '00f0ba30384c9c8f23'
	assert cert.serial_number()!.hex() == 'f0ba30384c9c8f23'
	assert cert.signature_algorithm == .sha256_with_rsa
	assert cert.signature_algorithm_oid == x509.c_oid_sha256_with_rsa
	assert cert.subject.str() == 'CN=, OU=, O=, L=, ST=, C=US'
	assert cert.issuer.str() == 'CN=, OU=, O=, L=, ST=, C=US'
	assert cert.raw_issuer == cert.raw_subject
	assert cert.not_before.unix() == 1794851959
	assert cert.not_after.unix() == 2658851959
	assert cert.public_key_algorithm == .rsa
	assert cert.rsa_public_key.size() == 256
	assert cert.rsa_public_key.e.int() == 65537
	assert cert.signature.len == 256
	assert cert.extensions.len == 1
	ski := cert.extension(x509.c_oid_subject_key_identifier) or { panic('no SKI') }
	assert !ski.critical
	assert hex.encode(ski.value) == '0414af392ec7dbdf5816023d2d5a391643681820f1a9'
	assert x509.fingerprint_hex(cert.fingerprint_sha1()) == '7A:98:E1:80:72:CA:E4:6F:69:45:9A:8D:A5:F8:2F:A0:15:14:4F:1D'
	assert x509.fingerprint_hex(cert.fingerprint_sha256()) == '38:0A:4D:BB:E5:5B:CF:B8:40:31:6C:C2:8F:8F:15:98:8B:E7:4D:4B:3A:7F:7A:2E:56:55:76:1C:9B:A7:1E:3B'
	assert x509.marshal_public_key(&cert.rsa_public_key)! == cert.raw_public_key_info
	key := x509.parse_public_key(cert.raw_public_key_info)!
	assert key.n == cert.rsa_public_key.n
}

fn test_parse_openssl_certificate() ! {
	// openssl req -x509 -new -key key.pem -sha256 -days 3650 -utf8 -subj '...', `openssl x509 -fingerprint`
	cert := x509.parse_certificate(read_test_file('openssl_cert.der'))!
	defer {
		cert.free()
	}
	assert cert.version == 3
	assert cert.serial_number()!.hex() == '594574c3267d35a7e0010dcc64038dc8d08b9e17'
	assert cert.subject.str() == 'EMAILADDRESS=w@example.com, CN=w.example, OU=Crypto, O=W Test\\, Inc., L=London, ST=England, C=GB'
	assert cert.subject.common_name() == 'w.example'
	assert cert.subject.attributes[1].tag == asn1.c_tag_utf8_string
	assert cert.subject.attributes[6].tag == asn1.c_tag_ia5_string
	assert cert.not_before.unix() == 1795195390
	assert cert.not_after.unix() == 2110555390
	assert cert.extensions.len == 3
	basic := cert.extension(x509.c_oid_basic_constraints) or { panic('no basic constraints') }
	assert basic.critical
	assert x509.fingerprint_hex(cert.fingerprint_sha1()) == 'D4:EE:13:44:DC:CC:DD:7C:76:D4:B3:12:D8:AA:B7:8B:02:B8:89:74'
	assert x509.fingerprint_hex(cert.fingerprint_sha256()) == 'E7:F5:8B:06:22:51:24:DB:37:E8:EA:1E:8D:8C:4B:52:4A:B4:DE:98:48:79:86:39:AD:FC:A6:5C:5C:F7:1F:5D'
	// certificate is of the PKCS#8 test key
	key := x509.parse_pkcs8_private_key(read_test_file('test_key_pkcs8.der'))!
	assert key.public_key.n == cert.rsa_public_key.n
}

fn test_keys() ! {
	pkcs8 := read_test_file('test_key_pkcs8.der')
	pkcs1 := read_test_file('test_key_pkcs1.der')
	key := x509.parse_pkcs8_private_key(pkcs8)!
	assert x509.marshal_pkcs1_private_key(&key)! == pkcs1
	assert x509.marshal_pkcs8_private_key(&key)! == pkcs8
	key1 := x509.parse_pkcs1_private_key(pkcs1)!
	assert key1.d == key.d
	assert key1.qinv == key.qinv
	public_der := x509.marshal_pkcs1_public_key(&key.public_key)!
	public_key := x509.parse_pkcs1_public_key(public_der)!
	assert public_key.n == key.public_key.n
	assert public_key.e == key.public_key.e
	// PKCS#8 key of another algorithm (EC P-256) should fail
	x509.parse_pkcs8_private_key(hex.decode('3041020100301306072a8648ce3d020106082a8648ce3d0301070427302502010104200000000000000000000000000000000000000000000000000000000000000001')!) or {
		assert err.msg().contains('1.2.840.10045.2.1')
		return
	}
	assert false
}

fn test_parse_dn() ! {
	debug := x509.parse_dn('CN=,OU=,O=,L=,S=,C=US')!
	defer {
		debug.free()
	}
	assert debug.str() == 'CN=, OU=, O=, L=, ST=, C=US'
	// `keytool`'s encoding of debug keystore name
	keytool := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		keytool.free()
	}
	assert x509.marshal_name(&debug)! == keytool.raw_subject

	name := x509.parse_dn(' CN = w.example , O=W Test\\, Inc.,L=London, st=England,C=GB, E=w@example.com')!
	defer {
		name.free()
	}
	assert name.attributes.len == 6
	assert name.attributes[0].oid == x509.c_oid_email_address
	assert name.attributes[0].tag == asn1.c_tag_ia5_string
	assert name.attributes[3].value == 'London'
	assert name.attributes[3].tag == asn1.c_tag_printable_string
	assert name.attributes[4].value == 'W Test, Inc.'
	assert name.attributes[4].tag == asn1.c_tag_printable_string
	assert name.common_name() == 'w.example'
	assert name.str() == 'CN=w.example, O=W Test\\, Inc., L=London, ST=England, C=GB, EMAILADDRESS=w@example.com'
	// value that not ASCII should be UTF8String
	euro := x509.parse_dn('CN=5 €')!
	assert euro.attributes[0].tag == asn1.c_tag_utf8_string
	euro.free()
	x509.parse_dn('CN=x,FOO=y') or {
		assert err.msg().contains('FOO')
		return
	}
	assert false
}

fn test_parse_errors() ! {
	der := read_test_file('keytool_cert.der')
	truncated := der.slice_view(0, der.len - 1)
	x509.parse_certificate(truncated) or { return }
	assert false
}

fn make_cert(version int, key_info []u8, tbs_tail []u8) ![]u8 {
	keytool := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		keytool.free()
	}
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.begin_sequence()
	w.begin_sequence()
	if version != 1 {
		w.begin_explicit(0)!
		w.write_integer_i64(version - 1)
		w.end()!
	}
	w.write_integer_i64(1)
	x509.write_algorithm(&w, x509.c_oid_sha256_with_rsa)!
	w.write_raw(keytool.raw_issuer)
	w.begin_sequence()
	w.write_time(keytool.not_before)!
	w.write_time(keytool.not_after)!
	w.end()!
	w.write_raw(keytool.raw_subject)
	w.write_raw(if key_info.len > 0 { key_info } else { keytool.raw_public_key_info })
	w.write_raw(tbs_tail)
	w.end()!
	x509.write_algorithm(&w, x509.c_oid_sha256_with_rsa)!
	w.write_bit_string([u8(1), 2], 0)!
	w.end()!
	return w.clone_bytes()!
}

fn der_of(hex_text string) []u8 {
	return hex.decode(hex_text) or { panic(err.msg()) }
}

fn expect_cert_error(der []u8, want string) {
	cert := x509.parse_certificate(der) or {
		assert err.msg().contains(want), err.msg()
		return
	}
	cert.free()
	panic('expected an error containing `${want}`')
}

fn test_parse_certificate_errors() ! {
	ok := x509.parse_certificate(make_cert(3, []u8{}, []u8{})!)!
	assert ok.version == 3
	assert ok.serial_number()!.int() == 1
	ok.free()
	v1 := x509.parse_certificate(make_cert(1, []u8{}, []u8{})!)!
	assert v1.version == 1
	v1.free()
	v2 := x509.parse_certificate(make_cert(2, []u8{}, der_of('81020000'))!)!
	assert v2.version == 2
	v2.free()

	expect_cert_error(make_cert(4, []u8{}, []u8{})!, 'invalid version 4')
	expect_cert_error(make_cert(1, []u8{}, der_of('81020000'))!, 'unique identifier')
	ski := '300b0603551d0e040404020102'
	expect_cert_error(make_cert(2, []u8{}, der_of('a30f300d${ski}'))!, 'v2 certificate has extensions')
	expect_cert_error(make_cert(3, []u8{}, der_of('a31c301a${ski}${ski}'))!, 'duplicate extension 2.5.29.14')
	expect_cert_error(make_cert(3, []u8{}, der_of('a311300f300d0603551d0e0404040201020500'))!, 'trailing data')

	expect_cert_error(make_cert(3, der_of('3018300b06092a864886f70d0101010309003006020101020103'), []u8{})!, 'NULL parameters')
	expect_cert_error(make_cert(3, der_of('301a301306072a8648ce3d020106082a8648ce3d03010703030104fe'), []u8{})!, 'unused bits')
	expect_cert_error(make_cert(3, der_of('301c301506072a8648ce3d020106082a8648ce3d03010705000303000401'), []u8{})!, 'trailing data')

	keytool := read_test_file('keytool_cert.der')

	outer := keytool.clone()
	outer[outer.len - 256 - 5 - 2] = 0x04
	expect_cert_error(outer, 'signature algorithms of certificate and TBSCertificate differ')
	// signature with an unused bit count
	unused := keytool.clone()
	unused[unused.len - 256 - 1] = 0x01
	unused[unused.len - 1] &= 0xfe
	expect_cert_error(unused, 'unused bits')
	// serial number that is NOT a minimal INTEGER
	serial := make_cert(3, []u8{}, []u8{})!
	serial_at := 4 + 4 + 5 // after SEQUENCE headers and version
	assert serial[serial_at] == 0x02 && serial[serial_at + 1] == 0x01
	serial[serial_at + 1] = 0x00
	expect_cert_error(serial, 'INTEGER is empty')
}

fn test_signature_algorithms() ! {
	cases := [
		['rsa_sha1_cert.der', x509.c_oid_sha1_with_rsa],
		['rsa_sha224_cert.der', x509.c_oid_sha224_with_rsa],
		['rsa_sha384_cert.der', x509.c_oid_sha384_with_rsa],
		['rsa_sha512_cert.der', x509.c_oid_sha512_with_rsa],
	]
	algorithms := [x509.SignatureAlgorithm.sha1_with_rsa, .sha224_with_rsa, .sha384_with_rsa, .sha512_with_rsa]
	for i, c in cases {
		cert := x509.parse_certificate(read_test_file(c[0]))!
		assert cert.signature_algorithm_oid == c[1]
		assert cert.signature_algorithm == algorithms[i]
		assert cert.signature_algorithm.is_rsa()
		assert x509.rsa_signature_oid(cert.signature_algorithm.hash()!) == c[1]
		cert.free()
	}
	x509.SignatureAlgorithm.unknown.hash() or { return }
	assert false
}

fn test_hash_oids() ! {
	for hash in [rsa.Hash.sha1, .sha224, .sha256, .sha384, .sha512] {
		w := asn1.make_writer()
		w.write_oid(x509.digest_oid(hash))!
		element := asn1.make_reader(w.bytes()!).read_element()!
		assert x509.hash_of_digest_oid(&element)! == hash
		assert x509.hash_data(hash, 'abc'.bytes()).len == hash.digest_size()
		w.free()
	}
	element := asn1.make_reader(der_of('06032a0304')).read_element()!
	x509.hash_of_digest_oid(&element) or { return }
	assert false
}

fn test_ec_certificate() ! {
	cert := x509.parse_certificate(read_test_file('ec_cert.der'))!
	defer {
		cert.free()
	}
	assert cert.public_key_algorithm == .ec
	assert cert.public_key_oid == x509.c_oid_ec_public_key
	assert cert.ec_curve_oid == x509.c_oid_curve_p256
	assert cert.ec_point.len == 65
	assert cert.ec_point[0] == 0x04
	assert cert.signature_algorithm == .ecdsa_with_sha256
	assert !cert.signature_algorithm.is_rsa()
	assert cert.subject.common_name() == 'ec'
	x509.parse_public_key(cert.raw_public_key_info) or {
		assert err.msg().contains('1.2.840.10045.2.1')
		return
	}
	assert false
}

fn test_is_valid_at() ! {
	cert := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		cert.free()
	}
	assert cert.is_valid_at(cert.not_before)
	assert cert.is_valid_at(cert.not_after)
	assert !cert.is_valid_at(time.unix_nanosecond(cert.not_before.unix() - 1, 0))
	assert !cert.is_valid_at(time.unix_nanosecond(cert.not_after.unix() + 1, 0))
}

fn test_key_errors() ! {
	pkcs1 := read_test_file('test_key_pkcs1.der')
	failed := 0
	// version is the INTEGER after 4 byte SEQUENCE header
	version := pkcs1.clone()
	assert version[4] == 0x02 && version[6] == 0x00
	version[6] = 0x01
	x509.parse_pkcs1_private_key(version) or {
		assert err.msg().contains('version 1')
		failed++
		rsa.PrivateKey{}
	}

	// last byte is in `qinv`
	qinv := pkcs1.clone()
	qinv[qinv.len - 1] ^= 0x01
	x509.parse_pkcs1_private_key(qinv) or {
		assert err.msg().contains('inconsistent')
		failed++
		rsa.PrivateKey{}
	}
	x509.parse_pkcs1_public_key(der_of('3006020100020103')) or {
		assert err.msg().contains('zero')
		failed++
		rsa.PublicKey{}
	}
	assert failed == 3
}

fn test_name_values_that_are_not_strings() ! {
	name_der := der_of('300e310c300a06035504030203010001')
	element := asn1.make_reader(name_der).read_element()!
	name := x509.parse_name(&element)!
	defer {
		name.free()
	}
	assert name.str() == 'CN=#0203010001'
	assert name.attributes[0].tag == asn1.c_tag_integer
	assert x509.marshal_name(&name)! == name_der
	parsed := x509.parse_dn('CN=#0203010001')!
	defer {
		parsed.free()
	}
	assert x509.marshal_name(&parsed)! == name_der
	empty_rdn := asn1.make_reader(der_of('30023100')).read_element()!
	x509.parse_name(&empty_rdn) or { return }
	assert false
}

fn test_multi_valued_rdns() ! {
	name := x509.parse_dn('CN=a+OU=b, O=c')!
	defer {
		name.free()
	}
	assert name.str() == 'CN=a+OU=b, O=c'
	assert name.attributes.len == 3
	assert !name.attributes[0].in_previous_rdn
	assert !name.attributes[1].in_previous_rdn
	assert name.attributes[2].in_previous_rdn
	der := x509.marshal_name(&name)!
	element := asn1.make_reader(der).read_element()!
	parsed := x509.parse_name(&element)!
	defer {
		parsed.free()
	}

	// DER sorts the attributes of an RDN, `CN` before `OU`
	assert parsed.str() == 'OU=b+CN=a, O=c'
	assert x509.marshal_name(&parsed)! == der
}

fn test_dn_text() ! {
	escaped := x509.parse_dn('CN=\\41b\\ ,2.5.4.10=x,OU=\\#y')!
	defer {
		escaped.free()
	}
	assert escaped.common_name() == 'Ab '
	assert escaped.attribute_value(x509.c_oid_organization) or { '' } == 'x'
	assert escaped.str() == 'CN=Ab\\ , O=x, OU=\\#y'
	special := x509.parse_dn('CN=\\ a\\,b\\+c\\"d\;e\\<f\\>g\\\\h')!
	defer {
		special.free()
	}
	assert special.common_name() == ' a,b+c"d;e<f>g\\h'
	assert special.str() == 'CN=\\ a\\,b\\+c\\"d\;e\\<f\\>g\\\\h'
	empty := x509.parse_dn('')!
	assert empty.attributes.len == 0
	empty.free()
	for dn in ['C N=x', 'CN', 'CN=x,', 'CN=#zz', 'CN=#0203', '=x'] {
		name := x509.parse_dn(dn) or { continue }
		name.free()
		panic('expected an error for `${dn}`')
	}
}
