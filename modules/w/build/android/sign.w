// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import archive.zip
$import encoding.base64
$import encoding.binary
$import encoding.hex
$import crypto.keystore
$import crypto.pkcs7
$import crypto.rsa
$import crypto.sha256
$import crypto.sha512
$import crypto.x509

c_block_magic :: 'APK Sig Block 42' // last 16 bytes of an APK Signing Block
c_v2_block_id :: u32(0x7109871a) // APK Signature Scheme v2 pair in an APK Signing Block
c_v3_block_id :: u32(0xf05368c0) // APK Signature Scheme v3 pair in an APK Signing Block
c_stripping_protection_id :: u32(0xbeeff00d) // v2 attribute with the ID of a newer scheme the APK is signed with
c_rsa_pkcs1_sha256 :: u32(0x0103) // RSASSA-PKCS1-v1_5 with SHA2-256 and chunked SHA2-256 content digest
c_rsa_pkcs1_sha512 :: u32(0x0104) // RSASSA-PKCS1-v1_5 with SHA2-512 and chunked SHA2-512 content digest
c_chunk_size :: 1024 * 1024 // bytes per chunk of the v2/v3 content digest
c_eocd_size :: 22 // size of an end of central directory record without comment
c_eocd_magic :: u32(0x06054b50) // signature of an end of central directory record
c_manifest_line_max :: 70 // max bytes of a JAR manifest line without its line break, like apksigner
c_v3_min_sdk :: u32(24) // min SDK version of v3 signers, the lowest of the RSA PKCS#1 v1.5 algorithms
c_v3_max_sdk :: u32(0x7fffffff) // max SDK version of v3 signers, no upper limit
c_v1_max_sdk :: 23 // highest min SDK version that needs APK v1 (JAR) signatures
c_created_by :: '1.0 (Android)' // `Created-By` of JAR signature files, like apksigner

// Signer is a private key and its certificate, loaded from a keystore.
pub struct Signer {
	name     string // base name of `META-INF/<name>.SF` and `META-INF/<name>.RSA`
	key      rsa.PrivateKey
	cert_der []u8
	cert     x509.Certificate
}

// load_signer returns the signer of alias `ks.alias` in the keystore `ks.path` (PKCS#12 or JKS).
pub fn load_signer(ks &Keystore, a mem.Allocator) !Signer {
	store := keystore.read_file(ks.path, ks.password, ks.alias_password, a) or {
		return error('could not read keystore "${ks.path}": ${err.msg()}'@error)
	}
	entry := store.entry(ks.alias) or {
		aliases := []string{@allocator: a}
		for store_entry in store.entries {
			aliases << store_entry.alias
		}
		return error('keystore "${ks.path}" has no alias "${ks.alias}", it has ${aliases}'@error)
	}
	if !entry.has_private_key || entry.certificates.len == 0 {
		return error('alias "${ks.alias}" of keystore "${ks.path}" has no RSA private key ${entry.note}'@error)
	}
	cert := x509.parse_certificate(entry.certificates[0], a)!
	if cert.public_key_algorithm != .rsa || cert.rsa_public_key.n != entry.private_key.public_key.n {
		return error('the private key of alias "${ks.alias}" does not match its certificate'@error)
	}
	return Signer{
		name:     signature_file_name(entry.alias, a)
		key:      entry.private_key
		cert_der: entry.certificates[0]
		cert:     cert
	}
}

