// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import crypto.keystore
$import crypto.sha256
$import encoding.hex
$import os

fn read_test_file(name string) []u8 {
	return os.read_bytes(os.join_path(@code.dir, name, context.temp_allocator)) or { panic(err.msg()) }
}

fn read_test_keystore(name string, store_password string, key_password string) !keystore.Keystore {
	data := read_test_file(name)
	defer {
		data.free()
	}
	return keystore.read(data, store_password, key_password)
}

fn check_entry(ks &keystore.Keystore, alias_name string, fingerprints []string, modulus_prefix string) {
	entry := ks.entry(alias_name) or { panic('no alias ${alias_name}') }
	assert entry.certificates.len == fingerprints.len
	for i, cert in entry.certificates {
		digest := sha256.sum(cert)
		assert hex.encode(digest) == fingerprints[i]
		digest.free()
	}
	assert entry.has_private_key == (modulus_prefix.len > 0)
	assert entry.note == ''
	if entry.has_private_key {
		key := entry.private_key
		assert key.public_key.n.hex().starts_with(modulus_prefix)
		assert key.p.mul(key.q) == key.public_key.n
	}
}
