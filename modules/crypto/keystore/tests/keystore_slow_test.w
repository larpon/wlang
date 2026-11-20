$test {
	backends: c, jit // TODO: 10000 and more KDF iterations and RSA 2048 key generation are too slow for the VM
}

// See `keystore_test.w` for how the test keystores are made.
$import crypto.keystore
$import os

$load './keystore_check.w'

c_debug_fingerprint :: '8e93f3176c17b5979a39f309d4b2004cdce32ea84c0c95d808413ca401a35a94' // debug.p12 certificate
c_ca_fingerprint :: '7d9e6c4d738944172f04a601d3e558ec31dff1d036f6d9cefda32c12fce80ceb' // multi.p12 alias `ca`
c_first_fingerprint :: 'fe8bba1c6afe721b8aa5d58639472989c352f441a9c1beee00f798b43c3765c5' // multi.p12 alias `first`
c_second_fingerprint :: 'bae238dbf832fadff427abcf43b0a6a5d2ae849848a4e81e2b79b9bf6c5213b7' // multi.p12 alias `second`
c_legacy_fingerprint :: 'c15837a03d89e9be30e7be64bf89a1e11b8037ea9576d13f3e412a7ed9e34f4e' // legacy.p12 certificate
c_key_fingerprint :: 'db67d16524bf0934cefee4bc281954238df187a7057e0346a4f04063cdd52457' // secret.p12 alias `key`

fn check_multi(ks &keystore.Keystore) {
	assert ks.entries.len == 4
	check_entry(ks, 'ca', [c_ca_fingerprint], 'cdccdd118bc4d0337ba6c55ffa14fda5')
	check_entry(ks, 'first', [c_first_fingerprint, c_ca_fingerprint], '9589f09d618171fed00d8d42fd865ae0')
	check_entry(ks, 'Second', [c_second_fingerprint], 'c57b2d7c79a1b04315c5f89059cd43ce')
	check_entry(ks, 'trusted', [c_debug_fingerprint], '')
}

fn test_read_keytool_pkcs12() ! {
	ks := keystore.read_file(os.join_path(@code.dir, 'debug.p12'), 'android', 'android')!
	defer {
		ks.free()
	}
	assert ks.format == .pkcs12
	assert ks.entries.len == 1
	check_entry(&ks, 'androiddebugkey', [c_debug_fingerprint], 'bc4c119394b71db7bdee88ce38093d23')
}

fn test_read_keytool_legacy_pkcs12() ! {
	ks := read_test_keystore('legacy.p12', 'android', '')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 1
	check_entry(&ks, 'androiddebugkey', [c_legacy_fingerprint], 'd4a527c8743d0424b543557859852bf0')
}

fn test_read_keytool_multi_pkcs12() ! {
	ks := read_test_keystore('multi.p12', 'secret', '')!
	defer {
		ks.free()
	}
	check_multi(&ks)
}

fn test_read_keytool_pkcs12_secret_key() ! {
	ks := read_test_keystore('secret.p12', 'android', '')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 2
	check_entry(&ks, 'key', [c_key_fingerprint], 'd24dc70dd00dc995a6926e2c20d765f3')
	secret := ks.entry('secret') or { panic('no secret entry') }
	assert !secret.has_private_key
	assert secret.certificates.len == 0
	assert secret.note == 'secret key entries are not supported'
	keystore.write_pkcs12(ks.entries, 'android') or {
		assert err.msg() == 'keystore: entry "secret" can not be written: secret key entries are not supported'
		return
	}
	assert false
}

fn test_read_keytool_pkcs12_wrong_password() {
	read_test_keystore('debug.p12', 'Android', '') or {
		assert err.msg().contains('wrong store password')
		assert err.code == keystore.c_err_wrong_password
		return
	}
	assert false
}

fn test_write_pkcs12() ! {
	ks := read_test_keystore('multi.p12', 'secret', '')!
	defer {
		ks.free()
	}
	data := keystore.write_pkcs12(ks.entries, 'w-pass')!
	defer {
		data.free()
	}
	back := keystore.read(data, 'w-pass', '')!
	defer {
		back.free()
	}
	check_multi(&back)
	keystore.read(data, 'secret', '') or {
		assert err.code == keystore.c_err_wrong_password
		return
	}
	assert false
}

fn test_write_trusted_certificate_only() ! {
	ks := read_test_keystore('multi.p12', 'secret', '')!
	defer {
		ks.free()
	}
	trusted := ks.entry('trusted') or { panic('no trusted entry') }
	data := keystore.write_pkcs12([trusted], 'w-pass')!
	defer {
		data.free()
	}
	back := keystore.read(data, 'w-pass', '')!
	defer {
		back.free()
	}
	assert back.entries.len == 1
	check_entry(&back, 'trusted', [c_debug_fingerprint], '')
}

fn test_generate_pkcs12() ! {
	data := keystore.generate_pkcs12('androiddebugkey', 'CN=,OU=,O=,L=,S=,C=US', 10000, 'android')!
	defer {
		data.free()
	}
	ks := keystore.read(data, 'android', 'android')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 1
	entry := ks.entry('androiddebugkey') or { panic('no entry') }
	assert entry.has_private_key
	assert entry.certificates.len == 1
	assert entry.private_key.public_key.n.bit_len() == 2048
}
