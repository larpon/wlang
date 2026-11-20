// The test keystores are made with keytool 17 (`KT=$JAVA_HOME/bin/keytool`) and OpenSSL 3.6:
//
// debug.p12:  $KT -genkeypair -keystore debug.p12 -storepass android -alias androiddebugkey -keypass android
//             -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=,OU=,O=,L=,S=,C=US"
// legacy.p12: $KT -J-Dkeystore.pkcs12.legacy -genkeypair -keystore legacy.p12 -storepass android
//             -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Legacy,C=US"
// multi.p12:  $KT -genkeypair -keystore multi.p12 -storepass secret -alias ca -keyalg RSA -keysize 2048
//             -validity 10000 -dname "CN=Test CA,C=US" -ext bc:c
//             $KT -genkeypair -keystore multi.p12 -storepass secret -alias first ... -dname "CN=First,C=US"
//             $KT -certreq -keystore multi.p12 -storepass secret -alias first -file first.csr
//             $KT -gencert -keystore multi.p12 -storepass secret -alias ca -validity 10000 -infile first.csr
//             -outfile first.pem -rfc
//             $KT -importcert -noprompt -keystore multi.p12 -storepass secret -alias first -file first.pem
//             $KT -genkeypair -keystore multi.p12 -storepass secret -alias Second ... -dname "CN=Second,C=US"
//             $KT -exportcert -keystore debug.p12 -storepass android -alias androiddebugkey -file debug_cert.der
//             $KT -importcert -noprompt -keystore multi.p12 -storepass secret -alias trusted -file debug_cert.der
// debug.jks:  $KT -genkeypair -storetype JKS -keystore debug.jks -storepass android -alias androiddebugkey
//             -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=,OU=,O=,L=,S=,C=US"
// keypass.jks: $KT -genkeypair -storetype JKS -keystore keypass.jks -storepass storepw -alias release
//             -keypass keypw123 -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Release,C=US"
//             $KT -importcert -noprompt -storetype JKS -keystore keypass.jks -storepass storepw -alias trusted
//             -file debug_cert.der
// debug.jceks: $KT -genkeypair -storetype JCEKS -keystore debug.jceks -storepass android -alias a
//             -keypass android -keyalg RSA -keysize 1024 -dname "CN=x"
// secret.p12: $KT -genseckey -keyalg AES -keysize 128 -alias secret -keystore secret.p12 -storepass android
//             $KT -genkeypair -keystore secret.p12 -storepass android -alias key ... -dname "CN=Key,C=US"
// openssl_fast_ec.p12: openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout ec.key
//             -out ec.pem -days 10000 -subj "/CN=EC"
//             openssl pkcs12 -export -inkey ec.key -in ec.pem -name ec -noiter -nomaciter -passout pass:android
//             -out openssl_fast_ec.p12
// openssl_*.p12 below have iteration count 1 for the VM, `pem.tmp` is from
// `openssl pkcs12 -in debug.p12 -passin pass:android -nodes -out pem.tmp`:
// openssl_fast.p12: openssl pkcs12 -export -in pem.tmp -name fast -noiter -nomaciter -macalg sha512
//             -keypbe AES-128-CBC -certpbe DES-EDE3-CBC -passout pass:android -out openssl_fast.p12
// openssl_fast_legacy.p12: openssl pkcs12 -export -legacy -in pem.tmp -name fast_legacy -noiter -nomaciter
//             -passout pass:android -out openssl_fast_legacy.p12
// openssl_camellia.p12: openssl pkcs12 -export -in pem.tmp -name cam -noiter -nomaciter -keypbe CAMELLIA-128-CBC
//             -passout pass:android -out openssl_camellia.p12
// openssl_nomac.p12: openssl pkcs12 -export -in pem.tmp -name nomac -noiter -nomac -passout pass:android
//             -out openssl_nomac.p12
// openssl_pbmac1.p12: openssl pkcs12 -export -in pem.tmp -name pbmac1 -noiter -pbmac1_pbkdf2 -passout pass:android
//             -out openssl_pbmac1.p12
//
// Fingerprints are from `keytool -list -v`, modulus prefixes from `openssl x509 -noout -modulus`.
// The keytool keystores use 10000 or more KDF iterations and are read in `keystore_slow_test.w`.
$import crypto.keystore
$import crypto.sha256
$import encoding.hex

