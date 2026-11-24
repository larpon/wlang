// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import crypto.aes
$import crypto.hmac
$import crypto.pbkdf2
$import crypto.pkcs7
$import crypto.rand
$import crypto.sha1
$import crypto.sha256
$import crypto.x509
$import encoding.asn1

c_write_rounds :: 10000 // PBKDF2 and MAC iterations of `write_pkcs12`, like `keytool`
c_write_salt_len :: 20 // salt length of `write_pkcs12`, like `keytool`
c_write_key_len :: 32 // AES-256 key length of `write_pkcs12`

// write_pkcs12 returns a PKCS#12 keystore of `entries` with store and key password `password`, like `keytool` 17.
// NOTE: keys and certificates are encrypted with PBES2 (PBKDF2-HMAC-SHA256, AES-256-CBC), MAC is HMAC-SHA256
pub fn write_pkcs12(entries []Entry, password string, a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	check_entries(entries)!
	password_bytes := password.bytes(alloc)
	keys := asn1.make_writer(alloc)
	certs := asn1.make_writer(alloc)
	defer {
		password_bytes.free()
		keys.free()
		certs.free()
	}
	keys.begin_sequence()
	certs.begin_sequence()
	key_count := 0
	cert_count := 0
	for entry in entries {
		if !entry.has_private_key {
			write_cert_bag(&certs, entry.certificates[0], entry.alias, []u8{}, true)!
			cert_count++
			continue
		}
		// local key id links keys to certificates (SHA-1 of certificates like OpenSSL)
		local_key_id := sha1.sum(entry.certificates[0], alloc)
		pkcs8 := x509.marshal_pkcs8_private_key(&entry.private_key, alloc)!
		defer {
			local_key_id.free()
			pkcs8.free()
		}
		encrypted := encrypt_pbes2(pkcs8, password_bytes, alloc)!
		defer {
			encrypted.free()
		}
		keys.begin_sequence()
		keys.write_oid(c_oid_shrouded_key_bag)!
		keys.begin_explicit(0)!
		keys.begin_sequence()
		keys.write_raw(encrypted.algorithm)
		keys.write_octet_string(encrypted.data)
		keys.end()!
		keys.end()!
		write_attributes(&keys, entry.alias, local_key_id, false)!
		keys.end()!
		key_count++
		for i, cert in entry.certificates {
			if i == 0 {
				write_cert_bag(&certs, cert, entry.alias, local_key_id, false)!
			} else {
				write_cert_bag(&certs, cert, '', []u8{}, false)!
			}
			cert_count++
		}
	}
	keys.end()!
	certs.end()!
	safe := asn1.make_writer(alloc)
	defer {
		safe.free()
	}
	safe.begin_sequence()
	if key_count > 0 {
		safe.begin_sequence()
		safe.write_oid(pkcs7.c_oid_data)!
		safe.begin_explicit(0)!
		safe.write_octet_string(keys.bytes()!)
		safe.end()!
		safe.end()!
	}
	if cert_count > 0 {
		encrypted := encrypt_pbes2(certs.bytes()!, password_bytes, alloc)!
		defer {
			encrypted.free()
		}
		safe.begin_sequence()
		safe.write_oid(c_oid_encrypted_data)!
		safe.begin_explicit(0)!
		safe.begin_sequence()
		safe.write_integer_i64(0)
		safe.begin_sequence()
		safe.write_oid(pkcs7.c_oid_data)!
		safe.write_raw(encrypted.algorithm)
		safe.write_element(asn1.context_tag(0, false)!, encrypted.data)!
		safe.end()!
		safe.end()!
		safe.end()!
		safe.end()!
	}
	safe.end()!
	return make_pfx(safe.bytes()!, password, alloc)
}

fn check_entries(entries []Entry) ! {
	for i, entry in entries {
		if entry.note.len > 0 {
			return error('keystore: entry "${entry.alias}" can not be written: ${entry.note}'@error)
		}
		if entry.certificates.len == 0 {
			return error('keystore: entry "${entry.alias}" has no certificate'@error)
		}
		for j in 0..i {
			if is_same_alias(entries[j].alias, entry.alias) {
				return error('keystore: alias "${entry.alias}" is used by more than one entry'@error)
			}
		}
		for cert in entry.certificates {
			check_certificate(cert)!
		}
	}
}

