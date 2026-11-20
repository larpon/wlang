$test {
	backends: c, jit // TODO: 2048 bit RSA is too slow for the VM
}

$import os
$import time
$import crypto.pkcs7
$import crypto.x509

fn read_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, name)) or { panic(err.msg()) }
}

fn read_x509_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, '..', '..', 'x509', 'tests', name)) or { panic(err.msg()) }
}

fn test_verify_jarsigner_signature() ! {
	sd := pkcs7.parse_signed_data(read_test_file('jarsigner_signature.p7s'))!
	defer {
		sd.free()
	}
	sf := read_test_file('jarsigner_signature.sf')
	pkcs7.verify_detached(&sd, sf)!
	pkcs7.verify(&sd) or {
		assert err.msg().contains('verify_detached')
		sf[sf.len - 2] ^= 1
		pkcs7.verify_detached(&sd, sf) or {
			assert err.msg().contains('messageDigest')
			return
		}
		assert false
		return
	}
	assert false
}

fn test_verify_openssl_signature() ! {
	der := read_test_file('openssl_cms_attached.p7s')
	sd := pkcs7.parse_signed_data(der)!
	defer {
		sd.free()
	}
	pkcs7.verify(&sd)!
	pkcs7.verify_detached(&sd, sd.content) or {
		assert err.msg().contains('use verify')
		return
	}
	assert false
}

fn test_verify_checks_content_type_attribute() ! {
	der := read_test_file('openssl_cms_attached.p7s')
	// contentType attribute OID, its SET and its id-data value
	attribute := [
		u8(0x06), 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d,
		0x01, 0x09, 0x03, 0x31, 0x0b, 0x06, 0x09, 0x2a,
		0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x07, 0x01,
	]
	found := false
	for i in 0..der.len - attribute.len {
		if der.slice_view(i, i + attribute.len) == attribute {
			// id-data becomes id-signedData
			der[i + attribute.len - 1] = 0x02
			found = true
			break
		}
	}
	assert found
	sd := pkcs7.parse_signed_data(der)!
	defer {
		sd.free()
	}
	pkcs7.verify(&sd) or {
		assert err.msg().contains('contentType')
		return
	}
	assert false
}

fn test_create_and_verify() ! {
	key := x509.parse_pkcs8_private_key(read_x509_test_file('test_key_pkcs8.der'))!
	cert_der := read_x509_test_file('openssl_cert.der')
	content := 'Signature-Version: 1.0\r\nCreated-By: W\r\n\r\n'.bytes()
	der := pkcs7.create_signed_data(content, cert_der, &key)!
	sd := pkcs7.parse_signed_data(der)!
	defer {
		sd.free()
	}
	assert !sd.has_content
	assert sd.certificates.len == 1
	assert sd.certificates[0].raw == cert_der
	assert sd.signer_infos.len == 1
	info := sd.signer_infos[0]
	assert info.raw_signed_attributes.len == 0
	assert info.signature_algorithm_oid == x509.c_oid_rsa_encryption
	assert info.digest_hash == .sha256
	pkcs7.verify_detached(&sd, content)!
	content[0] = `s`
	pkcs7.verify_detached(&sd, content) or { return }
	assert false
}

fn test_create_attached_with_signed_attributes() ! {
	key := x509.parse_pkcs8_private_key(read_x509_test_file('test_key_pkcs8.der'))!
	cert_der := read_x509_test_file('openssl_cert.der')
	content := 'Hello from W\n'.bytes()
	der := pkcs7.create_signed_data(content, cert_der, &key,
		hash:              .sha384
		signed_attributes: true
		signing_time:      time.unix_nanosecond(1795195390, 0)
		attached:          true
	)!
	sd := pkcs7.parse_signed_data(der)!
	defer {
		sd.free()
	}
	assert sd.has_content
	assert sd.content == content
	info := sd.signer_infos[0]
	assert info.digest_hash == .sha384
	assert info.raw_signed_attributes[0] == 0xa0
	pkcs7.verify(&sd)!
	// the same signature detached over other content
	detached := pkcs7.create_signed_data(content, cert_der, &key, signed_attributes: true)!
	detached_sd := pkcs7.parse_signed_data(detached)!
	defer {
		detached_sd.free()
	}
	pkcs7.verify_detached(&detached_sd, content)!
	pkcs7.verify_detached(&detached_sd, 'Hello from X\n'.bytes()) or {
		assert err.msg().contains('messageDigest')
		return
	}
	assert false
}

fn test_create_with_other_key_fails() ! {
	key := x509.parse_pkcs8_private_key(read_x509_test_file('test_key_pkcs8.der'))!
	pkcs7.create_signed_data('x'.bytes(), read_x509_test_file('keytool_cert.der'), &key) or { return }
	assert false
}
