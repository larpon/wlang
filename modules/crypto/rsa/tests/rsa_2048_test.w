$test {
	backends: c, jit // TODO: 2048 bit keys are too slow for the VM
}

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

c_key_2048 :: [
	// openssl genrsa n, d, p, q, dp, dq, qinv
	'a41879aab57757fb129864135050e7c883bf1a4528c89a55716e87f2579032b29619e09dbf72fc0f21c58eb118f5a5c81bf33142041fed83ca20daeaa93dfd1ac46708ae5882f278e671b2bbd0bda4ad3f2ec39a474741accda15c23bae938409291a74738cdd47f3ad0f50f01f5884fd2777fe7c24264fd991226698762d8d583080c0fda77a204238a566dcde6eb0d284d772db99c5bd4c27f9aee61acc20f346ce6e257d3de4ece729f908c8aad646cd95817ff4cc97e425b32e1c5290a464f69d7fa096f78a847c7f3450cd5e312a910bb94f10d660806b3e9e76f47fcd411ca5cd2486fea636baac8e5c71fa024f775912deac0c40c90565e4e6ccf6341',
	'1b098e586e846eba676eb5048aa5fdfec7985ffd77b20fddd6ae09d7c80e3210435399b31c3597aaed9b55bebfd84fbbb8413a8340573b650cd39b867122cdd69078529199735ffcc4298533d579bdcdaedca76d7ee3928264b23ad2874c4090c1259f1c88d33f394469640b583d0abbee3772db6ea24e6e0b7fd654ea7202bc6dacfca4780339b24c6ee73071aa8ae5b72830d01c64c5061d59e3540636e113315403e4c055b6316abf29184ed7cef80fe993d877c1155bf4bfbc30c6e9f2a1355878a8fdaea7ab019f8bebb1add93fd628cff92cef46aa2ceba7b97561a1122fe4f6dd5ccb35a49ee20888dd33d2114553f4acb8a60e1c3526364c394a946d',
	'd96d685dacb1b80d31fcb6bb45f6679430499823f21b16be16f68fec648db59db9ba9c7f10bc66a1fb7d13b4715a15671dd8f9bd9a475c5093be982ae7b788dfbe76f180d925f41225cfa950defcb82e0327d9d5d6a9135a6ab001305acd962bd6b11bf1d383acaf539caaed5b6ae9c39401e47ea4da99379ee8480d21b5a8ad',
	'c134f95426a7fef80c7f7c3c09c7b61c95cc07619c623e9cfb7108ec7005ae3bd4d6e6d0d329a37ed535a4b7c823b813256431e67f773b5b29958bff60c4187928d0aa9cdc409877a34c99095775c06c924fd72ddc6a63c5bf6414c8e7d2a8ce39177e30483e868676561e6c5b5aecf0f0ada22d92c09d4614c92aa9affb1365',
	'3771b6d36c5e4558d80e616a9004ad95145b2ff8ba9c3dc86b82a460dba36754b92fe50861f42917d551a7dcb3ab0d1a267a55f50b8a76f7f534fd08b3de11813cc887fd1b629a42a671b5f37169706e0b4ff6349970b406b27dff4f9d581f9b3e3c1bac270bc4d550b4fac15c367f35e860332c384da61490e91ab67e8a1c61',
	'86747f2ef8d7e0b06ec2298afea36530ef6e5594b0680e7ae0e100fcc9d8aa30292684eabe8933a6886a147f7160aa3168cc198df716dacfce58ac5cc4d2b2d55e7a18c1a0e5b3354f077758f0ec9944f56d6aaa17c2523cc3bcba5a363a7c0f47dbf98d5039731510354e66ca0cb4e7d8167dce895a5218fb4e23ca83158fa1',
	'cec4c034911a7ee142d3fd399b384adaaef44ce859993cbeec5404617a8511c025defac93c94298a68184f1829c5c3a9af618926a39b347a96d45c8914b21b02692bc97b4c7de6f21bd6c40d8771da371c6b0ac121aa0734a788f349bd159242395e61210988d04df755b0e04028ebc9690fae96ad83a1dda61b873bc5f121cf',
]
c_sha256_abc :: 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' // SHA-256 of `abc`
c_sha1_abc :: 'a9993e364706816aba3e25717850c26c9cd0d89d' // SHA-1 of `abc`
c_sha512_abc :: 'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f' // SHA-512 of `abc`
c_openssl_sha256 :: '698eb2deac908baf91b7dabaddaea06109988ba60a28a295362b1c2776666a22b94e160f8ca0d4a52586106f9905daadd0c044d27b40437dccee79d9187ff59fed50a24681862a9586a0541efdb17db9a039be64f8b9ce2963db8933425fb3edfd65cd7c8ca701a6d24b472d382659d28e4b0b1ba9628218be6d552cf1a8642b2c9f2296720e276e64c952cbdbd9c9fd8ea72df3a7d0f88241d8405d4940b9dbca3476aa261d45d8b5aa5ab51ae1ecd9673b1169fe53da8de95c20a7498ff2b7b0850e7cd79003e756ef4440d75829ae1a200353dc01b800d3c4516a5e8885fbbb5df105f048aa5d6f9c7b54ee90b06eb3de1485e7904683f023bceeaabeb23f' // `openssl dgst -sha256 -sign`
c_openssl_sha1 :: '5b6d93b18a01fe41fa882c1bee8ae386e4b7eb3d79d5c7d03b407f44c5b7a18f28d5072f39d81bca003696b494e0c7725bca5b1eee25ef06a3ff1e8c9abe8b31a83da05b2a2c7d74bf3dee2145ded0ec4b6cd64c54ded782f63bb60c9d93808861073bab954aa201f333d9ecbe3de760d6c0551c205fb4cdcd4c0750a87f2d7d5d5baa64b63c4bd78427c28446cc9e876f6b6092d04bbed682fadfeed4968e6cb85d277dbd0f720f419a29e8f898ec7fa949a967e1edfda1b29904908dd22483ed9fd724c3482cb6dd2e7d7f6a5274038e769fcdf63124c95cb0793cb2b605c47fe6548aea52e30c80f7a89a9b33f15c361fa79e7f1d6ca24974487f67d15e3d' // `openssl dgst -sha1 -sign`
c_openssl_sha512 :: '0f6b8a6874e21be2290d1d839dc2c7fa1a38775bbffe64c85390aa8b8338cb6984321d2ec0d175b371250ded69e9cf5b56a95a02ef7166f646258986d2b8d0bab58da104f0cb04f92fe1b7a5fa8786de13cfdeecc5707d2d5d45062a158d0a3de76143edea750056ebc4c5a20cd7ab512ada68d5d1c8fa9255f318d163204bab1aac94c1f8e5f05c63fc7d561887eb55facaab73b67597f63f4fea1b187e1f8b7d44e99e181a13bd3aff186aa831c0a9a99160d9b312fc706a90b7070da63b49eb9ac608f4f4110f51c2db02288e7f0660faa6f47a72406fdbc9bf6382ca1a47bef80e8d9379942025d73bcadd86b5e4e8724fb76f1265dd3a2323777b495f0f' // `openssl dgst -sha512 -sign`

