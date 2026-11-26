// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import encoding.toml.ast
$import encoding.toml.input
$import encoding.toml.scanner
$import encoding.toml.parser

$load './any.w'

// Null is the value of `Any` keys that are not found.
pub struct Null {}

// DateTime is an RFC 3339 date-time string.
pub struct DateTime {
	datetime string
}

// str returns the RFC 3339 string representation of the date-time.
pub fn (dt &DateTime) str(a mem.Allocator) string {
	return dt.datetime.clone(a)
}

// Date is an RFC 3339 date-only string.
pub struct Date {
	date string
}

// str returns the RFC 3339 date-only string representation.
pub fn (d &Date) str(a mem.Allocator) string {
	return d.date.clone(a)
}

// Time is an RFC 3339 time-only string.
pub struct Time {
	time string
}

// str returns the RFC 3339 time-only string representation.
pub fn (t &Time) str(a mem.Allocator) string {
	return t.time.clone(a)
}

// Config configures the TOML parser.
// Only one of the fields `text` or `file_path` is allowed to be set at time of configuration.
pub struct Config {
	text           string // TOML text
	file_path      string // '/path/to/file.toml'
	parse_comments bool
}

c_doc_arena_cap :: 16384 // size of the blocks of a document arena

// Doc is a TOML document parsed from a `string` buffer or from a file path.
// The `Any` values found in a document are views of its memory, valid until `free`.
pub struct Doc {
	ast       &ast.Root
	root      Any
	arena     &mem.Arena
	allocator mem.Allocator
}

// decode returns TOML text `toml_txt` decoded into a `T` struct with fields allocated by `a`.
// A custom `fn (t &T) from_toml(any toml.Any)` method of `T` decodes it instead, `any` is valid during the call only.
pub fn decode.<$T>(toml_txt string, a mem.Allocator) !T {
	$if $typeof(T).kind == TypeInfoKind.struct {
		alloc := __pick_allocator(a, context.@allocator)
		push_context {
			context.@allocator = alloc
			doc := parse_text(toml_txt, alloc)!
			defer {
				doc.free()
			}
			typ := T{}
			$if $typeof(T).has_method('from_toml') {
				typ.from_toml(doc.to_any())
			} $else {
				decode_struct(doc.to_any(), &typ)
			}
			return typ
		}
	}
	return error('toml.decode: expected struct, found ${$typeof(T).name}'@error)
}

// set_enum sets enum `dst` to the value `value`.
fn set_enum(dst &$E, value int) {
	*dst = E(value)
}

fn field_key(field_name string, attributes []string) string {
	key := field_name
	for attr in attributes {
		if attr.starts_with('toml:') {
			key = attr.all_after(':', context.temp_allocator).trim_space(context.temp_allocator)
		}
	}
	return key
}

fn clone_datetime(value Any) DateTime {
	return DateTime{
		datetime: value.datetime().datetime.clone()
	}
}

fn clone_date(value Any) Date {
	return Date{
		date: value.date().date.clone()
	}
}

fn clone_time(value Any) Time {
	return Time{
		time: value.time().time.clone()
	}
}

