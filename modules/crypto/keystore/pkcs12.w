// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import crypto.aes
$import crypto.des
$import crypto.hmac
$import crypto.pbkdf2
$import crypto.pkcs7
$import crypto.rc2
$import crypto.rsa
$import crypto.sha1
$import crypto.sha256
$import crypto.sha512
$import crypto.x509
$import encoding.asn1

c_oid_encrypted_data :: '1.2.840.113549.1.7.6' // PKCS#7 encryptedData content type
c_oid_key_bag :: '1.2.840.113549.1.12.10.1.1' // PKCS#12 keyBag
c_oid_shrouded_key_bag :: '1.2.840.113549.1.12.10.1.2' // PKCS#12 pkcs8ShroudedKeyBag
c_oid_cert_bag :: '1.2.840.113549.1.12.10.1.3' // PKCS#12 certBag
c_oid_secret_bag :: '1.2.840.113549.1.12.10.1.5' // PKCS#12 secretBag
c_oid_x509_certificate :: '1.2.840.113549.1.9.22.1' // certBag type of X.509 certificates
c_oid_friendly_name :: '1.2.840.113549.1.9.20' // friendlyName attribute, the alias
c_oid_local_key_id :: '1.2.840.113549.1.9.21' // localKeyId attribute, links a key to its certificate
c_oid_trusted_key_usage :: '2.16.840.1.113894.746875.1.1' // Oracle attribute of trusted certificates
c_oid_any_extended_key_usage :: '2.5.29.37.0' // anyExtendedKeyUsage
c_oid_pbes2 :: '1.2.840.113549.1.5.13' // PBES2 (RFC 8018)
c_oid_pbkdf2 :: '1.2.840.113549.1.5.12' // PBKDF2 (RFC 8018)
c_oid_pbmac1 :: '1.2.840.113549.1.5.14' // PBMAC1 (RFC 8018, RFC 9579)
c_oid_hmac_sha1 :: '1.2.840.113549.2.7' // hmacWithSHA1
c_oid_hmac_sha224 :: '1.2.840.113549.2.8' // hmacWithSHA224
c_oid_hmac_sha256 :: '1.2.840.113549.2.9' // hmacWithSHA256
c_oid_hmac_sha384 :: '1.2.840.113549.2.10' // hmacWithSHA384
c_oid_hmac_sha512 :: '1.2.840.113549.2.11' // hmacWithSHA512
c_oid_aes128_cbc :: '2.16.840.1.101.3.4.1.2' // aes128-CBC
c_oid_aes192_cbc :: '2.16.840.1.101.3.4.1.22' // aes192-CBC
c_oid_aes256_cbc :: '2.16.840.1.101.3.4.1.42' // aes256-CBC
c_oid_des_ede3_cbc :: '1.2.840.113549.3.7' // des-ede3-cbc
c_oid_pbe_sha1_3des :: '1.2.840.113549.1.12.1.3' // pbeWithSHAAnd3-KeyTripleDES-CBC
c_oid_pbe_sha1_rc2_128 :: '1.2.840.113549.1.12.1.5' // pbeWithSHAAnd128BitRC2-CBC
c_oid_pbe_sha1_rc2_40 :: '1.2.840.113549.1.12.1.6' // pbeWithSHAAnd40BitRC2-CBC

c_pkcs12_key_id :: u8(1) // PKCS#12 KDF id of cipher keys
c_pkcs12_iv_id :: u8(2) // PKCS#12 KDF id of IVs
c_pkcs12_mac_id :: u8(3) // PKCS#12 KDF id of MAC keys
c_max_rounds :: 10000000 // highest accepted KDF and MAC iteration count

fn hash_of_hmac_oid(oid &asn1.Element) !rsa.Hash {
	if oid.is_oid(c_oid_hmac_sha1) {
		return .sha1
	}
	if oid.is_oid(c_oid_hmac_sha224) {
		return .sha224
	}
	if oid.is_oid(c_oid_hmac_sha256) {
		return .sha256
	}
	if oid.is_oid(c_oid_hmac_sha384) {
		return .sha384
	}
	if oid.is_oid(c_oid_hmac_sha512) {
		return .sha512
	}
	return error('keystore: unsupported PBKDF2 PRF ${oid_text(oid)}'@error)
}

