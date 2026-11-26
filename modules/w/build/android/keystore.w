// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term
$import encoding.hex
$import crypto.keystore
$import crypto.x509
$import w.build
$import w.build.android.env

pub keystore_password_env :: 'KEYSTORE_PASSWORD' // env variable with the keystore password
pub keystore_alias_password_env :: 'KEYSTORE_ALIAS_PASSWORD' // env variable with the keystore alias password
c_debug_dname :: 'CN=,OU=,O=,L=,S=,C=US' // distinguished name of debug keystore certificates, like vab
c_debug_validity_days :: 10000 // validity of debug keystore certificates, like vab

// Keystore is a keystore file and the alias in it to sign with.
pub struct Keystore {
	path           string
	password       string = 'android'
	alias          string = 'androiddebugkey'
	alias_password string = 'android'
}

// is_debug returns `true` if `ks` is the debug keystore.
pub fn (ks &Keystore) is_debug() bool {
	return os.file_name(ks.path, context.temp_allocator) == 'debug.keystore'
}

// resolve_keystore returns the keystore of `opt`: `-keystore` with the passwords from `KEYSTORE_PASSWORD` and
// `KEYSTORE_ALIAS_PASSWORD`, or the debug keystore without `-keystore`. A `-keystore` that is not a file is an error.
pub fn resolve_keystore(host &env.Env, opt &Options) !Keystore {
	a := opt.allocator
	if opt.keystore != '' && !os.is_file(opt.keystore, a) {
		return error('the keystore "${opt.keystore}" of `-keystore` is not a file'@error)
	}
	if opt.keystore == '' {
		return default_keystore(host, opt.signer, a)!
	}
	// Defaults from Android debug key
	ks := Keystore{
		path: opt.keystore
	}
	password := os.getenv(keystore_password_env, a) or { '' }
	if password != '' {
		ks.password = password
	}
	if opt.keystore_alias != '' {
		ks.alias = opt.keystore_alias
	}
	alias_password := os.getenv(keystore_alias_password_env, a) or { '' }
	if alias_password != '' {
		ks.alias_password = alias_password
	} else if password != '' {
		ks.alias_password = password
	}
	return ks
}

// default_keystore returns the debug keystore located in the cache directory.
// If no debug.keystore can be found it is generated, with `keytool` if `signer` is `tool`.
pub fn default_keystore(host &env.Env, signer string, a mem.Allocator) !Keystore {
	// NOTE use a cache directory to prevent 2 things:
	// 1. Avoid adb error "INSTALL_FAILED_UPDATE_INCOMPATIBLE" between machine reboots
	// 2. Do not pollute current directory / pwd with a debug.keystore
	keystore_dir := os.join_path(build.cache_dir(a), 'android', 'keystore', a)
	os.mkdir_all(keystore_dir, allocator: a)!
	debug_keystore_path := os.join_path_single(keystore_dir, 'debug.keystore', a)
	if os.exists(debug_keystore_path, a) {
		return Keystore{
			path: debug_keystore_path
		}
	}
	if signer == 'tool' {
		return generate_debug_keystore_with_keytool(host, debug_keystore_path, a)!
	}
	return generate_debug_keystore(debug_keystore_path, a)!
}

// generate_debug_keystore writes a PKCS#12 debug keystore with a new RSA 2048 key to `file_path`.
pub fn generate_debug_keystore(file_path string, a mem.Allocator) !Keystore {
	ks := Keystore{
		path: file_path
	}
	data := keystore.generate_pkcs12(ks.alias, c_debug_dname, c_debug_validity_days, ks.password, a)!
	os.write_bytes(file_path, data, a)!
	return ks
}

// generate_debug_keystore_with_keytool generates a debug keystore at `file_path` with `keytool`.
pub fn generate_debug_keystore_with_keytool(host &env.Env, file_path string, a mem.Allocator) !Keystore {
	keytool := host.jdk.tool('keytool')!
	build.run_or_error([
		keytool,
		'-genkeypair',
		'-keystore',
		file_path,
		'-storepass',
		'android',
		'-alias',
		'androiddebugkey',
		'-keypass',
		'android',
		'-keyalg',
		'RSA',
		'-keysize',
		'2048',
		'-validity',
		c_debug_validity_days.str(),
		'-dname',
		c_debug_dname,
	], allocator: a)!
	return Keystore{
		path: file_path
	}
}

// new_release_keystore writes a new PKCS#12 keystore `path` with an RSA 2048 key `key_alias` for signing releases.
// The password comes from `KEYSTORE_PASSWORD` or is asked for. PKCS#12 keystores use it for the key too.
pub fn new_release_keystore(path string, key_alias string, dname string, years int, a mem.Allocator) ! {
	if os.exists(path, a) {
		return error('"${path}" already exists'@error)
	}
	password := os.getenv(keystore_password_env, a) or { '' }
	if password == '' {
		password = term.read_password('Keystore password: ', a)!
		if term.read_password('Repeat the keystore password: ', a)! != password {
			return error('the passwords differ')
		}
	}
	if password.len < 6 {
		return error('the keystore password needs at least 6 characters')
	}
	data := keystore.generate_pkcs12(key_alias, dname, years * 365, password, a)!
	os.write_bytes(path, data, a)!
}

// show_keystore prints the aliases and certificates of the keystore `path`.
pub fn show_keystore(path string, a mem.Allocator) ! {
	password := keystore_password(keystore_password_env, 'Keystore password: ', a)!
	key_password := os.getenv(keystore_alias_password_env, a) or { '' }
	store := keystore.read_file(path, password, key_password, a)!
	println('Keystore type: ${if store.format == .jks { 'JKS' } else { 'PKCS12' }}'@(a))
	println('Entries: ${store.entries.len}'@(a))
	for entry in store.entries {
		println('')
		println('Alias name: ${entry.alias}'@(a))
		if entry.has_private_key {
			println('Entry type: PrivateKeyEntry')
		} else if entry.note != '' {
			println('Entry type: ${entry.note}'@(a))
		} else {
			println('Entry type: trustedCertEntry')
		}
		for i, der in entry.certificates {
			cert := x509.parse_certificate(der, a)!
			println('Certificate[${i + 1}]:'@(a))
			println('Owner: ${cert.subject.str(a)}'@(a))
			println('Issuer: ${cert.issuer.str(a)}'@(a))
			println('Serial number: ${hex.encode(cert.serial, a)}'@(a))
			println('Valid from: ${cert.not_before.format_rfc3339(a)} until: ${cert.not_after.format_rfc3339(a)}'@(a))
			println('SHA1: ${x509.fingerprint_hex(cert.fingerprint_sha1(a), a)}'@(a))
			println('SHA256: ${x509.fingerprint_hex(cert.fingerprint_sha256(a), a)}'@(a))
			if cert.public_key_algorithm == .rsa {
				println('Subject Public Key Algorithm: ${cert.rsa_public_key.size() * 8}-bit RSA key'@(a))
			}
		}
	}
}

// keystore_password returns the env variable `env_name`, or asks for the password on the terminal.
fn keystore_password(env_name string, prompt string, a mem.Allocator) !string {
	if v := os.getenv(env_name, a) {
		if v != '' {
			return v
		}
	}
	return term.read_password(prompt, a)
}