fn decode_struct(doc Any, typ &$T) {
	$for field in $typeof(T).fields {
		if 'skip' !in field.attributes {
			value := doc.value(field_key(field.name, field.attributes))
			// fields without a value keep their default value
			if value.kind != .null {
				$if field.type.kind == TypeInfoKind.enum {
					set_enum(&typ.$(field.name), value.int())
				} $else $if field.type.name == 'string' {
					typ.$(field.name) = value.string()
				} $else $if field.type.name == 'bool' {
					typ.$(field.name) = value.bool()
				} $else $if field.type.name == 'int' {
					typ.$(field.name) = value.int()
				} $else $if field.type.name == 'i64' {
					typ.$(field.name) = value.i64()
				} $else $if field.type.name == 'u64' {
					typ.$(field.name) = value.u64()
				} $else $if field.type.name == 'f32' {
					typ.$(field.name) = value.f32()
				} $else $if field.type.name == 'f64' {
					typ.$(field.name) = value.f64()
				} $else $if field.type.name == $typeof(DateTime).name {
					typ.$(field.name) = clone_datetime(value)
				} $else $if field.type.name == $typeof(Date).name {
					typ.$(field.name) = clone_date(value)
				} $else $if field.type.name == $typeof(Time).name {
					typ.$(field.name) = clone_time(value)
				} $else $if field.type.name == $typeof(Any).name {
					typ.$(field.name) = value.clone(context.@allocator)
				} $else $if field.type.kind == TypeInfoKind.array {
					arr := value.array()
					$if field.type.name == '[]string' {
						typ.$(field.name) = arr.as_strings()
					} $else $if field.type.name == '[]int' {
						for item in arr {
							typ.$(field.name) << item.int()
						}
					} $else $if field.type.name == '[]i64' {
						for item in arr {
							typ.$(field.name) << item.i64()
						}
					} $else $if field.type.name == '[]u64' {
						for item in arr {
							typ.$(field.name) << item.u64()
						}
					} $else $if field.type.name == '[]f32' {
						for item in arr {
							typ.$(field.name) << item.f32()
						}
					} $else $if field.type.name == '[]f64' {
						for item in arr {
							typ.$(field.name) << item.f64()
						}
					} $else $if field.type.name == '[]bool' {
						for item in arr {
							typ.$(field.name) << item.bool()
						}
					} $else $if field.type.name == '[]DateTime' {
						for item in arr {
							typ.$(field.name) << clone_datetime(item)
						}
					} $else $if field.type.name == '[]Date' {
						for item in arr {
							typ.$(field.name) << clone_date(item)
						}
					} $else $if field.type.name == '[]Time' {
						for item in arr {
							typ.$(field.name) << clone_time(item)
						}
					} $else $if field.type.name == '[]Any' {
						for item in arr {
							typ.$(field.name) << item.clone(context.@allocator)
						}
					}
				} $else $if field.type.kind == TypeInfoKind.map {
					mmap := value.as_map()
					$if field.type.name == '#[string]string' {
						typ.$(field.name) = mmap.as_strings()
					} $else $if field.type.name == '#[string]int' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.int()
						}
					} $else $if field.type.name == '#[string]i64' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.i64()
						}
					} $else $if field.type.name == '#[string]u64' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.u64()
						}
					} $else $if field.type.name == '#[string]f32' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.f32()
						}
					} $else $if field.type.name == '#[string]f64' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.f64()
						}
					} $else $if field.type.name == '#[string]bool' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.bool()
						}
					} $else $if field.type.name == '#[string]DateTime' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = clone_datetime(item)
						}
					} $else $if field.type.name == '#[string]Date' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = clone_date(item)
						}
					} $else $if field.type.name == '#[string]Time' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = clone_time(item)
						}
					} $else $if field.type.name == '#[string]Any' {
						for key, item in mmap {
							typ.$(field.name)[key.clone()] = item.clone(context.@allocator)
						}
					}
				} $else $if field.type.kind == TypeInfoKind.struct {
					sub := typ.$(field.name)
					decode_struct(value, &sub)
					typ.$(field.name) = sub
				}
			}
		}
	}
}

// encode returns struct `typ` encoded as TOML text allocated by `a`.
// A custom `fn (t &T) to_toml() string` method of `T` encodes it instead, with `context.temp_allocator`.
pub fn encode(typ $T, a mem.Allocator) string {
	$if $typeof(T).kind == TypeInfoKind.struct {
		alloc := __pick_allocator(a, context.@allocator)
		// intermediate values are allocated by the temporary allocator
		push_context {
			context.@allocator = context.temp_allocator
			$if $typeof(T).has_method('to_toml') {
				return typ.to_toml().clone(alloc)
			} $else {
				mp := encode_struct(typ)
				return mp.to_toml(alloc)
			}
		}
	} $else {
		$error('Currently only type `struct` is supported for `T` to encode as TOML')
	}
	return ''
}

fn encode_struct(typ $T) #[string]Any {
	mp := #[string]Any{}
	$for field in $typeof(T).fields {
		if 'skip' !in field.attributes {
			mp[field_key(field.name, field.attributes).clone()] = any_of(typ.$(field.name))
		}
	}
	return mp
}

// to_any returns `value` as an `Any` allocated by `al`, freed with `Any.free`.
// Structs are encoded as maps, unless they have a `fn (t &T) to_toml() string` method.
pub fn to_any(value $T, al mem.Allocator) Any {
	push_context {
		context.@allocator = __pick_allocator(al, context.@allocator)
		return any_of(value)
	}
	return null
}

fn text_any(kind AnyKind, text string) Any {
	return Any{
		kind:       kind
		text_value: if text.len > 0 { text.clone() } else { '' }
	}
}

// custom_toml_text returns text of the custom `to_toml` method of `value` allocated by `context.temp_allocator`.
fn custom_toml_text(value $T) string {
	push_context {
		context.@allocator = context.temp_allocator
		return value.to_toml()
	}
	return ''
}