fn oid_text(oid &asn1.Element) string {
	return oid.oid_value(context.error_allocator) or { '?' }
}

// read_rounds returns iteration count INTEGER of `r`, or an error if it is not 1 to `c_max_rounds`.
fn read_rounds(r &asn1.Reader) !int {
	rounds :: r.read_integer_i64()!
	if rounds < 1 || rounds > c_max_rounds {
		return error('keystore: iteration count must be 1 to ${c_max_rounds}, got ${rounds}'@error)
	}
	return int(rounds)
}

fn hash_hmac(hash rsa.Hash, key []u8, msg []u8, out &[]u8, alloc mem.Allocator) {
	match hash {
		.sha1 { hmac.hmac(sha1.make_hasher(), key, msg, out, alloc) or { panic(err.msg()) } }
		.sha224 { hmac.hmac(sha256.make_hasher224(), key, msg, out, alloc) or { panic(err.msg()) } }
		.sha256 { hmac.hmac(sha256.make_hasher(), key, msg, out, alloc) or { panic(err.msg()) } }
		.sha384 { hmac.hmac(sha512.make_hasher384(), key, msg, out, alloc) or { panic(err.msg()) } }
		.sha512 { hmac.hmac(sha512.make_hasher(), key, msg, out, alloc) or { panic(err.msg()) } }
	}
}

fn hash_pbkdf2(hash rsa.Hash, password []u8, salt []u8, rounds int, out &[]u8, alloc mem.Allocator) ! {
	match hash {
		.sha1 { pbkdf2.key(sha1.make_hasher(), password, salt, rounds, out, alloc)! }
		.sha224 { pbkdf2.key(sha256.make_hasher224(), password, salt, rounds, out, alloc)! }
		.sha256 { pbkdf2.key(sha256.make_hasher(), password, salt, rounds, out, alloc)! }
		.sha384 { pbkdf2.key(sha512.make_hasher384(), password, salt, rounds, out, alloc)! }
		.sha512 { pbkdf2.key(sha512.make_hasher(), password, salt, rounds, out, alloc)! }
	}
}

fn hash_pkcs12_key(hash rsa.Hash, password []u8, salt []u8, id u8, rounds int, out &[]u8, alloc mem.Allocator) ! {
	match hash {
		.sha1 { pkcs12_key(sha1.make_hasher(), password, salt, id, rounds, out, alloc)! }
		.sha224 { pkcs12_key(sha256.make_hasher224(), password, salt, id, rounds, out, alloc)! }
		.sha256 { pkcs12_key(sha256.make_hasher(), password, salt, id, rounds, out, alloc)! }
		.sha384 { pkcs12_key(sha512.make_hasher384(), password, salt, id, rounds, out, alloc)! }
		.sha512 { pkcs12_key(sha512.make_hasher(), password, salt, id, rounds, out, alloc)! }
	}
}

