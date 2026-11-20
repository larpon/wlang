// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `keystore` reads PKCS#12 and JKS keystores and writes PKCS#12 keystores like `keytool`.
//
// ```w
// ks := keystore.read_file('debug.keystore', 'android', 'android')!
// entry := ks.entry('androiddebugkey') or { return error('no such alias') }
// ```
//
// NOTE: only RSA private keys are read, other keys and secret keys are entries with a `note`
// NOTE: JCEKS keystores, BER encoded PKCS#12 files (indefinite lengths, constructed OCTET STRINGs) and PBMAC1 MACs (RFC 9579) is NOT supported
$import mem
$import os
$import crypto.rsa
$import crypto.x509
$import encoding.asn1

$load './pkcs12.w'
$load './pkcs12_write.w'
$load './jks.w'

pub c_err_wrong_password :: 1 // error code of a wrong store or key password

pub enum KeystoreFormat {
	pkcs12
	jks
}

// NOTE: an entry without private key is a trusted certificate, or a key entry of an unsupported key type with reason in `note`
pub struct Entry {
	alias           string
	has_private_key bool
	private_key     rsa.PrivateKey
	certificates    [][]u8 // DER certificate chain
	note            string
	allocator       mem.Allocator
}

pub struct Keystore {
	format  KeystoreFormat
	entries []Entry
}

// read returns keystore in `data`, PKCS#12 or JKS.
pub fn read(data []u8, store_password string, key_password string, a mem.Allocator) !Keystore {
	alloc :: __pick_allocator(a, context.@allocator)
	if data.len >= 4 {
		magic :: u32_be(data, 0)
		if magic == c_jks_magic {
			return read_jks(data, store_password, key_password, alloc)
		}
		if magic == c_jceks_magic {
			return error('keystore: JCEKS keystores are not supported, convert them with `keytool -importkeystore`'@error)
		}
	}
	if data.len > 0 && data[0] == asn1.c_tag_sequence {
		return read_pkcs12(data, store_password, key_password, alloc)
	}
	return error('keystore: unknown keystore format'@error)
}

// read_file returns keystore in file `path`, see `read`.
pub fn read_file(path string, store_password string, key_password string, a mem.Allocator) !Keystore {
	alloc :: __pick_allocator(a, context.@allocator)
	data := os.read_bytes(path, alloc)!
	defer {
		data.free()
	}
	return read(data, store_password, key_password, alloc)
}

pub fn (k &Keystore) entry(alias_name string) ?Entry {
	for entry in k.entries {
		if is_same_alias(entry.alias, alias_name) {
			return entry
		}
	}
	return none
}

// free frees entries of `k`.
// NOTE: big integers of private keys are not freed
pub fn (k &Keystore) free() {
	for entry in k.entries {
		entry.free()
	}
	k.entries.free()
}

// new_entry returns a key entry of alias `alias_name` with `key` and certificate chain `chain` (DER, leaf first).
// NOTE: the entry has copies of `alias_name` and `chain`
pub fn new_entry(alias_name string, key rsa.PrivateKey, chain [][]u8, a mem.Allocator) Entry {
	alloc :: __pick_allocator(a, context.@allocator)
	certificates := [][]u8{cap: chain.len, @allocator: alloc}
	for cert in chain {
		certificates << cert.clone(alloc)
	}
	return Entry{
		alias:           clone_string(alias_name, alloc)
		has_private_key: true
		private_key:     key
		certificates:    certificates
		allocator:       alloc
	}
}

// generate_pkcs12 returns a PKCS#12 keystore with a new RSA 2048 key and a self signed certificate for
// distinguished name `dname` valid for `validity_days`, like `keytool -genkeypair`.
pub fn generate_pkcs12(alias_name string, dname string, validity_days int, password string, a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	key :: rsa.generate_key(rsa.default_bits)!
	subject := x509.parse_dn(dname, alloc)!
	defer {
		subject.free()
	}
	cert := x509.create_self_signed(&key, &subject, validity_days: validity_days, allocator: alloc)!
	entry := new_entry(alias_name, key, [cert], alloc)
	defer {
		cert.free()
		entry.free()
	}
	return write_pkcs12([entry], password, alloc)
}

// free frees alias, certificates and note of `e`.
// NOTE: big integers of the private key are not freed
pub fn (e &Entry) free() {
	free_string(e.alias, e.allocator)
	for cert in e.certificates {
		cert.free()
	}
	e.certificates.free()
	free_string(e.note, e.allocator)
}

fn clone_string(text string, alloc mem.Allocator) string {
	return if text.len == 0 { '' } else { text.clone(alloc) }
}

fn free_string(text string, alloc mem.Allocator) {
	if text.len > 0 {
		alloc.free(text.str)
	}
}

fn is_same_alias(x string, y string) bool {
	if x.len != y.len {
		return false
	}
	for i in 0..int(x.len) {
		if ascii_lower(x.at(i)) != ascii_lower(y.at(i)) {
			return false
		}
	}
	return true
}

fn ascii_lower(c u8) u8 {
	return if c >= `A` && c <= `Z` { c + 32 } else { c }
}

fn u32_be(data []u8, at int) u32 {
	return (u32(data[at]) << 24) | (u32(data[at + 1]) << 16) | (u32(data[at + 2]) << 8) | u32(data[at + 3])
}

fn utf16_be(text string, is_terminated bool, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	runes := text.runes(alloc)
	defer {
		runes.free()
	}
	out := []u8{cap: runes.len * 2 + 2, @allocator: alloc}
	for r in runes {
		code := u32(r)
		if code >= 0x10000 {
			high :: u32(0xd800) + ((code - 0x10000) >> 10)
			low :: u32(0xdc00) + ((code - 0x10000) & 0x3ff)
			out << u8(high >> 8)
			out << u8(high & 0xff)
			out << u8(low >> 8)
			out << u8(low & 0xff)
		} else {
			out << u8(code >> 8)
			out << u8(code & 0xff)
		}
	}
	if is_terminated {
		out << 0
		out << 0
	}
	return out
}

fn check_certificate(der []u8) ! {
	cert := x509.parse_certificate(der) or {
		return error('keystore: invalid certificate: ${err.msg()}'@error)
	}
	cert.free()
}

// set_private_key sets private key of `entry` from PKCS#8 `der`, or its note if the key is not RSA.
fn set_private_key(entry &Entry, der []u8) ! {
	reader := asn1.make_reader(der)
	info := reader.read_sequence()!
	info.read_integer_i64()!
	algorithm := info.read_sequence()!
	oid :: algorithm.read_expect(asn1.c_tag_oid)!
	if !oid.is_oid(x509.c_oid_rsa_encryption) {
		free_string(entry.note, entry.allocator)
		entry.note = 'private key algorithm ${oid_text(&oid)} is not supported'@(entry.allocator)
		return
	}
	entry.private_key = x509.parse_pkcs8_private_key(der)!
	entry.has_private_key = true
}
