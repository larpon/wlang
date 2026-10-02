// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import rand
$import time
$import strconv
$import crypto.sha3
$import math.big
$import os

default_id_length :: 24
min_id_length :: 2
max_id_length :: 32
// ~22k hosts before 50% chance of initial counter collision
max_session_count :: 476782367

// Cuid2Generator can be used to get secure, collision-resistant ids optimized for horizontal scaling and performance. Next generation UUIDs.
pub struct Cuid2Generator {
	// A counter that will be used to affect the entropy of
	// successive id generation calls
	session_counter i64
	// A unique string that will be used by the Cuid generator
	// to help prevent collisions when generating Cuids in a
	// distributed system.
	fingerprint     string
	// A PRNG that has a PRNG interface
	prng            &rand.PRNG = rand.get_current_rng()
	// Length of the generated Cuid, min = 2, max = 32, default = 24
	length          int = default_id_length
}

@[params]
pub struct Cuid2Param {
	// A PRNG that has a PRNG interface
	prng   &rand.PRNG = rand.get_current_rng()
	// Length of the generated Cuid, min = 2, max = 32, default = 24
	length int = default_id_length
}

// new Create a cuid2 UUID generator.
pub fn new(param Cuid2Param) Cuid2Generator {
	return Cuid2Generator{
		prng:   param.prng
		length: param.length
	}
}

// generate Generate a new cuid2 UUID.
// It is an alias to function `cuid2()`
pub fn (g &Cuid2Generator) generate() string {
	return g.cuid2()
}

// cuid2 generates a random (cuid2) UUID.
// Secure, collision-resistant ids optimized for horizontal
// scaling and performance. Next generation UUIDs.
// Ported from https://github.com/paralleldrive/cuid2
pub fn (g &Cuid2Generator) cuid2() string {
	if g.length < min_id_length || g.length > max_id_length {
		panic('cuid2 length(${g.length}) out of range: min=${min_id_length}, max=${max_id_length}')
	}

	prng := g.prng
	first_letter := prng.string(1).to_lower()
	now := strconv.format_int(time.now().unix_milli(), 36)
	if g.session_counter == 0 {
		// First call, init session counter, fingerprint.
		g.session_counter = i64(prng.f64() * max_session_count)
		g.fingerprint = create_fingerprint(prng, get_environment_key_string())
	}
	g.session_counter = g.session_counter + 1
	count := strconv.format_int(g.session_counter, 36)

	// The salt should be long enough to be globally unique
	// across the full length of the hash. For simplicity,
	// we use the same length as the intended id output.
	salt := create_entropy(g.length, prng)
	hash_input := '${now}${salt}${count}${g.fingerprint}'
	// NOTE: W has no `[..]` slices
	hash_digest := '${first_letter}${hash(hash_input).substr(1, g.length)}'
	return hash_digest
}

// next generates a new cuid2 UUID.
// It is an alias to function `cuid2()`
pub fn (g &Cuid2Generator) next() ?string {
	return g.cuid2()
}

// is_cuid checks whether a given `cuid` has a valid form and length.
pub fn is_cuid(cuid string) bool {
	if cuid.len < min_id_length || cuid.len > max_id_length {
		return false
	}

	// first letter should in [a..z]
	if cuid[0] < u8(`a`) || cuid[0] > u8(`z`) {
		return false
	}

	// other letter should in [a..z,0..9]
	// TODO: W has no `for c in <string>`
	for i in 1..cuid.len {
		letter := cuid[i]
		if (letter >= u8(`a`) && letter <= u8(`z`)) || (letter >= u8(`0`) && letter <= u8(`9`)) {
			continue
		}
		return false
	}
	return true
}

fn create_entropy(length int, prng &rand.PRNG) string {
	entropy := ''
	for entropy.len < length {
		randomness := i64(prng.f64() * 36)
		entropy = '${entropy}${strconv.format_int(randomness, 36)}'
	}
	return entropy
}

// create_fingerprint This is a fingerprint of the host environment.
// It is used to help prevent collisions when generating ids in a
// distributed system. If no global object is available, you can
// pass in your own, or fall back on a random string.
fn create_fingerprint(prng &rand.PRNG, env_key_string string) string {
	source_string := create_entropy(max_id_length, prng)
	if env_key_string.len > 0 {
		source_string = '${source_string}${env_key_string}'
	}
	source_string_hash := hash(source_string)
	return source_string_hash.substr(1, int(source_string_hash.len))
}

fn hash(input string) string {
	hash_ := sha3.new512() or { panic(err.msg()) }
	hash_.write(input.bytes()) or { panic(err.msg()) }
	hash_digest := hash_.checksum()

	// Drop the first character because it will bias
	// the histogram to the left.
	s := big.integer_from_bytes(hash_digest).radix_str(36)
	return s.substr(1, int(s.len))
}

fn get_environment_key_string() string {
	env := os.environ()
	keys := []string{}

	// Discard values of environment variables
	for _, variable in env {
		index := variable.index('=') or { int(variable.len) }
		key := variable.substr(0, index)
		keys << key
	}
	return keys.join('')
}