// signature_file_name returns the base name of the JAR signature files of `key_alias` like jarsigner does, in
// upper case with at most 8 characters and with characters other than `A-Z`, `0-9`, `_` and `-` replaced by `_`.
pub fn signature_file_name(key_alias string, a mem.Allocator) string {
	name := []u8{@allocator: a}
	for i := 0; i < int(key_alias.len) && i < 8; i++ {
		c := key_alias.at(i)
		if c >= `a` && c <= `z` {
			name << (c - 32)
		} else if (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_` || c == `-` {
			name << c
		} else {
			name << `_`
		}
	}
	if name.len == 0 {
		return 'SIGNER'
	}
	return name.bytestr(a)
}

// sign_apk_file writes `in_path` signed by `signer` to `out_path`, with APK v1 (JAR signing) if `min_sdk` is below 24,
// and with APK Signature Scheme v2 and v3. Stored entries are aligned like `zipalign -P 16 4`.
pub fn sign_apk_file(in_path string, out_path string, signer &Signer, min_sdk int, a mem.Allocator) ! {
	data := os.read_bytes(in_path, a)!
	signed := sign_apk_data(data, signer, min_sdk, a)!
	os.write_bytes(out_path, signed, a)!
}

// sign_apk_data returns the APK `data` signed by `signer`, see `sign_apk_file`.
pub fn sign_apk_data(data []u8, signer &Signer, min_sdk int, a mem.Allocator) ![]u8 {
	r := zip.new_bytes_reader(data, allocator: a)!
	defer {
		r.free()
	}
	jar := JarFiles{}
	if min_sdk <= c_v1_max_sdk {
		jar = make_jar_signature(r, signer, true, a)!
	}
	zipped := rebuild_zip(r, &jar, true, u64(data.len), a)!
	zr := zip.new_bytes_reader(zipped, allocator: a)!
	defer {
		zr.free()
	}
	sections := central_directory(zr, zipped)!
	block := make_signing_block(zipped, &sections, signer, a)!
	// the block goes before the central directory, which moves by its size
	out := []u8{cap: zipped.len + block.len, @allocator: a}
	for i in 0..int(sections.offset) {
		out << zipped[i]
	}
	for b in block {
		out << b
	}
	for i in int(sections.offset)..zipped.len {
		out << zipped[i]
	}
	binary.write_le_u32(&out, int(sections.end_offset) + block.len + 16, u32(int(sections.offset) + block.len))
	return out
}

// sign_jar_file writes `in_path` JAR signed by `signer` to `out_path`, like `jarsigner` signs AABs.
pub fn sign_jar_file(in_path string, out_path string, signer &Signer, a mem.Allocator) ! {
	data := os.read_bytes(in_path, a)!
	r := zip.new_bytes_reader(data, allocator: a)!
	defer {
		r.free()
	}
	jar := make_jar_signature(r, signer, false, a)!
	zipped := rebuild_zip(r, &jar, false, u64(data.len), a)!
	os.write_bytes(out_path, zipped, a)!
}

struct JarFiles {
	signer_name string
	manifest    []u8
	sf          []u8
	rsa         []u8
}

// rebuild_zip returns the entries of `r` without JAR signature files, with the files of `jar` first.
fn rebuild_zip(r &zip.Reader, jar &JarFiles, is_apk bool, size_hint u64, a mem.Allocator) ![]u8 {
	w := zip.new_memory_writer(size_hint + u64(65536),
		allocator: a
		align:     if is_apk { 4 } else { 0 }
		align_so:  if is_apk { 16384 } else { 0 }
		zip64:     .never
	)!
	defer {
		w.free()
	}
	if jar.manifest.len > 0 {
		w.add_bytes('META-INF/MANIFEST.MF', jar.manifest)!
		w.add_bytes('META-INF/${jar.signer_name}.SF'@(a), jar.sf)!
		w.add_bytes('META-INF/${jar.signer_name}.RSA'@(a), jar.rsa)!
	}
	for i in 0..r.len() {
		entry := r.entry(i)!
		if is_jar_signature_entry(entry.name) {
			continue
		}
		w.copy_entry(r, i)!
	}
	w.finish()!
	return w.bytes().clone(a)
}

// is_jar_signature_entry returns `true` if `name` is the manifest or a signature file of a JAR signature.
fn is_jar_signature_entry(name string) bool {
	upper := name.to_upper(context.temp_allocator)
	if !upper.starts_with('META-INF/') || upper.all_after('META-INF/', context.temp_allocator).contains('/') {
		return false
	}
	return upper == 'META-INF/MANIFEST.MF' || upper.ends_with('.SF') || upper.ends_with('.RSA') || upper.ends_with('.DSA') || upper.ends_with('.EC')
}

// make_jar_signature returns the manifest, signature file and signature block of the entries of `r`.
// `is_apk` adds the `X-Android-APK-Signed` header of APKs that are also signed with v2 and v3.
fn make_jar_signature(r &zip.Reader, signer &Signer, is_apk bool, a mem.Allocator) !JarFiles {
	names := []string{@allocator: a}
	index := #[string]int{@allocator: a}
	for i in 0..r.len() {
		entry := r.entry(i)!
		if entry.is_dir || is_jar_signature_entry(entry.name) {
			continue
		}
		if entry.name in index {
			return error('zip entry "${entry.name}" is in the archive more than once'@error)
		}
		names << entry.name
		index[entry.name] = i
	}
	names.sort()
	manifest := binary.Writer{
		data: []u8{@allocator: a}
	}
	manifest.write_string('Manifest-Version: 1.0\r\n\r\n')
	sf_sections := binary.Writer{
		data: []u8{@allocator: a}
	}
	for name in names {
		content := r.extract_to_bytes(index[name])!
		section := binary.Writer{
			data: []u8{@allocator: a}
		}
		write_manifest_line(&section, 'Name: ${name}'@(a))
		write_manifest_line(&section, 'SHA-256-Digest: ${base64.encode(sha256.sum(content, a), a)}'@(a))
		section.write_string('\r\n')
		content.free()
		manifest.write_bytes(section.data)
		write_manifest_line(&sf_sections, 'Name: ${name}'@(a))
		write_manifest_line(&sf_sections, 'SHA-256-Digest: ${base64.encode(sha256.sum(section.data, a), a)}'@(a))
		sf_sections.write_string('\r\n')
	}
	sf := binary.Writer{
		data: []u8{@allocator: a}
	}
	sf.write_string('Signature-Version: 1.0\r\n')
	write_manifest_line(&sf, 'Created-By: ${c_created_by}'@(a))
	write_manifest_line(&sf, 'SHA-256-Digest-Manifest: ${base64.encode(sha256.sum(manifest.data, a), a)}'@(a))
	if is_apk {
		sf.write_string('X-Android-APK-Signed: 2, 3\r\n')
	}
	sf.write_string('\r\n')
	sf.write_bytes(sf_sections.data)
	return JarFiles{
		signer_name: signer.name
		manifest:    manifest.data
		sf:          sf.data
		rsa:         pkcs7.create_signed_data(sf.data, signer.cert_der, &signer.key, allocator: a)!
	}
}

// write_manifest_line writes `line` to `w` as JAR manifest lines of at most `c_manifest_line_max` bytes, the
// continuation lines start with a space.
fn write_manifest_line(w &binary.Writer, line string) {
	from := 0
	limit := c_manifest_line_max
	for {
		to := if from + limit < int(line.len) { from + limit } else { int(line.len) }
		if from > 0 {
			w.data << ` `
		}
		for i in from..to {
			w.data << line.at(i)
		}
		w.write_string('\r\n')
		from = to
		if from >= int(line.len) {
			break
		}
		limit = c_manifest_line_max - 1
	}
}

// central_directory returns the place of the central directory of the zip `r` of `data`, ZIP64 is not supported.
fn central_directory(r &zip.Reader, data []u8) !zip.CentralDirectory {
	cd := r.central_directory()
	if r.is_zip64() || cd.offset + cd.size != cd.end_offset
		|| binary.read_le_u32(data, int(cd.end_offset) + 16) != u32(cd.offset) {
		return error('the zip central directory is not right before its end record (ZIP64 is not supported)')
	}
	return cd
}

// signing_block_offset returns the offset of the APK Signing Block before the central directory of `data`, or
// `-1` if there is none.
fn signing_block_offset(data []u8, sections &zip.CentralDirectory) !int {
	cd := int(sections.offset)
	if cd < 32 {
		return -1
	}
	for i in 0..16 {
		if data[cd - 16 + i] != c_block_magic.at(i) {
			return -1
		}
	}
	size := binary.read_le_u64(data, cd - 24)
	if size < u64(24) || size > u64(cd - 8) {
		return error('APK Signing Block: size ${size} out of range'@error)
	}
	offset := cd - int(size) - 8
	if binary.read_le_u64(data, offset) != size {
		return error('APK Signing Block: the two sizes differ')
	}
	return offset
}

// content_digest returns the chunked `hash` digest of the zip `data` with its entries ending at `block_offset`,
// as signed by APK Signature Scheme v2 and v3.
fn content_digest(data []u8, sections &zip.CentralDirectory, block_offset int, hash rsa.Hash, a mem.Allocator) []u8 {
	// the end record is digested with the offset of the signing block as the central directory offset
	eocd := data.slice_clone(int(sections.end_offset), data.len, a)
	binary.write_le_u32(&eocd, 16, u32(block_offset))
	parts := [][]u8{@allocator: a}
	parts << data.slice_view(0, block_offset)
	parts << data.slice_view(int(sections.offset), int(sections.offset + sections.size))
	parts << eocd
	count := 0
	for part in parts {
		count += (part.len + c_chunk_size - 1) / c_chunk_size
	}
	top := binary.Writer{
		data: []u8{@allocator: a}
	}
	top.data << u8(0x5a)
	top.write_u32(u32(count))
	for part in parts {
		for from := 0; from < part.len; from += c_chunk_size {
			to := if from + c_chunk_size < part.len { from + c_chunk_size } else { part.len }
			top.write_bytes(chunk_digest(part.slice_view(from, to), hash, a))
		}
	}
	return x509.hash_data(hash, top.data, a)
}

fn chunk_digest(chunk []u8, hash rsa.Hash, a mem.Allocator) []u8 {
	prefix := binary.Writer{
		data: []u8{@allocator: a}
	}
	prefix.data << u8(0xa5)
	prefix.write_u32(u32(chunk.len))
	if hash == .sha512 {
		out := []u8{len: sha512.size, @allocator: a}
		h := sha512.make_hasher()
		h.write(prefix.data)
		h.write(chunk)
		h.sum(&out) or { panic(err.msg()) }
		return out
	}
	out := []u8{len: sha256.size, @allocator: a}
	h := sha256.make_hasher()
	h.write(prefix.data)
	h.write(chunk)
	h.sum(&out) or { panic(err.msg()) }
	return out
}

// signature_algorithm_of returns the v2/v3 signature algorithm ID for the key of `signer`, like apksigner.
fn signature_algorithm_of(signer &Signer) u32 {
	if signer.key.public_key.size() * 8 > 3072 {
		return c_rsa_pkcs1_sha512
	}
	return c_rsa_pkcs1_sha256
}

fn hash_of_algorithm(algorithm u32) ?rsa.Hash {
	if algorithm == c_rsa_pkcs1_sha256 {
		return .sha256
	}
	if algorithm == c_rsa_pkcs1_sha512 {
		return .sha512
	}
	return none
}

// make_signing_block returns an APK Signing Block with v2 and v3 signatures of `signer` over the zip `data`.
fn make_signing_block(data []u8, sections &zip.CentralDirectory, signer &Signer, a mem.Allocator) ![]u8 {
	algorithm := signature_algorithm_of(signer)
	hash := hash_of_algorithm(algorithm) or { return error('unsupported signature algorithm') }
	digest := content_digest(data, sections, int(sections.offset), hash, a)
	v2 := make_scheme_value(signer, algorithm, digest, 2, a)!
	v3 := make_scheme_value(signer, algorithm, digest, 3, a)!
	size := u64(8 + 4 + v2.len + 8 + 4 + v3.len + 8 + 16)
	w := binary.Writer{
		data: []u8{@allocator: a}
	}
	w.write_u64(size)
	w.write_u64(u64(4 + v2.len))
	w.write_u32(c_v2_block_id)
	w.write_bytes(v2)
	w.write_u64(u64(4 + v3.len))
	w.write_u32(c_v3_block_id)
	w.write_bytes(v3)
	w.write_u64(size)
	w.write_string(c_block_magic)
	return w.data
}

// make_scheme_value returns the value of the v2 (`scheme` 2) or v3 (`scheme` 3) pair of a signing block with one
// signer, `digest` is the content digest.
fn make_scheme_value(signer &Signer, algorithm u32, digest []u8, scheme int, a mem.Allocator) ![]u8 {
	hash := hash_of_algorithm(algorithm) or { return error('unsupported signature algorithm') }
	signed := binary.Writer{
		data: []u8{@allocator: a}
	}
	digests := signed.begin_u32_prefix()
	element := signed.begin_u32_prefix()
	signed.write_u32(algorithm)
	signed.write_u32_prefixed(digest)
	signed.end_u32_prefix(element)
	signed.end_u32_prefix(digests)
	certificates := signed.begin_u32_prefix()
	signed.write_u32_prefixed(signer.cert_der)
	signed.end_u32_prefix(certificates)
	if scheme == 3 {
		signed.write_u32(c_v3_min_sdk)
		signed.write_u32(c_v3_max_sdk)
		signed.write_u32(0)
	} else {
		// the stripping protection attribute tells v2 verifiers the APK also has a v3 signature
		attributes := signed.begin_u32_prefix()
		attribute := signed.begin_u32_prefix()
		signed.write_u32(c_stripping_protection_id)
		signed.write_u32(3)
		signed.end_u32_prefix(attribute)
		signed.end_u32_prefix(attributes)
		signed.write_u32(0)
	}
	signature := rsa.sign_pkcs1v15(&signer.key, hash, x509.hash_data(hash, signed.data, a), a)!
	w := binary.Writer{
		data: []u8{@allocator: a}
	}
	signers := w.begin_u32_prefix()
	one := w.begin_u32_prefix()
	w.write_u32_prefixed(signed.data)
	if scheme == 3 {
		w.write_u32(c_v3_min_sdk)
		w.write_u32(c_v3_max_sdk)
	}
	signatures := w.begin_u32_prefix()
	element2 := w.begin_u32_prefix()
	w.write_u32(algorithm)
	w.write_u32_prefixed(signature)
	w.end_u32_prefix(element2)
	w.end_u32_prefix(signatures)
	w.write_u32_prefixed(signer.cert.raw_public_key_info)
	w.end_u32_prefix(one)
	w.end_u32_prefix(signers)
	return w.data
}

// VerifyResult is the result of a successful `verify_data`.
pub struct VerifyResult {
	is_v1       bool // verified JAR signature (APK v1)
	is_v2       bool // verified APK Signature Scheme v2
	is_v3       bool // verified APK Signature Scheme v3
	certificate x509.Certificate // of the signer
}

// verify_file checks the signatures of APK or AAB `path`, see `verify_data`.
pub fn verify_file(path string, a mem.Allocator) !VerifyResult {
	data := os.read_bytes(path, a)!
	return verify_data(data, a)
}

// verify_data checks the JAR (APK v1) signature and the APK Signature Scheme v2 and v3 signatures of the zip `data`.
// It returns an error if any of them does not verify, if the signers differ or if there is no signature.
pub fn verify_data(data []u8, a mem.Allocator) !VerifyResult {
	res := VerifyResult{}
	r := zip.new_bytes_reader(data, allocator: a)!
	defer {
		r.free()
	}
	sections := central_directory(r, data)!
	block_offset := signing_block_offset(data, &sections)!
	claims_v3 := false
	if block_offset >= 0 {
		pairs := binary.Reader{
			data: data.slice_view(block_offset + 8, int(sections.offset) - 24)
		}
		for !pairs.is_empty() {
			length := pairs.read_u64() or { return error('APK Signing Block: truncated pair') }
			if length < u64(4) || length > u64(pairs.remaining()) {
				return error('APK Signing Block: pair length out of range')
			}
			pair := binary.Reader{
				data: pairs.read_bytes(int(length))!
			}
			id := pair.read_u32()!
			value := pair.read_bytes(pair.remaining())!
			if id != c_v2_block_id && id != c_v3_block_id {
				continue
			}
			scheme := if id == c_v2_block_id { 2 } else { 3 }
			checked := verify_scheme(data, &sections, block_offset, value, scheme, a) or {
				return error('APK Signature Scheme v${scheme}: ${err.msg()}'@error)
			}
			check_same_signer(&res, &checked.certificate)!
			if scheme == 2 {
				res.is_v2 = true
				claims_v3 = checked.claims_v3
			} else {
				res.is_v3 = true
			}
		}
	}
	if claims_v3 && !res.is_v3 {
		return error('APK Signature Scheme v2 signer says the APK is signed with v3, which is missing')
	}
	jar := verify_jar(r, a) or { return error('JAR signature: ${err.msg()}'@error) }
	if jar.is_signed {
		check_same_signer(&res, &jar.certificate)!
		res.is_v1 = true
		if jar.apk_signed.contains('2') && !res.is_v2 {
			return error('JAR signature says the APK is signed with APK Signature Scheme v2, which is missing')
		}
		if jar.apk_signed.contains('3') && !res.is_v3 {
			return error('JAR signature says the APK is signed with APK Signature Scheme v3, which is missing')
		}
	}
	if !res.is_v1 && !res.is_v2 && !res.is_v3 {
		return error('no JAR signature and no APK Signing Block found, the file is not signed')
	}
	return res
}

// check_same_signer sets the signer certificate of `res` to `cert`, or checks that it is the same.
fn check_same_signer(res &VerifyResult, cert &x509.Certificate) ! {
	if res.certificate.raw.len == 0 {
		res.certificate = *cert
		return
	}
	if res.certificate.raw != cert.raw {
		return error('the signature schemes have different signers')
	}
}

struct SchemeResult {
	certificate x509.Certificate
	claims_v3   bool // a v2 stripping protection attribute says the APK has a v3 signature
}

// verify_scheme checks the v2 or v3 (`scheme`) pair `value` of the signing block at `block_offset` and returns
// the certificate of its first signer.
fn verify_scheme(data []u8, sections &zip.CentralDirectory, block_offset int, value []u8, scheme int, a mem.Allocator) !SchemeResult {
	res := SchemeResult{}
	outer := binary.Reader{
		data: value
	}
	signers := binary.Reader{
		data: outer.read_u32_prefixed()!
	}
	count := 0
	for !signers.is_empty() {
		signer := binary.Reader{
			data: signers.read_u32_prefixed()!
		}
		signed_data := signer.read_u32_prefixed()!
		min_sdk := u32(0)
		max_sdk := u32(0)
		if scheme == 3 {
			min_sdk = signer.read_u32()!
			max_sdk = signer.read_u32()!
		}
		signatures := binary.Reader{
			data: signer.read_u32_prefixed()!
		}
		public_key_info := signer.read_u32_prefixed()!
		public_key := x509.parse_public_key(public_key_info)!
		// the strongest supported signature is checked
		algorithms := []u32{@allocator: a}
		algorithm := u32(0)
		signature := []u8{}
		for !signatures.is_empty() {
			element := binary.Reader{
				data: signatures.read_u32_prefixed()!
			}
			id := element.read_u32()!
			bytes := element.read_u32_prefixed()!
			algorithms << id
			if _ := hash_of_algorithm(id) {
				if algorithm == 0 || id == c_rsa_pkcs1_sha512 {
					algorithm = id
					signature = bytes
				}
			}
		}
		hash := hash_of_algorithm(algorithm) or {
			return error('no supported signature algorithm in ${algorithms} (RSA PKCS#1 v1.5 only)'@error)
		}
		rsa.verify_pkcs1v15(&public_key, hash, x509.hash_data(hash, signed_data, a), signature) or {
			return error('the signature of the signed data does not verify')
		}
		signed := binary.Reader{
			data: signed_data
		}
		digests := binary.Reader{
			data: signed.read_u32_prefixed()!
		}
		certificates := binary.Reader{
			data: signed.read_u32_prefixed()!
		}
		if scheme == 3 {
			if signed.read_u32()! != min_sdk || signed.read_u32()! != max_sdk {
				return error('the SDK versions of the signer and of its signed data differ')
			}
		}
		attributes := binary.Reader{
			data: signed.read_u32_prefixed()!
		}
		for !attributes.is_empty() {
			attribute := binary.Reader{
				data: attributes.read_u32_prefixed()!
			}
			if attribute.read_u32()! == c_stripping_protection_id && attribute.read_u32()! == 3 {
				res.claims_v3 = true
			}
		}
		digest_algorithms := []u32{@allocator: a}
		expected := []u8{}
		for !digests.is_empty() {
			element := binary.Reader{
				data: digests.read_u32_prefixed()!
			}
			id := element.read_u32()!
			bytes := element.read_u32_prefixed()!
			digest_algorithms << id
			if id == algorithm {
				expected = bytes
			}
		}
		if digest_algorithms != algorithms {
			return error('the algorithms of the digests and of the signatures differ')
		}
		if expected != content_digest(data, sections, block_offset, hash, a) {
			return error('the content digest does not match, the APK has been changed after signing')
		}
		if certificates.is_empty() {
			return error('the signer has no certificate')
		}
		cert := x509.parse_certificate(certificates.read_u32_prefixed()!, a)!
		if cert.raw_public_key_info != public_key_info {
			return error('the public key of the signer is not the one of its certificate')
		}
		if count == 0 {
			res.certificate = cert
		}
		count++
	}
	if count == 0 {
		return error('no signers')
	}
	return res
}

struct JarResult {
	is_signed   bool
	certificate x509.Certificate
	apk_signed  string // `X-Android-APK-Signed` of the signature file
}

// ManifestSection is a section of a JAR manifest or signature file, attribute names in lower case.
struct ManifestSection {
	raw        []u8 // bytes of the section including the empty line that ends it
	attributes #[string]string
}

// parse_manifest returns the sections of JAR manifest or signature file `data`.
fn parse_manifest(data []u8, a mem.Allocator) []ManifestSection {
	sections := []ManifestSection{@allocator: a}
	position := 0
	for position < data.len {
		start := position
		attributes := #[string]string{@allocator: a}
		name := ''
		value := []u8{@allocator: a}
		for position < data.len {
			end := position
			for end < data.len && data[end] != `\n` {
				end++
			}
			next := end + 1
			if end > position && data[end - 1] == `\r` {
				end--
			}
			if end == position {
				position = next
				break
			}
			if data[position] == ` ` {
				for i in position + 1..end {
					value << data[i]
				}
			} else {
				if name != '' {
					attributes[name] = value.bytestr(a)
				}
				line := data.slice_view(position, end).bytestr(a)
				name = line.all_before(':', a).to_lower(a)
				value = line.all_after(': ', a).bytes(a)
			}
			position = next
		}
		if name != '' {
			attributes[name] = value.bytestr(a)
		}
		if attributes.len > 0 {
			end := if position < data.len { position } else { data.len }
			sections << ManifestSection{
				raw:        data.slice_view(start, end)
				attributes: attributes
			}
		}
	}
	return sections
}

// hash_of_digest_name returns the hash of JAR digest attribute prefix `name` (`sha-256` of `SHA-256-Digest`).
fn hash_of_digest_name(name string) ?rsa.Hash {
	if name == 'sha1' || name == 'sha-1' {
		return .sha1
	}
	if name == 'sha-256' {
		return .sha256
	}
	if name == 'sha-384' {
		return .sha384
	}
	if name == 'sha-512' {
		return .sha512
	}
	return none
}

// check_digests checks that the `<hash>-Digest<suffix>` attributes of `section` are the digests of `data`.
// It returns `false` if `section` has no supported digest attribute.
fn check_digests(section &ManifestSection, suffix string, data []u8, a mem.Allocator) !bool {
	has_digest := false
	for key, value in section.attributes {
		if !key.ends_with(suffix) {
			continue
		}
		hash := hash_of_digest_name(key.all_before_last(suffix, a)) or { continue }
		if base64.decode(value, a) != x509.hash_data(hash, data, a) {
			return error('digest ${key} does not match'@error)
		}
		has_digest = true
	}
	return has_digest
}

// verify_jar checks the JAR signature of the entries of `r`.
fn verify_jar(r &zip.Reader, a mem.Allocator) !JarResult {
	res := JarResult{}
	manifest_index := r.index_of('META-INF/MANIFEST.MF')
	sf_names := []string{@allocator: a}
	for i in 0..r.len() {
		entry := r.entry(i)!
		upper := entry.name.to_upper(a)
		if is_jar_signature_entry(entry.name) && upper.ends_with('.SF') {
			sf_names << entry.name
		}
	}
	if manifest_index < 0 || sf_names.len == 0 {
		return res
	}
	manifest := parse_manifest(r.extract_to_bytes(manifest_index)!, a)
	if manifest.len == 0 {
		return error('empty manifest')
	}
	manifest_bytes := r.extract_to_bytes(manifest_index)!
	by_name := #[string]int{@allocator: a}
	for i in 1..manifest.len {
		name := manifest[i].attributes['name'] or { return error('manifest section without name') }
		by_name[name] = i
	}
	for sf_name in sf_names {
		base := sf_name.all_before_last('.', a)
		block_index := r.index_of('${base}.RSA'@(a))
		if block_index < 0 {
			return error('"${sf_name}" has no "${base}.RSA" (DSA and EC signatures are not supported)'@error)
		}
		sf_bytes := r.extract_to_bytes(r.index_of(sf_name))!
		signed_data := pkcs7.parse_signed_data(r.extract_to_bytes(block_index)!, a)!
		pkcs7.verify_detached(&signed_data, sf_bytes) or {
			return error('signature of "${sf_name}" does not verify: ${err.msg()}'@error)
		}
		cert := signed_data.signer_certificate(&signed_data.signer_infos[0]) or {
			return error('"${base}.RSA" has no signer certificate'@error)
		}
		sf := parse_manifest(sf_bytes, a)
		if sf.len == 0 {
			return error('empty signature file "${sf_name}"'@error)
		}
		res.apk_signed = sf[0].attributes['x-android-apk-signed'] or { '' }
		// the digest of the whole manifest, or else the digests of all its sections, must match
		has_manifest_digest := check_digests(&sf[0], '-digest-manifest', manifest_bytes, a) or { false }
		if !has_manifest_digest {
			signed_names := #[string]bool{@allocator: a}
			for i in 1..sf.len {
				name := sf[i].attributes['name'] or { return error('signature file section without name') }
				section := by_name[name] or { return error('"${name}" of "${sf_name}" is not in the manifest'@error) }
				if !check_digests(&sf[i], '-digest', manifest[section].raw, a)! {
					return error('"${name}" of "${sf_name}" has no supported digest'@error)
				}
				signed_names[name] = true
			}
			for name, _ in by_name {
				if name !in signed_names {
					return error('"${name}" is not signed by "${sf_name}"'@error)
				}
			}
		}
		if !res.is_signed {
			res.certificate = *cert
		} else if res.certificate.raw != cert.raw {
			return error('the JAR signers differ')
		}
		res.is_signed = true
	}
	for i in 1..manifest.len {
		name := manifest[i].attributes['name'] or { '' }
		index := r.index_of(name)
		if index < 0 {
			return error('"${name}" of the manifest is not in the archive'@error)
		}
		if !check_digests(&manifest[i], '-digest', r.extract_to_bytes(index)!, a)! {
			return error('"${name}" has no supported digest in the manifest'@error)
		}
	}
	for i in 0..r.len() {
		entry := r.entry(i)!
		if !entry.is_dir && !is_jar_signature_entry(entry.name) && entry.name !in by_name {
			return error('"${entry.name}" is not signed'@error)
		}
	}
	return res
}

// text returns `res` as `apksigner verify -v --print-certs` prints it.
pub fn (res &VerifyResult) text(a mem.Allocator) string {
	cert := &res.certificate
	lines := []string{@allocator: a}
	lines << 'Verifies'
	lines << 'Verified using v1 scheme (JAR signing): ${res.is_v1}'@(a)
	lines << 'Verified using v2 scheme (APK Signature Scheme v2): ${res.is_v2}'@(a)
	lines << 'Verified using v3 scheme (APK Signature Scheme v3): ${res.is_v3}'@(a)
	lines << 'Number of signers: 1'
	lines << 'Signer #1 certificate DN: ${cert.subject.str(a)}'@(a)
	lines << 'Signer #1 certificate SHA-256 digest: ${hex.encode(cert.fingerprint_sha256(a), a)}'@(a)
	lines << 'Signer #1 certificate SHA-1 digest: ${hex.encode(cert.fingerprint_sha1(a), a)}'@(a)
	lines << 'Signer #1 key algorithm: RSA'
	lines << 'Signer #1 key size (bits): ${cert.rsa_public_key.size() * 8}'@(a)
	return lines.join('\n', a)
}
