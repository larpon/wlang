// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `x509` parses and creates X.509 certificates (RFC 5280) and reads and writes RSA keys in PKCS#1 and PKCS#8.
//
// ```w
// cert := x509.parse_certificate(der)!
// println(cert.subject.str())
// println(x509.fingerprint_hex(cert.fingerprint_sha256()))
// ```
$import mem
$import time
$import encoding.asn1
$import encoding.hex
$import crypto.rsa
$import crypto.sha1
$import crypto.sha256
$import crypto.sha512
$import math.big

$load './name.w'
$load './keys.w'
$load './create.w'

pub c_oid_rsa_encryption :: '1.2.840.113549.1.1.1' // rsaEncryption
pub c_oid_sha1_with_rsa :: '1.2.840.113549.1.1.5' // sha1WithRSAEncryption
pub c_oid_sha224_with_rsa :: '1.2.840.113549.1.1.14' // sha224WithRSAEncryption
pub c_oid_sha256_with_rsa :: '1.2.840.113549.1.1.11' // sha256WithRSAEncryption
pub c_oid_sha384_with_rsa :: '1.2.840.113549.1.1.12' // sha384WithRSAEncryption
pub c_oid_sha512_with_rsa :: '1.2.840.113549.1.1.13' // sha512WithRSAEncryption
pub c_oid_ec_public_key :: '1.2.840.10045.2.1' // id-ecPublicKey
pub c_oid_ecdsa_with_sha256 :: '1.2.840.10045.4.3.2' // ecdsa-with-SHA256
pub c_oid_ecdsa_with_sha384 :: '1.2.840.10045.4.3.3' // ecdsa-with-SHA384
pub c_oid_ecdsa_with_sha512 :: '1.2.840.10045.4.3.4' // ecdsa-with-SHA512
pub c_oid_curve_p256 :: '1.2.840.10045.3.1.7' // prime256v1, NIST P-256
pub c_oid_curve_p384 :: '1.3.132.0.34' // secp384r1, NIST P-384

pub c_oid_sha1 :: '1.3.14.3.2.26' // SHA-1 digest
pub c_oid_sha224 :: '2.16.840.1.101.3.4.2.4' // SHA-224 digest
pub c_oid_sha256 :: '2.16.840.1.101.3.4.2.1' // SHA-256 digest
pub c_oid_sha384 :: '2.16.840.1.101.3.4.2.2' // SHA-384 digest
pub c_oid_sha512 :: '2.16.840.1.101.3.4.2.3' // SHA-512 digest

pub c_oid_common_name :: '2.5.4.3' // CN
pub c_oid_country :: '2.5.4.6' // C
pub c_oid_locality :: '2.5.4.7' // L
pub c_oid_state :: '2.5.4.8' // ST
pub c_oid_street :: '2.5.4.9' // STREET
pub c_oid_organization :: '2.5.4.10' // O
pub c_oid_organizational_unit :: '2.5.4.11' // OU
pub c_oid_email_address :: '1.2.840.113549.1.9.1' // emailAddress, `keytool`'s `EMAILADDRESS`
pub c_oid_domain_component :: '0.9.2342.19200300.100.1.25' // DC

pub c_oid_subject_key_identifier :: '2.5.29.14' // SubjectKeyIdentifier extension
pub c_oid_authority_key_identifier :: '2.5.29.35' // AuthorityKeyIdentifier extension
pub c_oid_basic_constraints :: '2.5.29.19' // BasicConstraints extension
pub c_oid_key_usage :: '2.5.29.15' // KeyUsage extension

pub enum SignatureAlgorithm {
	unknown
	sha1_with_rsa
	sha224_with_rsa
	sha256_with_rsa
	sha384_with_rsa
	sha512_with_rsa
	ecdsa_with_sha256
	ecdsa_with_sha384
	ecdsa_with_sha512
}

// is_rsa returns `true` if `s` is an RSA PKCS#1 v1.5 algorithm.
pub fn (s SignatureAlgorithm) is_rsa() bool {
	return s == .sha1_with_rsa || s == .sha224_with_rsa || s == .sha256_with_rsa || s == .sha384_with_rsa || s == .sha512_with_rsa
}