$load './keystore_check.w'

c_debug_fingerprint :: '8e93f3176c17b5979a39f309d4b2004cdce32ea84c0c95d808413ca401a35a94' // debug.p12 certificate
c_debug_modulus :: 'bc4c119394b71db7bdee88ce38093d23' // debug.p12 modulus prefix
c_jks_fingerprint :: '6680048d561288dad7213b1568eeff8c702c102ff4893c128619cac6f1bbf05b' // debug.jks certificate
c_release_fingerprint :: 'd1a37c816a16a2e98bbd8f7ff607ebd2fab24d03c366b4e0163ddf743172403e' // keypass.jks `release`
c_ec_fingerprint :: '9b8e74ad066221c6c5c1a77a8f0a941d4b6b1117e6d54c779499ff7ef9e07116' // EC certificate

fn read_error(name string, store_password string, key_password string) IError {
	ks := read_test_keystore(name, store_password, key_password) or { return err }
	ks.free()
	panic('${name} can be read')
}

fn test_read_pkcs12_pbes2() ! {
	// PBES2 with AES-128-CBC keys, DES-EDE3-CBC certificates and a HMAC-SHA512 MAC
	ks := read_test_keystore('openssl_fast.p12', 'android', '')!
	defer {
		ks.free()
	}
	assert ks.format == .pkcs12
	assert ks.entries.len == 1
	check_entry(&ks, 'fast', [c_debug_fingerprint], c_debug_modulus)
}

fn test_read_pkcs12_legacy() ! {
	// pbeWithSHAAnd3-KeyTripleDES-CBC keys, pbeWithSHAAnd40BitRC2-CBC certificates and a HMAC-SHA1 MAC
	ks := read_test_keystore('openssl_fast_legacy.p12', 'android', 'android')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 1
	check_entry(&ks, 'FAST_LEGACY', [c_debug_fingerprint], c_debug_modulus)
}

fn test_read_pkcs12_without_mac() ! {
	ks := read_test_keystore('openssl_nomac.p12', 'android', '')!
	defer {
		ks.free()
	}
	check_entry(&ks, 'nomac', [c_debug_fingerprint], c_debug_modulus)
}

fn test_read_pkcs12_ec_key() ! {
	ks := read_test_keystore('openssl_fast_ec.p12', 'android', '')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 1
	entry := ks.entries[0]
	assert entry.alias == 'ec'
	assert !entry.has_private_key
	assert entry.note == 'private key algorithm 1.2.840.10045.2.1 is not supported'
	assert entry.certificates.len == 1
	assert hex.encode(sha256.sum(entry.certificates[0])) == c_ec_fingerprint
}

fn test_read_pkcs12_wrong_password() {
	err := read_error('openssl_fast.p12', 'androi', '')
	assert err.msg().contains('wrong store password')
	assert err.code == keystore.c_err_wrong_password
	assert read_error('openssl_fast_legacy.p12', '', '').code == keystore.c_err_wrong_password
	assert read_error('openssl_nomac.p12', 'androi', '').code == keystore.c_err_wrong_password
}

fn test_read_pkcs12_unsupported() {
	err := read_error('openssl_camellia.p12', 'android', '')
	assert err.msg() == 'keystore: private key of alias "cam": keystore: unsupported PBES2 cipher 1.2.392.200011.61.1.1.1.2'
	assert err.code == 0
	assert read_error('openssl_pbmac1.p12', 'android', '').msg().contains('PBMAC1 MACs (RFC 9579) are not supported')
}