fn any_of(value $T) Any {
	$if $typeof(T).kind == TypeInfoKind.enum {
		return Any{
			kind:      .int
			int_value: int(value)
		}
	} $else $if $typeof(T).name == $typeof(Any).name {
		return value.clone(context.@allocator)
	} $else $if $typeof(T).name == $typeof(Date).name {
		return text_any(.date, value.date)
	} $else $if $typeof(T).name == $typeof(Time).name {
		return text_any(.time, value.time)
	} $else $if $typeof(T).name == $typeof(DateTime).name {
		return text_any(.date_time, value.datetime)
	} $else $if $typeof(T).name == $typeof(Null).name {
		return null
	} $else $if $typeof(T).name == 'string' {
		return text_any(.string, value)
	} $else $if $typeof(T).name == 'bool' {
		return Any{
			kind:       .bool
			bool_value: value
		}
	} $else $if $typeof(T).name == 'f32' {
		return Any{
			kind:      .f32
			f32_value: value
		}
	} $else $if $typeof(T).name == 'f64' {
		return Any{
			kind:      .f64
			f64_value: value
		}
	} $else $if $typeof(T).name == 'i64' {
		return Any{
			kind:      .i64
			i64_value: value
		}
	} $else $if $typeof(T).name == 'int' {
		return Any{
			kind:      .int
			int_value: value
		}
	} $else $if $typeof(T).name == 'u64' {
		return Any{
			kind:      .u64
			u64_value: value
		}
	} $else $if $typeof(T).kind == TypeInfoKind.rune {
		sb := strings.new_builder(4, context.temp_allocator)
		sb.write_rune(value)
		return Any{
			kind:       .string
			text_value: sb.clone(context.@allocator)
		}
	} $else $if $typeof(T).kind == TypeInfoKind.pointer {
		return Any{
			kind:       .string
			text_value: '0x${u64(value).hex(context.temp_allocator)}'
		}
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
		$if $typeof(T).has_method('to_toml') {
			return text_any(.string, custom_toml_text(value))
		} $else {
			return Any{
				kind:      .map
				map_value: encode_struct(value)
			}
		}
	} $else $if $typeof(T).kind == TypeInfoKind.array {
		arr := []Any{cap: value.len}
		for item in value {
			arr << any_of(item)
		}
		return Any{
			kind:        .array
			array_value: arr
		}
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		mmap := #[string]Any{}
		for key, val in value {
			mmap['${key}'] = any_of(val)
		}
		return Any{
			kind:      .map
			map_value: mmap
		}
	} $else {
		return Any{
			kind:       .string
			text_value: '${value}'
		}
	}
}

// parse_file returns the TOML document parsed from the file in `path`.
// The document is allocated by `a` and is freed with `Doc.free`.
pub fn parse_file(path string, a mem.Allocator) !Doc {
	return parse_input(input.Config{
		file_path: path
	}, a)
}

// parse_text returns the TOML document parsed from `text`.
// The document is allocated by `a` and is freed with `Doc.free`.
pub fn parse_text(text string, a mem.Allocator) !Doc {
	return parse_input(input.Config{
		text: text
	}, a)
}

fn parse_input(input_config input.Config, a mem.Allocator) !Doc {
	alloc := __pick_allocator(a, context.@allocator)
	// the parser leaves memory it no longer uses, the arena frees it all with the document
	arena := &mem.Arena{
		@allocator: alloc
	}
	*arena = mem.make_arena(cap: c_doc_arena_cap, grow: true, allocator: alloc, label: 'toml-doc')
	push_context {
		context.@allocator = arena.allocator()
		root := parse_root(input_config) or {
			arena.free()
			alloc.free(arena)
			return err
		}
		return Doc{
			ast:       root
			root:      ast_to_any(root.table, context.@allocator)
			arena:     arena
			allocator: alloc
		}
	}
	return error('unreachable')
}

fn parse_root(input_config input.Config) !&ast.Root {
	scanner_config := scanner.Config{
		input: input_config
	}
	parser_config := parser.Config{
		scanner: scanner.new(scanner_config, context.@allocator)!
	}
	p := parser.make(parser_config)
	return p.parse()
}

// free frees all memory of the document.
pub fn (d &Doc) free() {
	if d.arena == nil {
		return
	}
	d.arena.free()
	d.allocator.free(d.arena)
	d.arena = nil
	d.ast = nil
	d.root = null
}

