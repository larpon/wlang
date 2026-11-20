// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `pkcs7` creates, parses and verifies PKCS#7/CMS `SignedData` (RFC 5652) with RSA PKCS#1 v1.5 signatures.
// Examples are `.p7s` files made by `openssl cms -sign` and `META-INF/*.RSA` files of signed JARs.
//
// ```w
// der := pkcs7.create_signed_data(content, cert_der, &key, signed_attributes: true)!
// sd := pkcs7.parse_signed_data(der)!
// pkcs7.verify_detached(&sd, content)!
// ```
//
// NOTE: signers must be identified by issuer and serial number, other certificate formats than X.509 are skipped and
// certificate chains are not checked
$import mem
$import time
$import encoding.asn1
$import crypto.rsa
$import crypto.x509

pub c_oid_data :: '1.2.840.113549.1.7.1' // id-data content type
pub c_oid_signed_data :: '1.2.840.113549.1.7.2' // id-signedData content type
pub c_oid_content_type :: '1.2.840.113549.1.9.3' // contentType attribute
pub c_oid_message_digest :: '1.2.840.113549.1.9.4' // messageDigest attribute
pub c_oid_signing_time :: '1.2.840.113549.1.9.5' // signingTime attribute

// NOTE: byte fields are *views* into `SignedData.raw`
pub struct SignerInfo {
	version                 int
	raw_issuer              []u8 // DER of issuer Name of signer's certificate
	serial                  []u8 // content of serial number INTEGER of signer's certificate
	digest_hash             rsa.Hash
	signature_algorithm_oid string
	raw_signed_attributes   []u8 // DER of `[0] IMPLICIT` signed attributes
	signature               []u8
}

// NOTE: byte fields are *views* into `raw`
pub struct SignedData {
	raw          []u8 // DER of ContentInfo
	version      int
	content_type string // eContentType OID
	has_content  bool
	content      []u8
	certificates []x509.Certificate
	signer_infos []SignerInfo
	allocator    mem.Allocator
}

// parse_signed_data returns `SignedData` of DER ContentInfo `der`
pub fn parse_signed_data(der []u8, a mem.Allocator) !SignedData {
	alloc :: __pick_allocator(a, context.@allocator)
	sd := SignedData{
		raw:          der.clone(alloc)
		certificates: []x509.Certificate{@allocator: alloc}
		signer_infos: []SignerInfo{@allocator: alloc}
		allocator:    alloc
	}
	sd.parse() or {
		sd.free()
		return err
	}
	return sd
}

fn (sd &SignedData) parse() ! {
	outer := asn1.make_reader(sd.raw)
	content_info := outer.read_sequence()!
	outer.check_empty()!
	content_type := content_info.read_expect(asn1.c_tag_oid)!
	if !content_type.is_oid(c_oid_signed_data) {
		return error('pkcs7: ContentInfo is not signedData'@error)
	}
	explicit := content_info.read_explicit(0)!
	content_info.check_empty()!
	signed := explicit.read_sequence()!
	explicit.check_empty()!
	sd.version = int(signed.read_integer_i64()!)
	if sd.version < 1 || sd.version > 5 {
		return error('pkcs7: SignedData version ${sd.version} is not valid'@error)
	}
	// digestAlgorithms are repeated in each SignerInfo
	signed.read_set()!
	encap := signed.read_sequence()!
	sd.content_type = encap.read_oid(sd.allocator)!
	if encap.has_tag(asn1.context_tag(0, true)!) {
		inner := encap.read_explicit(0)!
		sd.content = inner.read_octet_string()!
		inner.check_empty()!
		sd.has_content = true
	}
	encap.check_empty()!
	if signed.has_tag(asn1.context_tag(0, true)!) {
		certificates := signed.read_expect(asn1.context_tag(0, true)!)!.reader()
		for !certificates.is_empty() {
			element := certificates.read_element()!
			if element.tag != asn1.c_tag_sequence {
				// other certificate formats are skipped
				continue
			}
			sd.certificates << x509.parse_certificate(element.raw, sd.allocator)!
		}
	}
	// CRLs are skipped
	if signed.has_tag(asn1.context_tag(1, true)!) {
		signed.read_element()!
	}
	infos := signed.read_set()!
	for !infos.is_empty() {
		info := infos.read_sequence()!
		sd.signer_infos << read_signer_info(&info, sd.allocator)!
	}
	signed.check_empty()!
}

