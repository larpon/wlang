// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

$load './any.w'
$load './decoder.w'
$load './encoder.w'

pub null :: Any{}

// Doc is a parsed JSON document.
// The `Any` values found in a document are views of its memory, valid until `free`.
pub struct Doc {
	root      Any
	allocator mem.Allocator
	chunks    []&u8 // keys, strings and numbers of *all* values
}

// parse returns the JSON text `text` parsed as a document.
// The document is allocated by `a`.
// NOTE: using arena allocator here makes parsing *a lot* faster
pub fn parse(text string, a mem.Allocator) !Doc {
	d := make_decoder(text)
	d.is_doc = true
	defer {
		d.free()
	}
	push_context {
		context.@allocator = __pick_allocator(a, context.@allocator)
		doc := Doc{
			allocator: context.@allocator
		}
		d.any_value(&doc.root) or {
			d.free_chunks()
			return err
		}
		d.check_end() or {
			doc.root.free_items()
			d.free_chunks()
			return err
		}
		doc.chunks = d.chunks
		d.chunks = []&u8{}
		return doc
	}
	return error('unreachable')
}

// parse_file returns the JSON file in `path` parsed as a document, like `parse`.
pub fn parse_file(path string, a mem.Allocator) !Doc {
	text := os.read_file(path)!
	defer {
		context.@allocator.free(text.str)
	}
	return parse(text, a)
}

// free frees the memory of the document.
pub fn (doc &Doc) free() {
	doc.root.free_items()
	for chunk in doc.chunks {
		doc.allocator.free(chunk)
	}
	doc.chunks.free()
}

// value returns a view of the value of `key` in the document, or `null`.
// See `Any.value` for the query syntax.
pub fn (doc &Doc) value(key string) Any {
	return doc.root.value(key)
}

// value_opt returns a view of the value of `key` in the document, or an error if there is no value for the key.
pub fn (doc &Doc) value_opt(key string) !Any {
	return doc.root.value_opt(key)
}

// to_any returns a view of the root value of the document.
pub fn (doc &Doc) to_any() Any {
	return doc.root
}

// to_json returns the document as JSON text allocated by `al`.
pub fn (doc &Doc) to_json(al mem.Allocator) string {
	return encode(doc.root, al)
}

// decode returns the document decoded into `defaults`, fields are allocated by `al`.
// Fields without a value in the document keep their value in `defaults`.
pub fn (doc &Doc) decode(defaults $T, al mem.Allocator) !T {
	return doc.root.decode(defaults, al)
}

// reflect returns `defaults` with fields set to keys of the same name, allocated by `al`.
pub fn (doc &Doc) reflect(defaults $T, al mem.Allocator) T {
	return doc.root.reflect(defaults, al)
}

// validate checks that `text` is valid JSON.
pub fn validate(text string) ! {
	d := make_decoder(text)
	defer {
		d.free()
	}
	d.skip_value()!
	d.check_end()!
}

// decode returns the JSON text `text` decoded as a `T` allocated by `a`.
// Structs, arrays, fixed arrays, maps, enums, strings, runes, numbers, `bool` and `Any` can be decoded.
// A field can be mapped to another key with `@[json: 'key']` and skipped with `@[skip]`.
// A field with `@[required]` must have a value in `text`.
// A custom `fn (t &T) from_json(any json.Any)` method of struct `T` decodes it instead, `any` is valid during the call.
pub fn decode.<$T>(text string, a mem.Allocator) !T {
	d := make_decoder(text)
	defer {
		d.free()
	}
	push_context {
		context.@allocator = __pick_allocator(a, context.@allocator)
		result := T{}
		d.decode_value(&result)!
		d.check_end()!
		return result
	}
	return error('unreachable')
}

// decode_text decodes `text` into `dst`.
// Values missing in `text` keep their value in `dst`.
fn decode_text(text string, dst &$T) ! {
	d := make_decoder(text)
	defer {
		d.free()
	}
	d.decode_value(dst)!
	d.check_end()!
}

// encode returns `value` encoded as JSON text allocated by `a`.
// Enums are encoded by name.
// NaN and infinite floats are encoded as `null`.
// Struct fields with `@[omitempty]` are left out if they are zero, empty or `nil`.
// A custom `fn (t &T) to_json() string` method of struct `T` encodes it instead, with `context.temp_allocator`.
pub fn encode(value $T, a mem.Allocator) string {
	e := make_encoder(a, false)
	e.encode_value(value)
	return e.text()
}

// encode_pretty returns `value` encoded as JSON text with an indentation of two spaces per level.
pub fn encode_pretty(value $T, a mem.Allocator) string {
	e := make_encoder(a, true)
	e.encode_value(value)
	return e.text()
}

// to_any returns `value` as an `Any` allocated by `a`, freed with `Any.free`.
pub fn to_any(value $T, a mem.Allocator) Any {
	text := encode(value, context.@allocator)
	defer {
		context.@allocator.free(text.str)
	}
	return decode.<Any>(text, a) or { panic('json.to_any: ${err.msg()}'@temp) }
}