// hash returns hash function of `s`, or an error if `s` is `.unknown`.
pub fn (s SignatureAlgorithm) hash() !rsa.Hash {
	if s == .unknown {
		return error('x509: unknown signature algorithm'@error)
	}
	hash :rsa.Hash= match s {
		.sha1_with_rsa { .sha1 }
		.sha224_with_rsa { .sha224 }
		.sha256_with_rsa, .ecdsa_with_sha256 { .sha256 }
		.sha384_with_rsa, .ecdsa_with_sha384 { .sha384 }
		else { .sha512 }
	}
	return hash
}

pub enum PublicKeyAlgorithm {
	unknown
	rsa
	ec
}

pub struct Extension {
	oid      string
	critical bool
	value    []u8 // content of the extnValue OCTET STRING, a view into `Certificate.raw`
}

// Certificate is a parsed X.509 certificate
// NOTE: all byte fields are *views* into `raw`
pub struct Certificate {
	raw                     []u8 // DER of certificate
	raw_tbs                 []u8 // DER of TBSCertificate signed part
	version                 int // 1, 2 or 3
	serial                  []u8 // content of serial number INTEGER, two's complement big endian
	signature_algorithm     SignatureAlgorithm
	signature_algorithm_oid string
	issuer                  Name
	raw_issuer              []u8 // DER of issuer Name
	subject                 Name
	raw_subject             []u8 // DER of subject Name
	not_before              time.Time
	not_after               time.Time
	public_key_algorithm    PublicKeyAlgorithm
	public_key_oid          string // algorithm OID of public key
	rsa_public_key          rsa.PublicKey // set for `.rsa`
	ec_curve_oid            string // named curve OID, set for `.ec`
	ec_point                []u8 // uncompressed or compressed curve point
	raw_public_key_info     []u8 // DER of the SubjectPublicKeyInfo
	extensions              []Extension
	signature               []u8
	allocator               mem.Allocator
}

// parse_certificate returns certificate of DER bytes `der`.
// NOTE: the certificate keeps a copy of `der`
pub fn parse_certificate(der []u8, a mem.Allocator) !Certificate {
	alloc :: __pick_allocator(a, context.@allocator)
	cert := Certificate{
		raw:        der.clone(alloc)
		extensions: []Extension{@allocator: alloc}
		allocator:  alloc
		issuer:     Name{
			attributes: []Attribute{@allocator: alloc}
			allocator:  alloc
		}
		subject:    Name{
			attributes: []Attribute{@allocator: alloc}
			allocator:  alloc
		}
	}
	cert.parse() or {
		cert.free()
		return err
	}
	return cert
}

fn (c &Certificate) parse() ! {
	alloc :: c.allocator
	outer := asn1.make_reader(c.raw)
	cert_seq := outer.read_sequence()!
	outer.check_empty()!
	tbs_element := cert_seq.read_expect(asn1.c_tag_sequence)!
	c.raw_tbs = tbs_element.raw
	outer_algorithm := cert_seq.read_expect(asn1.c_tag_sequence)!
	signature_bits := cert_seq.read_bit_string()!
	if signature_bits.unused_bits != 0 {
		return error('x509: signature has unused bits'@error)
	}
	c.signature = signature_bits.bytes
	cert_seq.check_empty()!

	tbs := tbs_element.reader()
	c.version = 1
	if tbs.has_tag(asn1.context_tag(0, true)!) {
		version_reader := tbs.read_explicit(0)!
		version :: version_reader.read_integer_i64()!
		version_reader.check_empty()!
		if version < 0 || version > 2 {
			return error('x509: invalid version ${version + 1}'@error)
		}
		c.version = int(version) + 1
	}
	serial := tbs.read_expect(asn1.c_tag_integer)!
	serial.big_integer()!
	c.serial = serial.content
	algorithm := tbs.read_expect(asn1.c_tag_sequence)!
	if algorithm.raw != outer_algorithm.raw {
		return error('x509: signature algorithms of certificate and TBSCertificate differ'@error)
	}
	c.signature_algorithm_oid = algorithm.reader().read_oid(alloc)!
	c.signature_algorithm = signature_algorithm_of(c.signature_algorithm_oid)

	issuer := tbs.read_expect(asn1.c_tag_sequence)!
	c.raw_issuer = issuer.raw
	c.issuer.free()
	c.issuer = parse_name(&issuer, alloc)!
	validity := tbs.read_sequence()!
	c.not_before = validity.read_time()!
	c.not_after = validity.read_time()!
	validity.check_empty()!
	subject := tbs.read_expect(asn1.c_tag_sequence)!
	c.raw_subject = subject.raw
	c.subject.free()
	c.subject = parse_name(&subject, alloc)!

	key_info := tbs.read_expect(asn1.c_tag_sequence)!
	c.raw_public_key_info = key_info.raw
	c.parse_public_key_info(&key_info)!

	// issuerUniqueID [1] and subjectUniqueID [2] of v2 and v3 are skipped
	for number in 1..3 {
		if tbs.has_tag(asn1.context_tag(number, false)!) {
			if c.version < 2 {
				return error('x509: v1 certificate has a unique identifier'@error)
			}
			tbs.read_element()!
		}
	}
	if tbs.has_tag(asn1.context_tag(3, true)!) {
		if c.version < 3 {
			return error('x509: v${c.version} certificate has extensions'@error)
		}
		explicit := tbs.read_explicit(3)!
		c.parse_extensions(&explicit)!
	}
	tbs.check_empty()!
}