// pkcs12_key writes key material `id` (`c_pkcs12_key_id`, `c_pkcs12_iv_id` or `c_pkcs12_mac_id`) of RFC 7292 appendix B to `out`.
// NOTE: `password` is a BMPString with two trailing zero bytes
fn pkcs12_key(h $T, password []u8, salt []u8, id u8, rounds int, out &[]u8, a mem.Allocator) ! {
	if rounds < 1 {
		return error('keystore: PKCS#12 iteration count must be at least 1, got ${rounds}'@error)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	block :: h.block_size()
	size :: h.size()
	salt_len :: (salt.len + block - 1) / block * block
	password_len :: (password.len + block - 1) / block * block
	// input is I = S || P
	input := []u8{len: salt_len + password_len, @allocator: alloc}
	diversifier := []u8{len: block, init: id, @allocator: alloc}
	hash := []u8{len: size, @allocator: alloc}
	defer {
		input.free()
		diversifier.free()
		hash.free()
	}
	for i in 0..salt_len {
		input[i] = salt[i % salt.len]
	}
	for i in 0..password_len {
		input[salt_len + i] = password[i % password.len]
	}
	for start := 0; start < out.len; start += size {
		hasher := h
		hasher.write(diversifier)
		hasher.write(input)
		hasher.sum(&hash) or { panic(err.msg()) }
		for _ in 1..rounds {
			hasher = h
			hasher.write(hash)
			hasher.sum(&hash) or { panic(err.msg()) }
		}
		count :: int_min(size, out.len - start)
		for i in 0..count {
			out[start + i] = hash[i]
		}
		if start + size >= out.len {
			break
		}
		// I_j = (I_j + B + 1) mod 2^(8 * block) for all blocks I_j of I, B is the hash repeated to a block
		for j := 0; j < input.len; j += block {
			carry := u32(1)
			for i := block - 1; i >= 0; i-- {
				total :: u32(input[j + i]) + u32(hash[i % size]) + carry
				input[j + i] = u8(total & 0xff)
				carry = total >> 8
			}
		}
	}
}

fn check_cbc_input(iv []u8, data []u8, block int) ! {
	// NOTE: CBC decryption of checked input can only fail on padding, which means a wrong password
	if iv.len != block {
		return error('keystore: IV must be ${block} bytes, got ${iv.len}'@error)
	}
	if data.len == 0 || data.len % block != 0 {
		return error('keystore: encrypted data must be a positive multiple of ${block} bytes, got ${data.len}'@error)
	}
}

// decrypt returns `data` decrypted with `password` by DER AlgorithmIdentifier `algorithm`.
fn decrypt(algorithm []u8, password string, data []u8, alloc mem.Allocator) ![]u8 {
	reader := asn1.make_reader(algorithm)
	identifier := reader.read_sequence()!
	reader.check_empty()!
	oid :: identifier.read_expect(asn1.c_tag_oid)!
	params := identifier.read_sequence()!
	identifier.check_empty()!
	if oid.is_oid(c_oid_pbes2) {
		return decrypt_pbes2(&params, password, data, alloc)
	}
	key_len := 0
	if oid.is_oid(c_oid_pbe_sha1_3des) {
		key_len = 24
	} else if oid.is_oid(c_oid_pbe_sha1_rc2_128) {
		key_len = 16
	} else if oid.is_oid(c_oid_pbe_sha1_rc2_40) {
		key_len = 5
	} else {
		return error('keystore: unsupported encryption algorithm ${oid_text(&oid)}'@error)
	}
	salt :: params.read_octet_string()!
	rounds :: read_rounds(&params)!
	params.check_empty()!
	password_bmp := utf16_be(password, true, alloc)
	key := []u8{len: key_len, @allocator: alloc}
	iv := []u8{len: des.block_size, @allocator: alloc}
	defer {
		password_bmp.free()
		key.free()
		iv.free()
	}
	check_cbc_input(iv, data, des.block_size)!
	pkcs12_key(sha1.make_hasher(), password_bmp, salt, c_pkcs12_key_id, rounds, &key, alloc)!
	pkcs12_key(sha1.make_hasher(), password_bmp, salt, c_pkcs12_iv_id, rounds, &iv, alloc)!
	plain := if key_len == 24 {
		des.triple_cbc_decrypt(key, iv, data, alloc) or { return error('wrong password', code: c_err_wrong_password) }
	} else {
		rc2.cbc_decrypt(key, key_len * 8, iv, data, alloc) or { return error('wrong password', code: c_err_wrong_password) }
	}
	return plain
}

fn decrypt_pbes2(params &asn1.Reader, password string, data []u8, alloc mem.Allocator) ![]u8 {
	kdf := params.read_sequence()!
	kdf_oid :: kdf.read_expect(asn1.c_tag_oid)!
	if !kdf_oid.is_oid(c_oid_pbkdf2) {
		return error('keystore: unsupported PBES2 key derivation ${oid_text(&kdf_oid)}'@error)
	}
	kdf_params := kdf.read_sequence()!
	kdf.check_empty()!
	pbkdf2_params := read_pbkdf2_params(&kdf_params)!
	scheme := params.read_sequence()!
	params.check_empty()!
	scheme_oid :: scheme.read_expect(asn1.c_tag_oid)!
	iv :: scheme.read_octet_string()!
	scheme.check_empty()!
	cipher_key_len := 0
	if scheme_oid.is_oid(c_oid_aes128_cbc) {
		cipher_key_len = 16
	} else if scheme_oid.is_oid(c_oid_aes192_cbc) || scheme_oid.is_oid(c_oid_des_ede3_cbc) {
		cipher_key_len = 24
	} else if scheme_oid.is_oid(c_oid_aes256_cbc) {
		cipher_key_len = 32
	} else {
		return error('keystore: unsupported PBES2 cipher ${oid_text(&scheme_oid)}'@error)
	}
	if pbkdf2_params.key_len != 0 && pbkdf2_params.key_len != cipher_key_len {
		return error('keystore: PBES2 key length ${pbkdf2_params.key_len} does not match cipher'@error)
	}
	is_des :: scheme_oid.is_oid(c_oid_des_ede3_cbc)
	check_cbc_input(iv, data, if is_des { des.block_size } else { aes.block_size })!
	password_bytes := password.bytes(alloc)
	key := []u8{len: cipher_key_len, @allocator: alloc}
	defer {
		password_bytes.free()
		key.free()
	}
	hash_pbkdf2(pbkdf2_params.prf, password_bytes, pbkdf2_params.salt, pbkdf2_params.rounds, &key, alloc)!
	plain := if is_des {
		des.triple_cbc_decrypt(key, iv, data, alloc) or { return error('wrong password', code: c_err_wrong_password) }
	} else {
		aes.cbc_decrypt(key, iv, data, alloc) or { return error('wrong password', code: c_err_wrong_password) }
	}
	return plain
}

// Pbkdf2Params are PBKDF2-params of RFC 8018.
// NOTE: `salt` is a *view* into DER, `key_len` is 0 if absent
struct Pbkdf2Params {
	salt    []u8
	rounds  int
	key_len int
	prf     rsa.Hash
}

fn read_pbkdf2_params(r &asn1.Reader) !Pbkdf2Params {
	params := Pbkdf2Params{
		salt:   r.read_octet_string()!
		rounds: read_rounds(r)!
		prf:    .sha1
	}
	if r.has_tag(asn1.c_tag_integer) {
		key_len :: r.read_integer_i64()!
		if key_len < 1 || key_len > 64 {
			return error('keystore: PBKDF2 key length must be 1 to 64, got ${key_len}'@error)
		}
		params.key_len = int(key_len)
	}
	if !r.is_empty() {
		prf_identifier := r.read_sequence()!
		prf_oid :: prf_identifier.read_expect(asn1.c_tag_oid)!
		params.prf = hash_of_hmac_oid(&prf_oid)!
	}
	r.check_empty()!
	return params
}

// check_mac checks MacData `mac_data` of AuthenticatedSafe `content` with `password`.
fn check_mac(mac_data &asn1.Reader, password string, content []u8, alloc mem.Allocator) ! {
	digest_info := mac_data.read_sequence()!
	algorithm := digest_info.read_sequence()!
	digest_oid :: algorithm.read_expect(asn1.c_tag_oid)!
	if digest_oid.is_oid(c_oid_pbmac1) {
		return error('keystore: PKCS#12 PBMAC1 MACs (RFC 9579) are not supported'@error)
	}
	hash :: x509.hash_of_digest_oid(&digest_oid) or {
		return error('keystore: unsupported PKCS#12 MAC digest ${oid_text(&digest_oid)}'@error)
	}
	expected :: digest_info.read_octet_string()!
	digest_info.check_empty()!
	salt :: mac_data.read_octet_string()!
	rounds := 1
	if mac_data.has_tag(asn1.c_tag_integer) {
		rounds = read_rounds(mac_data)!
	}
	mac_data.check_empty()!
	password_bmp := utf16_be(password, true, alloc)
	key := []u8{len: hash.digest_size(), @allocator: alloc}
	mac := []u8{len: hash.digest_size(), @allocator: alloc}
	defer {
		password_bmp.free()
		key.free()
		mac.free()
	}
	hash_pkcs12_key(hash, password_bmp, salt, c_pkcs12_mac_id, rounds, &key, alloc)!
	hash_hmac(hash, key, content, &mac, alloc)
	if !hmac.equal(mac, expected) {
		return error('keystore: wrong store password or corrupted keystore, the PKCS#12 MAC does not match'@error, code: c_err_wrong_password)
	}
}

enum BagKind {
	key
	shrouded_key
	cert
	secret
}

// NOTE: `value` and `local_key_id` are *views* into the keystore or decrypted data
struct SafeBag {
	kind          BagKind
	value         []u8 // PrivateKeyInfo, EncryptedPrivateKeyInfo or certificate DER
	friendly_name string
	local_key_id  []u8
	is_trusted    bool
}

struct Pkcs12Reader {
	alloc          mem.Allocator
	store_password string
	key_password   string
	bags           []SafeBag
	buffers        [][]u8 // decrypted SafeContents
}

fn (r &Pkcs12Reader) free() {
	for bag in r.bags {
		free_string(bag.friendly_name, r.alloc)
	}
	r.bags.free()
	for buffer in r.buffers {
		buffer.free()
	}
	r.buffers.free()
}

fn read_pkcs12(data []u8, store_password string, key_password string, alloc mem.Allocator) !Keystore {
	top := asn1.make_reader(data)
	pfx := top.read_sequence()!
	top.check_empty()!
	version :: pfx.read_integer_i64()!
	if version != 3 {
		return error('keystore: unsupported PKCS#12 version ${version}'@error)
	}
	auth_safe := pfx.read_sequence()!
	if !auth_safe.read_expect(asn1.c_tag_oid)!.is_oid(pkcs7.c_oid_data) {
		return error('keystore: PKCS#12 keystores with public key integrity are not supported'@error)
	}
	auth_content := auth_safe.read_explicit(0)!
	auth_safe.check_empty()!
	content :: auth_content.read_octet_string()!
	auth_content.check_empty()!
	if !pfx.is_empty() {
		mac_data := pfx.read_sequence()!
		pfx.check_empty()!
		check_mac(&mac_data, store_password, content, alloc)!
	}
	r := Pkcs12Reader{
		alloc:          alloc
		store_password: store_password
		key_password:   if key_password.len == 0 { store_password } else { key_password }
		bags:           []SafeBag{@allocator: alloc}
		buffers:        [][]u8{@allocator: alloc}
	}
	defer {
		r.free()
	}
	contents_top := asn1.make_reader(content)
	contents := contents_top.read_sequence()!
	contents_top.check_empty()!
	for !contents.is_empty() {
		info := contents.read_sequence()!
		content_type :: info.read_expect(asn1.c_tag_oid)!
		explicit := info.read_explicit(0)!
		info.check_empty()!
		if content_type.is_oid(pkcs7.c_oid_data) {
			r.read_safe_contents(explicit.read_octet_string()!)!
		} else if content_type.is_oid(c_oid_encrypted_data) {
			encrypted_data := explicit.read_sequence()!
			encrypted_data.read_integer_i64()!
			content_info := encrypted_data.read_sequence()!
			encrypted_data.check_empty()!
			content_info.read_expect(asn1.c_tag_oid)!
			algorithm :: content_info.read_expect(asn1.c_tag_sequence)!
			encrypted :: content_info.read_expect(asn1.context_tag(0, false)!)!
			content_info.check_empty()!
			plain := decrypt(algorithm.raw, store_password, encrypted.content, alloc) or {
				return error('keystore: cannot decrypt PKCS#12 certificates: ${err.msg()}'@error, code: err.code)
			}
			r.buffers << plain
			r.read_safe_contents(plain)!
		} else {
			return error('keystore: unsupported PKCS#12 content type ${oid_text(&content_type)}'@error)
		}
		explicit.check_empty()!
	}
	return r.make_keystore()
}

// read_safe_contents appends the bags of SafeContents `data` to `r.bags`.
// NOTE: nested SafeContents, CRL bags and certificates other than X.509 are skipped
fn (r &Pkcs12Reader) read_safe_contents(data []u8) ! {
	top := asn1.make_reader(data)
	contents := top.read_sequence()!
	top.check_empty()!
	for !contents.is_empty() {
		bag_reader := contents.read_sequence()!
		bag_oid :: bag_reader.read_expect(asn1.c_tag_oid)!
		value_reader := bag_reader.read_explicit(0)!
		bag := SafeBag{}
		if bag_oid.is_oid(c_oid_key_bag) {
			bag.kind = .key
			bag.value = value_reader.read_element()!.raw
		} else if bag_oid.is_oid(c_oid_shrouded_key_bag) {
			bag.kind = .shrouded_key
			bag.value = value_reader.read_element()!.raw
		} else if bag_oid.is_oid(c_oid_cert_bag) {
			cert_bag := value_reader.read_sequence()!
			if !cert_bag.read_expect(asn1.c_tag_oid)!.is_oid(c_oid_x509_certificate) {
				continue
			}
			value := cert_bag.read_explicit(0)!
			cert_bag.check_empty()!
			bag.kind = .cert
			bag.value = value.read_octet_string()!
			value.check_empty()!
		} else if bag_oid.is_oid(c_oid_secret_bag) {
			bag.kind = .secret
			value_reader.read_element()!
		} else {
			continue
		}
		value_reader.check_empty()!
		r.read_bag_attributes(&bag_reader, &bag) or {
			free_string(bag.friendly_name, r.alloc)
			return err
		}
		r.bags << bag
	}
}

// read_bag_attributes sets alias, local key id and trust of `bag` from the attributes in `bag_reader`.
fn (r &Pkcs12Reader) read_bag_attributes(bag_reader &asn1.Reader, bag &SafeBag) ! {
	if bag_reader.has_tag(asn1.c_tag_set) {
		attributes := bag_reader.read_set()!
		for !attributes.is_empty() {
			attribute := attributes.read_sequence()!
			attribute_oid :: attribute.read_expect(asn1.c_tag_oid)!
			values := attribute.read_set()!
			attribute.check_empty()!
			if attribute_oid.is_oid(c_oid_friendly_name) {
				free_string(bag.friendly_name, r.alloc)
				bag.friendly_name = ''
				bag.friendly_name = values.read_element()!.string_value(r.alloc)!
			} else if attribute_oid.is_oid(c_oid_local_key_id) {
				bag.local_key_id = values.read_octet_string()!
			} else if attribute_oid.is_oid(c_oid_trusted_key_usage) {
				bag.is_trusted = true
			}
		}
	}
	bag_reader.check_empty()!
}

// make_keystore returns the key entries of `r.bags` with their chains, then the trusted certificate entries.
fn (r &Pkcs12Reader) make_keystore() !Keystore {
	alloc :: r.alloc
	certs := []x509.Certificate{@allocator: alloc}
	cert_key_ids := [][]u8{@allocator: alloc}
	defer {
		for cert in certs {
			cert.free()
		}
		certs.free()
		cert_key_ids.free()
	}
	for bag in r.bags {
		if bag.kind == .cert {
			certs << x509.parse_certificate(bag.value, alloc) or {
				return error('keystore: invalid certificate in PKCS#12 keystore: ${err.msg()}'@error)
			}
			cert_key_ids << bag.local_key_id
		}
	}
	ks := Keystore{
		format:  .pkcs12
		entries: []Entry{@allocator: alloc}
	}
	for bag in r.bags {
		if bag.kind != .key && bag.kind != .shrouded_key {
			continue
		}
		entry := Entry{
			alias:        clone_string(bag.friendly_name, alloc)
			certificates: [][]u8{@allocator: alloc}
			allocator:    alloc
		}
		if bag.local_key_id.len > 0 {
			for i, key_id in cert_key_ids {
				if key_id == bag.local_key_id {
					append_chain(&entry, certs, i, alloc)
					break
				}
			}
		}
		r.set_entry_key(&entry, &bag) or {
			entry.free()
			ks.free()
			return err
		}
		ks.entries << entry
	}
	for bag in r.bags {
		if bag.kind == .secret {
			ks.entries << Entry{
				alias:        clone_string(bag.friendly_name, alloc)
				certificates: [][]u8{@allocator: alloc}
				note:         'secret key entries are not supported'@(alloc)
				allocator:    alloc
			}
		}
		// like `keytool`, only certificates with the trusted key usage attribute are entries
		if bag.kind != .cert || !bag.is_trusted || r.has_key_with_id(bag.local_key_id) {
			continue
		}
		entry := Entry{
			alias:        clone_string(bag.friendly_name, alloc)
			certificates: [][]u8{@allocator: alloc}
			allocator:    alloc
		}
		entry.certificates << bag.value.clone(alloc)
		ks.entries << entry
	}
	return ks
}

fn (r &Pkcs12Reader) has_key_with_id(local_key_id []u8) bool {
	if local_key_id.len == 0 {
		return false
	}
	for bag in r.bags {
		if (bag.kind == .key || bag.kind == .shrouded_key) && bag.local_key_id == local_key_id {
			return true
		}
	}
	return false
}

// set_entry_key sets private key of `entry` from key bag `bag`.
fn (r &Pkcs12Reader) set_entry_key(entry &Entry, bag &SafeBag) ! {
	if bag.kind == .key {
		set_private_key(entry, bag.value) or { return error(key_error_message(bag.friendly_name, err), code: err.code) }
		return
	}
	top := asn1.make_reader(bag.value)
	info := top.read_sequence()!
	algorithm :: info.read_expect(asn1.c_tag_sequence)!
	encrypted :: info.read_octet_string()!
	info.check_empty()!
	plain := decrypt_key(algorithm.raw, r.key_password, encrypted, r.alloc) or {
		if err.code != c_err_wrong_password || r.key_password == r.store_password {
			return error(key_error_message(bag.friendly_name, err), code: err.code)
		}
		decrypt_key(algorithm.raw, r.store_password, encrypted, r.alloc) or {
			return error(key_error_message(bag.friendly_name, err), code: err.code)
		}
	}
	defer {
		plain.free()
	}
	set_private_key(entry, plain) or { return error(key_error_message(bag.friendly_name, err), code: err.code) }
}

// key_error_message returns message of key error `err` of alias `alias_name`, allocated via `context.error_allocator`.
fn key_error_message(alias_name string, err IError) string {
	if err.code == c_err_wrong_password {
		return 'keystore: wrong key password for alias "${alias_name}"'@error
	}
	return 'keystore: private key of alias "${alias_name}": ${err.msg()}'@error
}

// decrypt_key returns `data` decrypted like `decrypt`.
fn decrypt_key(algorithm []u8, password string, data []u8, alloc mem.Allocator) ![]u8 {
	plain := decrypt(algorithm, password, data, alloc)!
	reader := asn1.make_reader(plain)
	reader.read_element() or {
		plain.free()
		return error('wrong password', code: c_err_wrong_password)
	}
	if !reader.is_empty() {
		plain.free()
		return error('wrong password', code: c_err_wrong_password)
	}
	return plain
}

// append_chain appends copies of `certs[leaf]` and its issuers in `certs` to the certificates of `entry`.
fn append_chain(entry &Entry, certs []x509.Certificate, leaf int, alloc mem.Allocator) {
	entry.certificates << certs[leaf].raw.clone(alloc)
	current := leaf
	for entry.certificates.len < certs.len {
		cert := &certs[current]
		if cert.raw_issuer == cert.raw_subject {
			return
		}
		next := -1
		for i in 0..certs.len {
			if certs[i].raw_subject == cert.raw_issuer {
				next = i
				break
			}
		}
		if next < 0 {
			return
		}
		entry.certificates << certs[next].raw.clone(alloc)
		current = next
	}
}