fn test_sign_2048_matches_openssl() {
	key := key_of(c_key_2048)
	assert key.public_key.size() == 256
	assert sign_hex(&key, .sha256, c_sha256_abc) == c_openssl_sha256
	assert sign_hex(&key, .sha1, c_sha1_abc) == c_openssl_sha1
	assert sign_hex(&key, .sha512, c_sha512_abc) == c_openssl_sha512
	assert is_valid(&key.public_key, .sha256, c_sha256_abc, c_openssl_sha256)
	assert is_valid(&key.public_key, .sha1, c_sha1_abc, c_openssl_sha1)
	assert !is_valid(&key.public_key, .sha256, c_sha256_abc, c_openssl_sha1)
}

fn check_generated(bits int) {
	key := rsa.generate_key(bits) or { panic(err.msg()) }
	assert key.public_key.n.bit_len() == bits
	assert key.public_key.e == big.integer_from_int(65537)
	assert key.p.mul(key.q) == key.public_key.n
	signature := rsa.sign_pkcs1v15(&key, .sha256, bytes_of(c_sha256_abc)) or { panic(err.msg()) }
	assert is_valid(&key.public_key, .sha256, c_sha256_abc, hex.encode(signature))
	signature.free()
}

fn test_generate_key() {
	check_generated(1024)
	check_generated(2048)
}