// make_pfx returns PFX DER of AuthenticatedSafe `content` with a HMAC-SHA256 MAC keyed by `password`.
fn make_pfx(content []u8, password string, alloc mem.Allocator) ![]u8 {
	salt := []u8{len: c_write_salt_len, @allocator: alloc}
	password_bmp := utf16_be(password, true, alloc)
	key := []u8{len: sha256.size, @allocator: alloc}
	mac := []u8{len: sha256.size, @allocator: alloc}
	pfx := asn1.make_writer(alloc)
	defer {
		salt.free()
		password_bmp.free()
		key.free()
		mac.free()
		pfx.free()
	}
	rand.read(salt)!
	pkcs12_key(sha256.make_hasher(), password_bmp, salt, c_pkcs12_mac_id, c_write_rounds, &key, alloc)!
	hmac.hmac(sha256.make_hasher(), key, content, &mac, alloc) or { panic(err.msg()) }
	pfx.begin_sequence()
	pfx.write_integer_i64(3)
	pfx.begin_sequence()
	pfx.write_oid(pkcs7.c_oid_data)!
	pfx.begin_explicit(0)!
	pfx.write_octet_string(content)
	pfx.end()!
	pfx.end()!
	pfx.begin_sequence()
	pfx.begin_sequence()
	pfx.begin_sequence()
	pfx.write_oid(x509.c_oid_sha256)!
	pfx.write_null()
	pfx.end()!
	pfx.write_octet_string(mac)
	pfx.end()!
	pfx.write_octet_string(salt)
	pfx.write_integer_i64(c_write_rounds)
	pfx.end()!
	pfx.end()!
	return pfx.clone_bytes(alloc)!
}

struct Encrypted {
	algorithm []u8 // DER AlgorithmIdentifier
	data      []u8 // data encrypted with `algorithm`
}

fn (e &Encrypted) free() {
	e.algorithm.free()
	e.data.free()
}

// encrypt_pbes2 returns `plain` encrypted with `password` by PBES2 with PBKDF2-HMAC-SHA256 and AES-256-CBC.
fn encrypt_pbes2(plain []u8, password []u8, alloc mem.Allocator) !Encrypted {
	salt := []u8{len: c_write_salt_len, @allocator: alloc}
	iv := []u8{len: aes.block_size, @allocator: alloc}
	key := []u8{len: c_write_key_len, @allocator: alloc}
	w := asn1.make_writer(alloc)
	defer {
		salt.free()
		iv.free()
		key.free()
		w.free()
	}
	rand.read(salt)!
	rand.read(iv)!
	pbkdf2.key(sha256.make_hasher(), password, salt, c_write_rounds, &key, alloc)!
	data := aes.cbc_encrypt(key, iv, plain, alloc)!
	w.begin_sequence()
	w.write_oid(c_oid_pbes2)!
	w.begin_sequence()
	w.begin_sequence()
	w.write_oid(c_oid_pbkdf2)!
	w.begin_sequence()
	w.write_octet_string(salt)
	w.write_integer_i64(c_write_rounds)
	w.write_integer_i64(c_write_key_len)
	w.begin_sequence()
	w.write_oid(c_oid_hmac_sha256)!
	w.write_null()
	w.end()!
	w.end()!
	w.end()!
	w.begin_sequence()
	w.write_oid(c_oid_aes256_cbc)!
	w.write_octet_string(iv)
	w.end()!
	w.end()!
	w.end()!
	return Encrypted{
		algorithm: w.clone_bytes(alloc)!
		data:      data
	}
}

// write_cert_bag writes a certBag of certificate `der` with its attributes to `w`.
fn write_cert_bag(w &asn1.Writer, der []u8, friendly_name string, local_key_id []u8, is_trusted bool) ! {
	w.begin_sequence()
	w.write_oid(c_oid_cert_bag)!
	w.begin_explicit(0)!
	w.begin_sequence()
	w.write_oid(c_oid_x509_certificate)!
	w.begin_explicit(0)!
	w.write_octet_string(der)
	w.end()!
	w.end()!
	w.end()!
	write_attributes(w, friendly_name, local_key_id, is_trusted)!
	w.end()!
}

// write_attributes writes the bag attributes of non-empty `friendly_name` and `local_key_id` to `w`.
// A trusted certificate gets the trusted key usage attribute, which `keytool` needs.
fn write_attributes(w &asn1.Writer, friendly_name string, local_key_id []u8, is_trusted bool) ! {
	if friendly_name.len == 0 && local_key_id.len == 0 && !is_trusted {
		return
	}
	w.begin_set()
	if friendly_name.len > 0 {
		w.begin_sequence()
		w.write_oid(c_oid_friendly_name)!
		w.begin_set()
		w.write_string(asn1.c_tag_bmp_string, friendly_name)!
		w.end()!
		w.end()!
	}
	if local_key_id.len > 0 {
		w.begin_sequence()
		w.write_oid(c_oid_local_key_id)!
		w.begin_set()
		w.write_octet_string(local_key_id)
		w.end()!
		w.end()!
	}
	if is_trusted {
		w.begin_sequence()
		w.write_oid(c_oid_trusted_key_usage)!
		w.begin_set()
		w.write_oid(c_oid_any_extended_key_usage)!
		w.end()!
		w.end()!
	}
	w.end_set_of()!
}