fn read_signer_info(info &asn1.Reader, alloc mem.Allocator) !SignerInfo {
	version :: int(info.read_integer_i64()!)
	if version != 1 {
		return error('pkcs7: SignerInfo version ${version} is not supported, only IssuerAndSerialNumber'@error)
	}
	issuer_and_serial := info.read_sequence()!
	issuer := issuer_and_serial.read_expect(asn1.c_tag_sequence)!
	serial := issuer_and_serial.read_expect(asn1.c_tag_integer)!
	issuer_and_serial.check_empty()!
	digest_algorithm := info.read_sequence()!
	digest_oid := digest_algorithm.read_expect(asn1.c_tag_oid)!
	digest_hash := x509.hash_of_digest_oid(&digest_oid)!
	attributes := []u8{}
	if info.has_tag(asn1.context_tag(0, true)!) {
		attributes = info.read_element()!.raw
	}
	signature_algorithm := info.read_sequence()!
	signature_oid := signature_algorithm.read_oid(alloc)!
	signature := info.read_octet_string() or {
		alloc.free(signature_oid.str)
		return err
	}

	// unsigned attributes are skipped
	if info.has_tag(asn1.context_tag(1, true)!) {
		info.read_element()!
	}
	info.check_empty() or {
		alloc.free(signature_oid.str)
		return err
	}
	return SignerInfo{
		version:                 version
		raw_issuer:              issuer.raw
		serial:                  serial.content
		digest_hash:             digest_hash
		signature_algorithm_oid: signature_oid
		raw_signed_attributes:   attributes
		signature:               signature
	}
}

// free frees `sd`.
pub fn (sd &SignedData) free() {
	for cert in sd.certificates {
		cert.free()
	}
	sd.certificates.free()
	for info in sd.signer_infos {
		sd.allocator.free(info.signature_algorithm_oid.str)
	}
	sd.signer_infos.free()
	if sd.content_type.len > 0 {
		sd.allocator.free(sd.content_type.str)
	}
	sd.raw.free()
}

// signer_certificate returns the certificate of `info` in `sd`, or `none`.
pub fn (sd &SignedData) signer_certificate(info &SignerInfo) ?&x509.Certificate {
	for i in 0..sd.certificates.len {
		cert := &sd.certificates[i]
		if cert.raw_issuer == info.raw_issuer && cert.serial == info.serial {
			return cert
		}
	}
	return none
}

// verify checks the signatures of all signers of `sd` over its encapsulated content.
pub fn verify(sd &SignedData) ! {
	if !sd.has_content {
		return error('pkcs7: SignedData has no encapsulated content, use verify_detached'@error)
	}
	verify_signers(sd, sd.content)!
}

// verify_detached checks the signatures of all signers of `sd` over detached `content`.
pub fn verify_detached(sd &SignedData, content []u8) ! {
	if sd.has_content {
		return error('pkcs7: SignedData has encapsulated content, use verify'@error)
	}
	verify_signers(sd, content)!
}

fn verify_signers(sd &SignedData, content []u8) ! {
	if sd.signer_infos.len == 0 {
		return error('pkcs7: SignedData has no signers'@error)
	}
	for info in sd.signer_infos {
		cert := sd.signer_certificate(&info) or {
			return error('pkcs7: SignedData has no certificate of its signer'@error)
		}
		verify_signer(sd, &info, cert, content)!
	}
}

// verify_signer checks signature of `info` over `content` or, if present, over its signed attributes.
// Signed attributes must have contentType of `sd` and messageDigest of `content` (RFC 5652 section 5.4).
fn verify_signer(sd &SignedData, info &SignerInfo, cert &x509.Certificate, content []u8) ! {
	if cert.public_key_algorithm != .rsa {
		return error('pkcs7: signer key algorithm ${cert.public_key_oid} is not supported'@error)
	}
	if info.signature_algorithm_oid != x509.c_oid_rsa_encryption
		&& info.signature_algorithm_oid != x509.rsa_signature_oid(info.digest_hash) {
		return error('pkcs7: signature algorithm ${info.signature_algorithm_oid} is not supported'@error)
	}
	content_digest := x509.hash_data(info.digest_hash, content)
	defer {
		content_digest.free()
	}
	if info.raw_signed_attributes.len == 0 {
		// RFC 5652 section 5.3
		if sd.content_type != c_oid_data {
			return error('pkcs7: content type ${sd.content_type} needs signed attributes'@error)
		}
		rsa.verify_pkcs1v15(&cert.rsa_public_key, info.digest_hash, content_digest, info.signature)!
		return
	}
	content_type := read_attribute_value(info.raw_signed_attributes, c_oid_content_type)!
	if content_type.tag != asn1.c_tag_oid || !content_type.is_oid(sd.content_type) {
		return error('pkcs7: contentType attribute does not match the content type'@error)
	}
	message_digest := read_attribute_value(info.raw_signed_attributes, c_oid_message_digest)!
	if message_digest.tag != asn1.c_tag_octet_string || message_digest.content != content_digest {
		return error('pkcs7: messageDigest attribute does not match the content'@error)
	}
	attributes := info.raw_signed_attributes.clone()
	defer {
		attributes.free()
	}
	attributes[0] = asn1.c_tag_set
	attributes_digest := x509.hash_data(info.digest_hash, attributes)
	defer {
		attributes_digest.free()
	}
	rsa.verify_pkcs1v15(&cert.rsa_public_key, info.digest_hash, attributes_digest, info.signature)!
}