fn test_read_corrupted() ! {
	for name in ['openssl_fast.p12', 'debug.jks'] {
		data := read_test_file(name)
		defer {
			data.free()
		}
		keystore.read(data.slice_view(0, data.len - 1), 'android', '') or {
			data[data.len / 2] ^= 1
			keystore.read(data, 'android', '') or {
				// the MAC and the JKS integrity check cover all data but the header
				assert err.code == keystore.c_err_wrong_password
				data[data.len / 2] ^= 1
				trailing := data.clone()
				defer {
					trailing.free()
				}
				trailing << 0
				keystore.read(trailing, 'android', '') or { continue }
				assert false
				continue
			}
			assert false
			continue
		}
		assert false
	}
}

fn test_read_jks() ! {
	ks := read_test_keystore('debug.jks', 'android', 'android')!
	defer {
		ks.free()
	}
	assert ks.format == .jks
	assert ks.entries.len == 1
	check_entry(&ks, 'androiddebugkey', [c_jks_fingerprint], 'e35251951c691b36e083fb4878b475d1')
}

fn test_read_jks_key_password() ! {
	ks := read_test_keystore('keypass.jks', 'storepw', 'keypw123')!
	defer {
		ks.free()
	}
	assert ks.entries.len == 2
	check_entry(&ks, 'release', [c_release_fingerprint], 'b1224b0c0c67d90ea1dbac26be6a4dd7')
	check_entry(&ks, 'trusted', [c_debug_fingerprint], '')
	if _ := ks.entry('missing') {
		assert false
	}
}

fn test_read_jks_store_password_for_key() ! {
	// checks stroe password fallback if key password is invalid
	ks := read_test_keystore('debug.jks', 'android', 'wrong')!
	defer {
		ks.free()
	}
	check_entry(&ks, 'androiddebugkey', [c_jks_fingerprint], 'e35251951c691b36e083fb4878b475d1')
}

fn test_read_jks_wrong_password() {
	err := read_error('debug.jks', 'wrong', 'android')
	assert err.msg().contains('wrong store password')
	assert err.code == keystore.c_err_wrong_password
	key_err := read_error('keypass.jks', 'storepw', '')
	assert key_err.msg() == 'keystore: alias "release": wrong key password'
	assert key_err.code == keystore.c_err_wrong_password
	assert read_error('keypass.jks', 'storepw', 'storepw').msg() == 'keystore: alias "release": wrong key password'
}

fn test_read_unsupported() {
	assert read_error('debug.jceks', 'android', '').msg().contains('JCEKS keystores are not supported')
	keystore.read([u8(1), 2, 3, 4], 'x', '') or {
		assert err.msg() == 'keystore: unknown keystore format'
		return
	}
	assert false
}

fn test_write_errors() ! {
	ks := read_test_keystore('openssl_fast_ec.p12', 'android', '')!
	defer {
		ks.free()
	}
	keystore.write_pkcs12(ks.entries, 'android') or {
		assert err.msg() == 'keystore: entry "ec" can not be written: private key algorithm 1.2.840.10045.2.1 is not supported'
		no_certificate := [keystore.Entry{alias: 'empty'}]
		keystore.write_pkcs12(no_certificate, 'android') or {
			assert err.msg() == 'keystore: entry "empty" has no certificate'
			invalid_certificate := [keystore.Entry{alias: 'invalid', certificates: [[u8(0x30), 0x00]]}]
			keystore.write_pkcs12(invalid_certificate, 'android') or {
				assert err.msg().starts_with('keystore: invalid certificate: ')
				return
			}
			assert false
			return
		}
		assert false
		return
	}
	assert false
}

fn test_write_duplicate_alias() ! {
	ks := read_test_keystore('openssl_fast.p12', 'android', '')!
	defer {
		ks.free()
	}
	other := ks.entries[0]
	other.alias = 'FAST'
	keystore.write_pkcs12([ks.entries[0], other], 'android') or {
		assert err.msg() == 'keystore: alias "FAST" is used by more than one entry'
		return
	}
	assert false
}