// parse_dotted_key returns the parts of the dotted `key`.
// Parts delimited by `"` or `'` are kept as they are.
pub fn parse_dotted_key(key string, a mem.Allocator) ![]string {
	alloc := __pick_allocator(a, context.@allocator)
	out := []string{@allocator: alloc}
	buf := strings.new_builder(int(key.len), context.temp_allocator)
	in_string := false
	delim := u8(` `)
	for i in 0..int(key.len) {
		ch := key[i]
		if ch == `"` || ch == `'` {
			if !in_string {
				delim = ch
			}
			in_string = !in_string && ch == delim
			if !in_string {
				if buf.len > 0 && buf.str_view() != ' ' {
					out << buf.clone(alloc)
				}
				buf.clear()
				delim = ` `
			}
			continue
		}
		if !in_string && ch == `.` {
			if buf.len > 0 && buf.str_view() != ' ' {
				out << buf.clone(alloc)
			}
			buf.clear()
			continue
		}
		buf.write_u8(ch)
	}
	if buf.len > 0 && buf.str_view() != ' ' {
		out << buf.clone(alloc)
	}
	if in_string {
		return error('parse_dotted_key: could not parse key, missing closing string delimiter `${delim.ascii_str()}`'@error)
	}
	return out
}

// decode returns the document decoded into `defaults`, fields are allocated by `al`.
// Fields without a value in the document keep their value in `defaults`.
pub fn (d &Doc) decode(defaults $T, al mem.Allocator) !T {
	$if $typeof(T).kind == TypeInfoKind.struct {
		return d.root.reflect(defaults, al)
	}
	return error('Doc.decode: expected struct, found ${$typeof(T).name}'@error)
}

// to_any returns a view of the document as an `Any`.
pub fn (d &Doc) to_any() Any {
	return d.root
}

// reflect returns `defaults` with fields set to 1st level keys of the same name, allocated by `al`.
pub fn (d &Doc) reflect(defaults $T, al mem.Allocator) T {
	return d.root.reflect(defaults, al)
}

// value returns a view of the value of `key` in the document, or `null`.
// `key` supports a small query syntax:
// maps can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (d &Doc) value(key string) Any {
	return d.root.value(key)
}

pub null :: Any{} // value of keys that are not found

// value_opt returns a view of the value of `key` in the document, or an error if there is no value for `key`.
pub fn (d &Doc) value_opt(key string) !Any {
	return d.root.value_opt(key)
}

// ast_to_any returns `value` as an `Any` with arrays and maps allocated by `a` and views of the strings of `value`.
fn ast_to_any(value ast.Value, a mem.Allocator) Any {
	alloc := __pick_allocator(a, context.@allocator)
	match value.kind {
		.date {
			return Any{
				kind:       .date
				text_value: value.text
			}
		}
		.time {
			return Any{
				kind:       .time
				text_value: value.text
			}
		}
		.date_time {
			return Any{
				kind:       .date_time
				text_value: value.text
			}
		}
		.quoted {
			return Any{
				kind:       .string
				text_value: value.text
			}
		}
		.number {
			val_text := value.text
			if val_text == 'inf' || val_text == '+inf' || val_text == '-inf' {
				// bits of `strconv.double_plus_infinity` and `strconv.double_minus_infinity`
				return Any{
					kind:      .u64
					u64_value: if val_text.starts_with('-') { u64(0xFFF0000000000000) } else { u64(0x7FF0000000000000) }
				}
			}
			if val_text == 'nan' || val_text == '+nan' || val_text == '-nan' {
				return Any{
					kind:       .string
					text_value: 'nan'
				}
			}
			if !val_text.starts_with('0x') && (val_text.contains('.') || val_text.contains_any('eE')) {
				return Any{
					kind:      .f64
					f64_value: value.f64()
				}
			}
			return Any{
				kind:      .i64
				i64_value: value.i64()
			}
		}
		.bool {
			return Any{
				kind:       .bool
				bool_value: value.text == 'true'
			}
		}
		.table {
			am := #[string]Any{@allocator: alloc}
			for k, v in value.table.values {
				am[k] = ast_to_any(v, alloc)
			}
			return Any{
				kind:      .map
				map_value: am
			}
		}
		.array {
			aa := []Any{cap: value.array.values.len, @allocator: alloc}
			for val in value.array.values {
				aa << ast_to_any(val, alloc)
			}
			return Any{
				kind:        .array
				array_value: aa
			}
		}
		.null {
			return null
		}
	}
	return null
}
