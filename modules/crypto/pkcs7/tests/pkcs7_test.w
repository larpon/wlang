$import os
$import crypto.pkcs7
$import crypto.x509
$import encoding.hex

fn read_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, name)) or { panic(err.msg()) }
}

fn test_parse_jarsigner_signature() ! {
	// `jarsigner_signature.p7s` and `jarsigner_signature.sf` are `META-INF/ANDROIDD.RSA` and `META-INF/ANDROIDD.SF` of
	// a JAR signed by JDK 17 `jarsigner` with a `keytool` debug key
	sd := pkcs7.parse_signed_data(read_test_file('jarsigner_signature.p7s'))!
	defer {
		sd.free()
	}
	assert sd.version == 1
	assert sd.content_type == pkcs7.c_oid_data
	assert !sd.has_content
	assert sd.content.len == 0
	assert sd.certificates.len == 1
	cert := sd.certificates[0]
	assert cert.subject.str() == 'CN=, OU=, O=, L=, ST=, C=US'
	assert x509.fingerprint_hex(cert.fingerprint_sha256()) == '38:0A:4D:BB:E5:5B:CF:B8:40:31:6C:C2:8F:8F:15:98:8B:E7:4D:4B:3A:7F:7A:2E:56:55:76:1C:9B:A7:1E:3B'
	assert sd.signer_infos.len == 1
	info := sd.signer_infos[0]
	assert info.version == 1
	assert info.digest_hash == .sha256
	assert info.signature_algorithm_oid == x509.c_oid_sha256_with_rsa
	assert info.raw_issuer == cert.raw_issuer
	assert hex.encode(info.serial) == '00f0ba30384c9c8f23'
	assert info.raw_signed_attributes.len == 155
	assert info.raw_signed_attributes[0] == 0xa0
	assert info.signature.len == 256
	signer := sd.signer_certificate(&info) or { panic('no signer certificate') }
	assert signer.raw == cert.raw
}

fn test_parse_openssl_signature() ! {
	// `openssl_cms_attached.p7s` is made by
	// `openssl cms -sign -binary -nodetach -md sha256 -signer cert.pem -inkey key.pem -outform DER` of
	// `Hello from openssl cms\n` with `openssl_cert.der` and `test_key_pkcs8.der` of `x509` tests
	sd := pkcs7.parse_signed_data(read_test_file('openssl_cms_attached.p7s'))!
	defer {
		sd.free()
	}
	assert sd.version == 1
	assert sd.content_type == pkcs7.c_oid_data
	assert sd.has_content
	assert sd.content.bytestr() == 'Hello from openssl cms\n'
	assert sd.certificates.len == 1
	assert sd.signer_infos.len == 1
	info := sd.signer_infos[0]
	assert info.digest_hash == .sha256
	assert info.signature_algorithm_oid == x509.c_oid_rsa_encryption
	assert info.raw_signed_attributes.len > 0
	signer := sd.signer_certificate(&info) or { panic('no signer certificate') }
	assert signer.subject.common_name() == 'w.example'
}

fn test_parse_errors() ! {
	der := read_test_file('jarsigner_signature.p7s')
	pkcs7.parse_signed_data(der.slice_view(0, 100)) or {
		trailing := der.clone()
		trailing << 0
		pkcs7.parse_signed_data(trailing) or { return }
		assert false
		return
	}
	assert false
}