fn (c &Certificate) parse_extensions(explicit &asn1.Reader) ! {
	extensions := explicit.read_sequence()!
	explicit.check_empty()!
	for !extensions.is_empty() {
		extension := extensions.read_sequence()!
		oid_element := extension.read_expect(asn1.c_tag_oid)!
		critical := false
		if extension.has_tag(asn1.c_tag_boolean) {
			critical = extension.read_boolean()!
		}
		value := extension.read_octet_string()!
		extension.check_empty()!
		oid := oid_element.oid_value(c.allocator)!
		for previous in c.extensions {
			if previous.oid == oid {
				c.allocator.free(oid.str)
				return error('x509: duplicate extension ${previous.oid}'@error)
			}
		}
		c.extensions << Extension{
			oid:      oid
			critical: critical
			value:    value
		}
	}
}

fn (c &Certificate) parse_public_key_info(key_info &asn1.Element) ! {
	reader := key_info.reader()
	algorithm := reader.read_sequence()!
	oid_element := algorithm.read_expect(asn1.c_tag_oid)!
	c.public_key_oid = oid_element.oid_value(c.allocator)!
	key_bits := reader.read_bit_string()!
	reader.check_empty()!
	if key_bits.unused_bits != 0 {
		return error('x509: public key has unused bits'@error)
	}
	if oid_element.is_oid(c_oid_rsa_encryption) {
		check_rsa_parameters(&algorithm)!
		c.public_key_algorithm = .rsa
		c.rsa_public_key = parse_pkcs1_public_key(key_bits.bytes)!
	} else if oid_element.is_oid(c_oid_ec_public_key) {
		c.ec_curve_oid = algorithm.read_oid(c.allocator)!
		algorithm.check_empty()!
		c.public_key_algorithm = .ec
		c.ec_point = key_bits.bytes
	}
}

// free frees `c`.
pub fn (c &Certificate) free() {
	alloc :: c.allocator
	for extension in c.extensions {
		alloc.free(extension.oid.str)
	}
	c.extensions.free()
	c.issuer.free()
	c.subject.free()
	if c.signature_algorithm_oid.len > 0 {
		alloc.free(c.signature_algorithm_oid.str)
	}
	if c.public_key_oid.len > 0 {
		alloc.free(c.public_key_oid.str)
	}
	if c.ec_curve_oid.len > 0 {
		alloc.free(c.ec_curve_oid.str)
	}
	c.raw.free()
}

// serial_number returns serial number of `c`.
pub fn (c &Certificate) serial_number() !big.Integer {
	element := asn1.Element{
		tag:     asn1.c_tag_integer
		content: c.serial
	}
	return element.big_integer()
}

// is_valid_at returns `true` if `t` is within the validity period of `c`.
pub fn (c &Certificate) is_valid_at(t time.Time) bool {
	return t.unix() >= c.not_before.unix() && t.unix() <= c.not_after.unix()
}

// extension returns first extension `oid` of `c`, or `none`.
pub fn (c &Certificate) extension(oid string) ?Extension {
	for extension in c.extensions {
		if extension.oid == oid {
			return extension
		}
	}
	return none
}

