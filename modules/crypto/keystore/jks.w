// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import crypto.hmac
$import crypto.sha1
$import encoding.asn1

c_jks_magic :: u32(0xfeedfeed) // magic number of JKS keystores
c_jceks_magic :: u32(0xcececece) // magic number of JCEKS keystores
c_jks_private_key_tag :: u32(1) // JKS private key entry
c_jks_trusted_cert_tag :: u32(2) // JKS trusted certificate entry
c_jks_integrity_salt :: 'Mighty Aphrodite' // text hashed after the password by the JKS integrity check
c_oid_sun_key_protector :: '1.3.6.1.4.1.42.2.17.1.1' // Sun JKS key protector algorithm

// NOTE: values are big endian
struct JksReader {
	data []u8
	pos  int
}

fn (r &JksReader) read_bytes(count int) ![]u8 {
	if count < 0 || count > r.data.len - r.pos {
		return error('keystore: truncated JKS keystore'@error)
	}
	view :: r.data.slice_view(r.pos, r.pos + count)
	r.pos += count
	return view
}

fn (r &JksReader) read_u16() !int {
	bytes :: r.read_bytes(2)!
	return (int(bytes[0]) << 8) | int(bytes[1])
}

fn (r &JksReader) read_u32() !u32 {
	return u32_be(r.read_bytes(4)!, 0)
}

// read_utf returns a Java `writeUTF` string.
// NOTE: modified UTF-8 is read as UTF-8, which differs only for NUL and characters outside the BMP
fn (r &JksReader) read_utf(alloc mem.Allocator) !string {
	return r.read_bytes(r.read_u16()!)!.bytestr(alloc)
}

fn (r &JksReader) read_certificate(version u32, alloc mem.Allocator) ![]u8 {
	if version == 2 {
		cert_type :: r.read_bytes(r.read_u16()!)!
		if cert_type.bytestr(context.temp_allocator) != 'X.509' {
			return error('keystore: unsupported JKS certificate type'@error)
		}
	}
	der :: r.read_bytes(int(r.read_u32()!))!
	check_certificate(der)!
	return der.clone(alloc)
}

fn read_jks(data []u8, store_password string, key_password string, alloc mem.Allocator) !Keystore {
	if data.len < 12 + sha1.size {
		return error('keystore: truncated JKS keystore'@error)
	}
	body :: data.slice_view(0, data.len - sha1.size)
	check_jks_integrity(body, data.slice_view(body.len, data.len), store_password, alloc)!
	r := JksReader{
		data: body
		pos:  4
	}
	version :: r.read_u32()!
	if version != 1 && version != 2 {
		return error('keystore: unsupported JKS version ${version}'@error)
	}
	count :: r.read_u32()!
	ks := Keystore{
		format:  .jks
		entries: []Entry{@allocator: alloc}
	}
	for _ in 0..int(count) {
		entry := Entry{
			certificates: [][]u8{@allocator: alloc}
			allocator:    alloc
		}
		read_jks_entry(&r, version, &entry, store_password, key_password, alloc) or {
			entry.free()
			ks.free()
			return err
		}
		ks.entries << entry
	}
	if r.pos != body.len {
		ks.free()
		return error('keystore: JKS keystore has ${body.len - r.pos} bytes after its entries'@error)
	}
	return ks
}

// read_jks_entry reads an entry of `r` into `entry`.
fn read_jks_entry(r &JksReader, version u32, entry &Entry, store_password string, key_password string, alloc mem.Allocator) ! {
	// NOTE: private keys are decrypted with `key_password`. If `key_password` is invalid `store_password` is tried
	tag :: r.read_u32()!
	entry.alias = r.read_utf(alloc)!
	r.read_bytes(8)! // creation time
	if tag == c_jks_trusted_cert_tag {
		entry.certificates << r.read_certificate(version, alloc)!
		return
	}
	if tag != c_jks_private_key_tag {
		return error('keystore: unsupported JKS entry type ${tag}'@error)
	}
	protected_key :: r.read_bytes(int(r.read_u32()!))!
	chain_len :: r.read_u32()!
	for _ in 0..int(chain_len) {
		entry.certificates << r.read_certificate(version, alloc)!
	}
	password :: if key_password.len == 0 { store_password } else { key_password }
	plain := recover_jks_key(protected_key, password, alloc) or {
		if err.code != c_err_wrong_password || password == store_password {
			return error('keystore: alias "${entry.alias}": ${err.msg()}'@error, code: err.code)
		}
		recover_jks_key(protected_key, store_password, alloc) or {
			return error('keystore: alias "${entry.alias}": ${err.msg()}'@error, code: err.code)
		}
	}
	defer {
		plain.free()
	}
	set_private_key(entry, plain) or {
		return error('keystore: private key of alias "${entry.alias}": ${err.msg()}'@error)
	}
}

fn check_jks_integrity(body []u8, expected []u8, password string, alloc mem.Allocator) ! {
	password_utf16 := utf16_be(password, false, alloc)
	salt := c_jks_integrity_salt.bytes(alloc)
	digest := []u8{len: sha1.size, @allocator: alloc}
	defer {
		password_utf16.free()
		salt.free()
		digest.free()
	}
	h := sha1.make_hasher()
	h.write(password_utf16)
	h.write(salt)
	h.write(body)
	h.sum(&digest) or { panic(err.msg()) }
	if !hmac.equal(digest, expected) {
		return error('keystore: wrong store password or corrupted keystore, the JKS integrity check failed'@error, code: c_err_wrong_password)
	}
}

// recover_jks_key returns PKCS#8 DER of JKS `EncryptedPrivateKeyInfo` `protected_key` decrypted with `password`.
fn recover_jks_key(protected_key []u8, password string, alloc mem.Allocator) ![]u8 {
	top := asn1.make_reader(protected_key)
	info := top.read_sequence()!
	algorithm := info.read_sequence()!
	oid :: algorithm.read_expect(asn1.c_tag_oid)!
	if !oid.is_oid(c_oid_sun_key_protector) {
		return error('unsupported JKS key protection ${oid_text(&oid)}'@error)
	}
	encrypted :: info.read_octet_string()!
	info.check_empty()!
	top.check_empty()!
	if encrypted.len < sha1.size * 2 {
		return error('truncated JKS private key'@error)
	}
	// encrypted is salt || key xor keystream || SHA-1(password || key), keystream blocks are SHA-1(password || previous block) starting with the salt
	cipher :: encrypted.slice_view(sha1.size, encrypted.len - sha1.size)
	password_utf16 := utf16_be(password, false, alloc)
	block := encrypted.slice_clone(0, sha1.size, alloc)
	check := []u8{len: sha1.size, @allocator: alloc}
	defer {
		password_utf16.free()
		block.free()
		check.free()
	}
	plain := []u8{len: cipher.len, @allocator: alloc}
	for start := 0; start < cipher.len; start += sha1.size {
		h := sha1.make_hasher()
		h.write(password_utf16)
		h.write(block)
		h.sum(&block) or { panic(err.msg()) }
		for i in 0..int_min(sha1.size, cipher.len - start) {
			plain[start + i] = cipher[start + i] ^ block[i]
		}
	}
	h := sha1.make_hasher()
	h.write(password_utf16)
	h.write(plain)
	h.sum(&check) or { panic(err.msg()) }
	if !hmac.equal(check, encrypted.slice_view(encrypted.len - sha1.size, encrypted.len)) {
		plain.free()
		return error('wrong key password', code: c_err_wrong_password)
	}
	return plain
}
