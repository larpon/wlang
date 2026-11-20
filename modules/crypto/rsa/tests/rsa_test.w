$import crypto.rsa
$import encoding.hex
$import math.big

fn int_of(value string) big.Integer {
	return big.integer_from_radix(value, 16) or { panic('bad hex') }
}

fn bytes_of(value string) []u8 {
	return hex.decode(value) or { panic('bad hex') }
}

fn key_of(values []string) rsa.PrivateKey {
	return rsa.PrivateKey{
		public_key: rsa.PublicKey{
			n: int_of(values[0])
			e: big.integer_from_int(65537)
		}
		d:          int_of(values[1])
		p:          int_of(values[2])
		q:          int_of(values[3])
		dp:         int_of(values[4])
		dq:         int_of(values[5])
		qinv:       int_of(values[6])
	}
}

fn sign_hex(key &rsa.PrivateKey, hash rsa.Hash, digest string) string {
	signature := rsa.sign_pkcs1v15(key, hash, bytes_of(digest)) or { panic(err.msg()) }
	res :: hex.encode(signature)
	signature.free()
	return res
}

fn is_valid(key &rsa.PublicKey, hash rsa.Hash, digest string, signature string) bool {
	rsa.verify_pkcs1v15(key, hash, bytes_of(digest), bytes_of(signature)) or { return false }
	return true
}

c_key_512 :: [
	// openssl genrsa n, d, p, q, dp, dq, qinv
	'9d8a7b666c852758edcf30634f5a170d2c9b572466434c1d0fd65c071590bc572a84faef3994dc11890982c7c8f7166f46a4ac8fac205594e2b8950a1b50ee51',
	'3046c687dd8b74425125a3ab5b1ebd5fa122bd327f4ff21c19c553902c309d3611c7695ea83525970be44a5a4d0ff1596c1f037dadee0f11a788c96a77fc11d1',
	'cdf86d5e47c5a228af0c2cff0b7fb192933cacf4e999ac00574f8b4fa04f28ed',
	'c3cea1cec5fcc973c365be540c40cafcba6fe4d3a85585b9efd6cdcd12cae275',
	'1acd48ee0bc8dbe10f663634b9fa53d10ef7c649d85bf6d5d486b54a174235c1',
	'5664b157fe5b4eb7591b6722c655403aca37dc8ad6d7052dc8f8c9cd15e19691',
	'8f3716b4614cd473487cc35870b62df247fe347524938ef8418591d1a89ff56a',
]
c_sha256_abc :: 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' // SHA-256 of `abc`
c_sha1_abc :: 'a9993e364706816aba3e25717850c26c9cd0d89d' // SHA-1 of `abc`
c_openssl_sha256 :: '6416ea1f4fca4be52afe084bed2cb1e3a36251ed7092ca5dad25e2aaae48c8a52a88b490f42a4565fe31ae8619b78b7d563697999193bcacd945d9028f3ba2f0' // `openssl dgst -sha256 -sign`
c_openssl_sha1 :: '69b70d953a2eb8daa99d4e9b330228c6503f5c824b164ddc064c39834dfb6ede8467be48dd1a9fda8b63daeb5acd28d2558cf1ddb92469696e12404118ba9599' // `openssl dgst -sha1 -sign`

fn test_sign_matches_openssl() {
	key := key_of(c_key_512)
	assert key.public_key.size() == 64
	assert sign_hex(&key, .sha256, c_sha256_abc) == c_openssl_sha256
	assert sign_hex(&key, .sha1, c_sha1_abc) == c_openssl_sha1
}

fn test_verify() {
	key := key_of(c_key_512)
	assert is_valid(&key.public_key, .sha256, c_sha256_abc, c_openssl_sha256)
	assert is_valid(&key.public_key, .sha1, c_sha1_abc, c_openssl_sha1)
	assert !is_valid(&key.public_key, .sha1, c_sha1_abc, c_openssl_sha256)
	assert !is_valid(&key.public_key, .sha256, c_sha256_abc, c_openssl_sha1)
	wrong_digest :: 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ae'
	assert !is_valid(&key.public_key, .sha256, wrong_digest, c_openssl_sha256)
	assert !is_valid(&key.public_key, .sha256, c_sha256_abc, c_openssl_sha256.substr(2, int(c_openssl_sha256.len)))
	modulus := key.public_key.n.bytes().bytes
	assert !is_valid(&key.public_key, .sha256, c_sha256_abc, hex.encode(modulus))
}

fn test_errors() {
	key := key_of(c_key_512)
	short_failed := false
	rsa.sign_pkcs1v15(&key, .sha256, bytes_of(c_sha1_abc)) or { short_failed = true }
	assert short_failed

	long_failed := false
	rsa.sign_pkcs1v15(&key, .sha512, []u8{len: 64}) or { long_failed = true }
	assert long_failed

	bad := key_of(c_key_512)
	bad.dp = bad.dp.plus(big.one_int)
	bad_failed := false
	rsa.sign_pkcs1v15(&bad, .sha256, bytes_of(c_sha256_abc)) or { bad_failed = true }
	assert bad_failed
	size_failed := false
	rsa.generate_key(511) or { size_failed = true }
	assert size_failed
}

fn test_make_private_key() {
	key := key_of(c_key_512)
	made := rsa.make_private_key(key.p, key.q, key.public_key.e, key.d) or { panic(err.msg()) }
	assert made.public_key.n == key.public_key.n
	assert made.dp == key.dp
	assert made.dq == key.dq
	assert made.qinv == key.qinv
}