// read_attribute_value returns the single value of attribute `oid` in DER `raw_attributes`.
fn read_attribute_value(raw_attributes []u8, oid string) !asn1.Element {
	outer := asn1.make_reader(raw_attributes)
	attributes := outer.read_element()!.reader()
	found := false
	value := asn1.Element{}
	for !attributes.is_empty() {
		attribute := attributes.read_sequence()!
		attribute_oid := attribute.read_expect(asn1.c_tag_oid)!
		if !attribute_oid.is_oid(oid) {
			continue
		}
		if found {
			return error('pkcs7: signed attribute ${oid} is repeated'@error)
		}
		values := attribute.read_set()!
		value = values.read_element() or {
			return error('pkcs7: signed attribute ${oid} has no value'@error)
		}
		if !values.is_empty() {
			return error('pkcs7: signed attribute ${oid} has more than one value'@error)
		}
		attribute.check_empty()!
		found = true
	}
	if !found {
		return error('pkcs7: signed attributes have no ${oid}'@error)
	}
	return value
}

@[params]
pub struct SignConfig {
	hash              rsa.Hash = .sha256 // digest algorithm
	signed_attributes bool // write contentType, messageDigest and signingTime attributes, like `openssl cms -sign`
	signing_time      time.Time // time of the signingTime attribute ("now" if not set)
	attached          bool // put `content` in SignedData instead
	allocator         mem.Allocator
}

// create_signed_data returns DER ContentInfo of a `SignedData` over `content`, signed by `key` with certificate `cert_der`.
// NOTE: the defaults make a detached signature without signed attributes, like `jarsigner` and `apksigner` for JARs
pub fn create_signed_data(content []u8, cert_der []u8, key &rsa.PrivateKey, config SignConfig) ![]u8 {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	cert := x509.parse_certificate(cert_der)!
	defer {
		cert.free()
	}
	if cert.public_key_algorithm != .rsa || cert.rsa_public_key.n != key.public_key.n {
		return error('pkcs7: key does not match the certificate'@error)
	}
	hash :: config.hash
	content_digest := x509.hash_data(hash, content)
	defer {
		content_digest.free()
	}
	attributes := []u8{}
	defer {
		attributes.free()
	}
	signed_digest := content_digest
	if config.signed_attributes {
		attributes = marshal_signed_attributes(content_digest, config.signing_time)!
		signed_digest = x509.hash_data(hash, attributes)
		attributes[0] = asn1.context_tag(0, true)!
	}
	defer {
		if config.signed_attributes {
			signed_digest.free()
		}
	}
	signature := rsa.sign_pkcs1v15(key, hash, signed_digest)!
	defer {
		signature.free()
	}
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.begin_sequence()
	w.write_oid(c_oid_signed_data)!
	w.begin_explicit(0)!
	w.begin_sequence()
	w.write_integer_i64(1)
	w.begin_set()
	x509.write_algorithm(&w, x509.digest_oid(hash))!
	w.end()!
	w.begin_sequence()
	w.write_oid(c_oid_data)!
	if config.attached {
		w.begin_explicit(0)!
		w.write_octet_string(content)
		w.end()!
	}
	w.end()!
	w.begin(asn1.context_tag(0, true)!)!
	w.write_raw(cert.raw)
	w.end()!
	w.begin_set()
	w.begin_sequence()
	w.write_integer_i64(1)
	w.begin_sequence()
	w.write_raw(cert.raw_issuer)
	w.write_element(asn1.c_tag_integer, cert.serial)!
	w.end()!
	x509.write_algorithm(&w, x509.digest_oid(hash))!
	w.write_raw(attributes)
	x509.write_algorithm(&w, x509.c_oid_rsa_encryption)!
	w.write_octet_string(signature)
	w.end()!
	w.end()!
	w.end()!
	w.end()!
	w.end()!
	return w.clone_bytes(alloc)!
}

// marshal_signed_attributes returns DER SET OF contentType id-data, messageDigest `digest` and signingTime `signing_time` attributes.
fn marshal_signed_attributes(digest []u8, signing_time time.Time) ![]u8 {
	t := signing_time
	if t.unix() == 0 && t.year == 0 {
		t = time.now()
	}
	w := asn1.make_writer()
	defer {
		w.free()
	}
	w.begin_set()
	w.begin_sequence()
	w.write_oid(c_oid_content_type)!
	w.begin_set()
	w.write_oid(c_oid_data)!
	w.end()!
	w.end()!
	w.begin_sequence()
	w.write_oid(c_oid_signing_time)!
	w.begin_set()
	w.write_time(t)!
	w.end()!
	w.end()!
	w.begin_sequence()
	w.write_oid(c_oid_message_digest)!
	w.begin_set()
	w.write_octet_string(digest)
	w.end()!
	w.end()!
	w.end_set_of()!
	return w.clone_bytes()!
}