// fingerprint_sha256 returns SHA-256 digest of DER of `c`.
pub fn (c &Certificate) fingerprint_sha256(a mem.Allocator) []u8 {
	return sha256.sum(c.raw, a)
}

// fingerprint_sha1 returns SHA-1 digest of DER of `c`.
pub fn (c &Certificate) fingerprint_sha1(a mem.Allocator) []u8 {
	return sha1.sum(c.raw, a)
}

// fingerprint_hex returns `digest` as upper case hex bytes separated by `:`.
pub fn fingerprint_hex(digest []u8, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	lower := hex.encode(digest)
	defer {
		context.@allocator.free(lower.str)
	}
	text := []u8{cap: digest.len * 3}
	defer {
		text.free()
	}
	for i in 0..digest.len {
		if i > 0 {
			text << `:`
		}
		for j in 0..2 {
			c :: lower.at(i * 2 + j)
			text << if c >= `a` { c - 32 } else { c }
		}
	}
	return text.bytestr(alloc)
}

// check_signed_by checks that signature of `c` is made by the key of `parent`.
// NOTE: only RSA signatures are supported, and `parent` is not checked to be a CA
pub fn (c &Certificate) check_signed_by(parent &Certificate) ! {
	if !c.signature_algorithm.is_rsa() {
		return error('x509: signature algorithm ${c.signature_algorithm_oid} is not supported'@error)
	}
	if parent.public_key_algorithm != .rsa {
		return error('x509: issuer key algorithm ${parent.public_key_oid} is not supported'@error)
	}
	hash :: c.signature_algorithm.hash()!
	digest := hash_data(hash, c.raw_tbs)
	defer {
		digest.free()
	}
	rsa.verify_pkcs1v15(&parent.rsa_public_key, hash, digest, c.signature)!
}

fn signature_algorithm_of(oid string) SignatureAlgorithm {
	return match oid {
		c_oid_sha1_with_rsa { .sha1_with_rsa }
		c_oid_sha224_with_rsa { .sha224_with_rsa }
		c_oid_sha256_with_rsa { .sha256_with_rsa }
		c_oid_sha384_with_rsa { .sha384_with_rsa }
		c_oid_sha512_with_rsa { .sha512_with_rsa }
		c_oid_ecdsa_with_sha256 { .ecdsa_with_sha256 }
		c_oid_ecdsa_with_sha384 { .ecdsa_with_sha384 }
		c_oid_ecdsa_with_sha512 { .ecdsa_with_sha512 }
		else { .unknown }
	}
}

// hash_data returns `hash` digest of `data`.
pub fn hash_data(hash rsa.Hash, data []u8, a mem.Allocator) []u8 {
	return match hash {
		.sha1 { sha1.sum(data, a) }
		.sha224 { sha256.sum224(data, a) }
		.sha256 { sha256.sum(data, a) }
		.sha384 { sha512.sum384(data, a) }
		.sha512 { sha512.sum(data, a) }
	}
}

// digest_oid returns digest algorithm OID of `hash`.
pub fn digest_oid(hash rsa.Hash) string {
	return match hash {
		.sha1 { c_oid_sha1 }
		.sha224 { c_oid_sha224 }
		.sha256 { c_oid_sha256 }
		.sha384 { c_oid_sha384 }
		.sha512 { c_oid_sha512 }
	}
}

// hash_of_digest_oid returns hash function of digest algorithm OID element `oid`.
pub fn hash_of_digest_oid(oid &asn1.Element) !rsa.Hash {
	for hash in [rsa.Hash.sha1, .sha224, .sha256, .sha384, .sha512] {
		if oid.is_oid(digest_oid(hash)) {
			return hash
		}
	}
	return error('x509: unsupported digest algorithm'@error)
}

// rsa_signature_oid returns `<hash>WithRSAEncryption` OID of `hash`.
pub fn rsa_signature_oid(hash rsa.Hash) string {
	return match hash {
		.sha1 { c_oid_sha1_with_rsa }
		.sha224 { c_oid_sha224_with_rsa }
		.sha256 { c_oid_sha256_with_rsa }
		.sha384 { c_oid_sha384_with_rsa }
		.sha512 { c_oid_sha512_with_rsa }
	}
}
