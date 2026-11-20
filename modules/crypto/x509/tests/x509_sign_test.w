$test {
	backends: c, jit // TODO: 2048 bit RSA is too slow for the VM
}

$import os
$import time
$import crypto.x509
$import encoding.hex

fn read_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, name)) or { panic(err.msg()) }
}

fn test_check_signed_by() ! {
	keytool := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		keytool.free()
	}
	openssl := x509.parse_certificate(read_test_file('openssl_cert.der'))!
	defer {
		openssl.free()
	}
	keytool.check_signed_by(&keytool)!
	openssl.check_signed_by(&openssl)!
	openssl.check_signed_by(&keytool) or { return }
	assert false
}

fn test_create_self_signed() ! {
	key := x509.parse_pkcs8_private_key(read_test_file('test_key_pkcs8.der'))!
	subject := x509.parse_dn('CN=,OU=,O=,L=,S=,C=US')!
	defer {
		subject.free()
	}
	not_before := time.unix_nanosecond(1794851959, 123)
	der := x509.create_self_signed(&key, &subject,
		not_before:    not_before
		validity_days: 10000
		serial:        [u8(0xf0), 0x01]
	)!
	cert := x509.parse_certificate(der)!
	defer {
		cert.free()
	}
	cert.check_signed_by(&cert)!
	assert cert.version == 3
	assert hex.encode(cert.serial) == '00f001'
	assert cert.signature_algorithm == .sha256_with_rsa
	assert cert.subject.str() == 'CN=, OU=, O=, L=, ST=, C=US'
	assert cert.raw_subject == cert.raw_issuer
	assert cert.not_before.unix() == 1794851959
	assert cert.not_after.unix() == 1794851959 + 10000 * 86400
	assert cert.rsa_public_key.n == key.public_key.n
	ski := cert.extension(x509.c_oid_subject_key_identifier) or { panic('no SKI') }
	key_id := x509.hash_data(.sha1, x509.marshal_pkcs1_public_key(&key.public_key)!)
	assert hex.encode(ski.value) == '0414${hex.encode(key_id)}'

	keytool := x509.parse_certificate(read_test_file('keytool_cert.der'))!
	defer {
		keytool.free()
	}
	assert cert.raw_subject == keytool.raw_subject
	assert cert.extensions.len == keytool.extensions.len

	random_serial := x509.create_self_signed(&key, &subject)!
	random := x509.parse_certificate(random_serial)!
	defer {
		random.free()
	}
	assert random.serial.len >= 8
	assert random.not_after.unix() - random.not_before.unix() == 90 * 86400
}

fn test_check_signed_by_hashes() ! {
	ec := x509.parse_certificate(read_test_file('ec_cert.der'))!
	defer {
		ec.free()
	}
	for name in ['rsa_sha1_cert.der', 'rsa_sha224_cert.der', 'rsa_sha384_cert.der', 'rsa_sha512_cert.der'] {
		cert := x509.parse_certificate(read_test_file(name))!
		cert.check_signed_by(&cert)!
		failed := false
		cert.check_signed_by(&ec) or { failed = true }
		assert failed, name
		cert.free()
	}
	ec.check_signed_by(&ec) or {
		assert err.msg().contains('not supported')
		return
	}
	assert false
}

fn test_create_self_signed_config() ! {
	key := x509.parse_pkcs8_private_key(read_test_file('test_key_pkcs8.der'))!
	subject := x509.parse_dn('CN=w')!
	defer {
		subject.free()
	}
	failed := 0
	for config in [
		x509.SelfSignedConfig{validity_days: 0},
		x509.SelfSignedConfig{serial: [u8(0), 0]},
		x509.SelfSignedConfig{serial: []u8{len: 20, init: 0x80}},
	] {
		x509.create_self_signed(&key, &subject, config) or {
			failed++
			[]u8{}
		}
	}
	assert failed == 3
	now := time.now().unix()
	der := x509.create_self_signed(&key, &subject, serial: []u8{len: 20, init: 0x7f})!
	cert := x509.parse_certificate(der)!
	defer {
		cert.free()
	}
	assert cert.not_before.unix() >= now - 1 && cert.not_before.unix() <= now + 60
	assert cert.serial.len == 20
}
