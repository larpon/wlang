// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import encoding.asn1
$import crypto.rsa
$import math.big

// parse_pkcs1_public_key returns key of DER PKCS#1 `RSAPublicKey` bytes `der`.
pub fn parse_pkcs1_public_key(der []u8) !rsa.PublicKey {
	outer := asn1.make_reader(der)
	seq := outer.read_sequence()!
	outer.check_empty()!
	n :: seq.read_integer_bytes()!
	e :: seq.read_integer_bytes()!
	seq.check_empty()!
	if n.len == 0 || e.len == 0 {
		return error('x509: RSA public key has a zero value'@error)
	}
	return rsa.PublicKey{
		n: big.integer_from_bytes(n)
		e: big.integer_from_bytes(e)
	}
}

// parse_public_key returns RSA key of DER `SubjectPublicKeyInfo` bytes `der`.
pub fn parse_public_key(der []u8) !rsa.PublicKey {
	outer := asn1.make_reader(der)
	seq := outer.read_sequence()!
	outer.check_empty()!
	read_rsa_algorithm(&seq, 'public')!
	bits := seq.read_bit_string()!
	seq.check_empty()!
	if bits.unused_bits != 0 {
		return error('x509: public key has unused bits'@error)
	}
	return parse_pkcs1_public_key(bits.bytes)
}

// write_pkcs1_public_key writes `key` as DER PKCS#1 `RSAPublicKey` to `w`.
pub fn write_pkcs1_public_key(w &asn1.Writer, key &rsa.PublicKey) ! {
	w.begin_sequence()
	w.write_big_integer(&key.n)
	w.write_big_integer(&key.e)
	w.end()!
}

// marshal_pkcs1_public_key returns DER PKCS#1 `RSAPublicKey` of `key`.
pub fn marshal_pkcs1_public_key(key &rsa.PublicKey, a mem.Allocator) ![]u8 {
	w := asn1.make_writer()
	defer {
		w.free()
	}
	write_pkcs1_public_key(&w, key)!
	return w.clone_bytes(a)!
}

// write_public_key writes `key` as DER `SubjectPublicKeyInfo` to `w`.
pub fn write_public_key(w &asn1.Writer, key &rsa.PublicKey) ! {
	pkcs1 := marshal_pkcs1_public_key(key)!
	defer {
		pkcs1.free()
	}
	w.begin_sequence()
	write_algorithm(w, c_oid_rsa_encryption)!
	w.write_bit_string(pkcs1, 0)!
	w.end()!
}

// marshal_public_key returns DER `SubjectPublicKeyInfo` of `key`.
pub fn marshal_public_key(key &rsa.PublicKey, a mem.Allocator) ![]u8 {
	w := asn1.make_writer()
	defer {
		w.free()
	}
	write_public_key(&w, key)!
	return w.clone_bytes(a)!
}

// parse_pkcs1_private_key returns key of DER PKCS#1 `RSAPrivateKey` bytes `der`.
// NOTE: only two prime keys are supported
pub fn parse_pkcs1_private_key(der []u8) !rsa.PrivateKey {
	outer := asn1.make_reader(der)
	seq := outer.read_sequence()!
	outer.check_empty()!
	version :: seq.read_integer_i64()!
	if version != 0 {
		return error('x509: RSA private key version ${version} is not supported'@error)
	}
	n :: seq.read_integer_bytes()!
	e :: seq.read_integer_bytes()!
	d :: seq.read_integer_bytes()!
	p :: seq.read_integer_bytes()!
	q :: seq.read_integer_bytes()!
	dp :: seq.read_integer_bytes()!
	dq :: seq.read_integer_bytes()!
	qinv :: seq.read_integer_bytes()!
	seq.check_empty()!
	if n.len == 0 || e.len == 0 || d.len == 0 || p.len == 0 || q.len == 0 {
		return error('x509: RSA private key has a zero value'@error)
	}
	key :: rsa.make_private_key(big.integer_from_bytes(p), big.integer_from_bytes(q), big.integer_from_bytes(e), big.integer_from_bytes(d))!

	// `e * d` is 1 modulo `p - 1` and `q - 1`, the stored CRT values match the computed ones
	p_minus_one :: key.p.minus(big.one_int)
	q_minus_one :: key.q.minus(big.one_int)
	if key.public_key.n != big.integer_from_bytes(n) || key.public_key.e.mul(key.d).mod(p_minus_one) != big.one_int
		|| key.public_key.e.mul(key.d).mod(q_minus_one) != big.one_int || key.dp != big.integer_from_bytes(dp)
		|| key.dq != big.integer_from_bytes(dq) || key.qinv != big.integer_from_bytes(qinv) {
		return error('x509: RSA private key values are inconsistent'@error)
	}
	return key
}

// marshal_pkcs1_private_key returns DER PKCS#1 `RSAPrivateKey` of `key`.
pub fn marshal_pkcs1_private_key(key &rsa.PrivateKey, a mem.Allocator) ![]u8 {
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.begin_sequence()
	w.write_integer_i64(0)
	w.write_big_integer(&key.public_key.n)
	w.write_big_integer(&key.public_key.e)
	w.write_big_integer(&key.d)
	w.write_big_integer(&key.p)
	w.write_big_integer(&key.q)
	w.write_big_integer(&key.dp)
	w.write_big_integer(&key.dq)
	w.write_big_integer(&key.qinv)
	w.end()!
	return w.clone_bytes(a)!
}

// parse_pkcs8_private_key returns RSA key of DER PKCS#8 `PrivateKeyInfo` bytes `der`.
pub fn parse_pkcs8_private_key(der []u8) !rsa.PrivateKey {
	outer := asn1.make_reader(der)
	seq := outer.read_sequence()!
	outer.check_empty()!
	version :: seq.read_integer_i64()!
	if version != 0 && version != 1 {
		return error('x509: PKCS#8 version ${version} is not supported'@error)
	}
	read_rsa_algorithm(&seq, 'private')!
	// attributes [0] and publicKey [1] after the key are ignored
	return parse_pkcs1_private_key(seq.read_octet_string()!)
}

// marshal_pkcs8_private_key returns DER PKCS#8 `PrivateKeyInfo` of `key`.
pub fn marshal_pkcs8_private_key(key &rsa.PrivateKey, a mem.Allocator) ![]u8 {
	pkcs1 := marshal_pkcs1_private_key(key)!
	defer {
		pkcs1.free()
	}
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.begin_sequence()
	w.write_integer_i64(0)
	write_algorithm(&w, c_oid_rsa_encryption)!
	w.write_octet_string(pkcs1)
	w.end()!
	return w.clone_bytes(a)!
}

// write_algorithm writes AlgorithmIdentifier `oid` (with NULL parameters) to `w`.
pub fn write_algorithm(w &asn1.Writer, oid string) ! {
	w.begin_sequence()
	w.write_oid(oid)!
	w.write_null()
	w.end()!
}

fn read_rsa_algorithm(seq &asn1.Reader, kind string) ! {
	algorithm := seq.read_sequence()!
	oid := algorithm.read_expect(asn1.c_tag_oid)!
	if !oid.is_oid(c_oid_rsa_encryption) {
		oid_text := oid.oid_value(context.temp_allocator)!
		return error('x509: ${kind} key algorithm ${oid_text} is not RSA'@error)
	}
	check_rsa_parameters(&algorithm)!
}

fn check_rsa_parameters(algorithm &asn1.Reader) ! {
	algorithm.read_null() or { return error('x509: RSA key algorithm has no NULL parameters'@error) }
	algorithm.check_empty()!
}
