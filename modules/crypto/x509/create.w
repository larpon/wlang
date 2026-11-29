// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import time
$import encoding.asn1
$import crypto.rsa
$import crypto.rand

@[params]
pub struct SelfSignedConfig {
	not_before    time.Time // start of validity
	validity_days int = 90 // days from `not_before` to the end of validity (`keytool`'s default)
	serial        []u8 // positive big endian serial number
	allocator     mem.Allocator
}

// create_self_signed returns DER of an X.509 v3 certificate of `key` for `subject` signed with sha256WithRSAEncryption.
// NOTE: like `keytool`'s self signed RSA certificates, it has a SubjectKeyIdentifier extension only
pub fn create_self_signed(key &rsa.PrivateKey, subject &Name, config SelfSignedConfig) ![]u8 {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	if config.validity_days < 1 {
		return error('x509: validity days must be at least 1, got ${config.validity_days}'@error)
	}
	not_before := config.not_before
	if not_before.unix() == 0 && not_before.year == 0 {
		not_before = time.now()
	}
	// DER times have whole seconds
	not_before = time.unix_nanosecond(not_before.unix(), 0)
	not_after :: time.unix_nanosecond(not_before.unix() + i64(config.validity_days) * 86400, 0)
	serial := config.serial.clone()
	defer {
		serial.free()
	}
	if serial.len == 0 {
		serial = []u8{len: 8}
		rand.read(serial)!
		// keep INTEGER 8 octets
		serial[0] = (serial[0] & 0x7f) | 0x40
	}
	octet_count :: serial_octet_count(serial)
	if octet_count == 0 || octet_count > 20 {
		return error('x509: serial number must be positive and at most 20 octets, got ${octet_count} octets'@error)
	}
	pkcs1 := marshal_pkcs1_public_key(&key.public_key)!
	defer {
		pkcs1.free()
	}
	key_id := hash_data(.sha1, pkcs1)
	defer {
		key_id.free()
	}

	tbs_writer := asn1.make_writer()
	defer {
		tbs_writer.free()
	}
	w := &tbs_writer
	w.begin_sequence()
	w.begin_explicit(0)!
	w.write_integer_i64(2)
	w.end()!
	w.write_integer_bytes(serial)
	write_algorithm(w, c_oid_sha256_with_rsa)!
	write_name(w, subject)!
	w.begin_sequence()
	w.write_time(not_before)!
	w.write_time(not_after)!
	w.end()!
	write_name(w, subject)!
	w.begin_sequence()
	write_algorithm(w, c_oid_rsa_encryption)!
	w.write_bit_string(pkcs1, 0)!
	w.end()!
	w.begin_explicit(3)!
	w.begin_sequence()
	w.begin_sequence()
	w.write_oid(c_oid_subject_key_identifier)!
	w.begin(asn1.c_tag_octet_string)!
	w.write_octet_string(key_id)
	w.end()!
	w.end()!
	w.end()!
	w.end()!
	w.end()!
	tbs :: tbs_writer.bytes()!

	digest := hash_data(.sha256, tbs)
	defer {
		digest.free()
	}
	signature := rsa.sign_pkcs1v15(key, .sha256, digest)!
	defer {
		signature.free()
	}
	out := asn1.make_writer()
	defer {
		out.free()
	}
	out.begin_sequence()
	out.write_raw(tbs)
	write_algorithm(&out, c_oid_sha256_with_rsa)!
	out.write_bit_string(signature, 0)!
	out.end()!
	return out.clone_bytes(alloc)!
}

// serial_octet_count returns octet count of positive INTEGER `serial`, `0` if `serial` is zero.
fn serial_octet_count(serial []u8) int {
	start := 0
	for start < serial.len && serial[start] == 0 {
		start++
	}
	if start == serial.len {
		return 0
	}
	return serial.len - start + if serial[start] >= 0x80 { 1 } else { 0 }
}
