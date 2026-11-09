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

// Doc is a TOML document.
// A document can be parsed from a `string` buffer or from a file path.
pub struct Doc {
	ast &ast.Root
}

// decode returns the TOML text `toml_txt` decoded into a `T` struct.
// A custom `fn (t &T) from_toml(any toml.Any)` method of `T` is used instead of the default decoding.
pub fn decode.<$T>(toml_txt string, a mem.Allocator) !T {
	$if $typeof(T).kind == TypeInfoKind.struct {
		push_context {
			context.@allocator = a
			doc := parse_text(toml_txt)!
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

// set_enum sets the enum `dst` to the value `value`.
fn set_enum(dst &$E, value int) {
	*dst = E(value)
}

fn field_key(field_name string, attributes []string) string {
	key := field_name
	for attr in attributes {
		if attr.starts_with('toml:') {
			key = attr.all_after(':').trim_space()
		}
	}
	return key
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
					typ.$(field.name) = value.datetime()
				} $else $if field.type.name == $typeof(Date).name {
					typ.$(field.name) = value.date()
				} $else $if field.type.name == $typeof(Time).name {
					typ.$(field.name) = value.time()
				} $else $if field.type.name == $typeof(Any).name {
					typ.$(field.name) = value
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
							typ.$(field.name) << item.datetime()
						}
					} $else $if field.type.name == '[]Date' {
						for item in arr {
							typ.$(field.name) << item.date()
						}
					} $else $if field.type.name == '[]Time' {
						for item in arr {
							typ.$(field.name) << item.time()
						}
					} $else $if field.type.name == '[]Any' {
						typ.$(field.name) = arr
					}
				} $else $if field.type.kind == TypeInfoKind.map {
					mmap := value.as_map()
					$if field.type.name == '#[string]string' {
						typ.$(field.name) = mmap.as_strings()
					} $else $if field.type.name == '#[string]int' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.int()
						}
					} $else $if field.type.name == '#[string]i64' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.i64()
						}
					} $else $if field.type.name == '#[string]u64' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.u64()
						}
					} $else $if field.type.name == '#[string]f32' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.f32()
						}
					} $else $if field.type.name == '#[string]f64' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.f64()
						}
					} $else $if field.type.name == '#[string]bool' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.bool()
						}
					} $else $if field.type.name == '#[string]DateTime' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.datetime()
						}
					} $else $if field.type.name == '#[string]Date' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.date()
						}
					} $else $if field.type.name == '#[string]Time' {
						for key, item in mmap {
							typ.$(field.name)[key] = item.time()
						}
					} $else $if field.type.name == '#[string]Any' {
						typ.$(field.name) = mmap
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

// encode returns the struct `typ` encoded as TOML text.
// A custom `fn (t &T) to_toml() string` method of `T` is used instead of the default encoding.
pub fn encode(typ $T, a mem.Allocator) string {
	$if $typeof(T).kind == TypeInfoKind.struct {
		$if $typeof(T).has_method('to_toml') {
			return typ.to_toml().clone(a)
		} $else {
			mp := encode_struct(typ)
			return mp.to_toml(a)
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
			mp[field_key(field.name, field.attributes)] = to_any(typ.$(field.name))
		}
	}
	return mp
}

// to_any returns `value` as an `Any`.
// Structs are encoded as maps, unless they have a `fn (t &T) to_toml() string` method.
pub fn to_any(value $T) Any {
	$if $typeof(T).kind == TypeInfoKind.enum {
		return Any{
			kind:      .int
			int_value: int(value)
		}
	} $else $if $typeof(T).name == $typeof(Any).name {
		return value
	} $else $if $typeof(T).name == $typeof(Date).name {
		return Any{
			kind: .date
			text: value.date
		}
	} $else $if $typeof(T).name == $typeof(Time).name {
		return Any{
			kind: .time
			text: value.time
		}
	} $else $if $typeof(T).name == $typeof(DateTime).name {
		return Any{
			kind: .date_time
			text: value.datetime
		}
	} $else $if $typeof(T).name == $typeof(Null).name {
		return null
	} $else $if $typeof(T).name == 'string' {
		return Any{
			kind: .string
			text: value
		}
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
			kind: .string
			text: sb.clone()
		}
	} $else $if $typeof(T).kind == TypeInfoKind.pointer {
		return Any{
			kind: .string
			text: '0x${u64(value).hex(context.temp_allocator)}'
		}
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
		$if $typeof(T).has_method('to_toml') {
			return Any{
				kind: .string
				text: value.to_toml()
			}
		} $else {
			return Any{
				kind:      .map
				map_value: encode_struct(value)
			}
		}
	} $else $if $typeof(T).kind == TypeInfoKind.array {
		arr := []Any{cap: value.len}
		for item in value {
			arr << to_any(item)
		}
		return Any{
			kind:        .array
			array_value: arr
		}
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		mmap := #[string]Any{}
		for key, val in value {
			mmap['${key}'] = to_any(val)
		}
		return Any{
			kind:      .map
			map_value: mmap
		}
	} $else {
		return Any{
			kind: .string
			text: '${value}'
		}
	}
}

// parse_file returns the TOML document parsed from the file in `path`.
pub fn parse_file(path string, a mem.Allocator) !Doc {
	push_context {
		context.@allocator = a
		return parse_input(input.Config{
			file_path: path
		})
	}
	return error('unreachable')
}

// parse_text returns the TOML document parsed from `text`.
pub fn parse_text(text string, a mem.Allocator) !Doc {
	push_context {
		context.@allocator = a
		return parse_input(input.Config{
			text: text
		})
	}
	return error('unreachable')
}

fn parse_input(input_config input.Config) !Doc {
	scanner_config := scanner.Config{
		input: input_config
	}
	parser_config := parser.Config{
		scanner: scanner.new(scanner_config)!
	}
	p := parser.make(parser_config)
	root := p.parse()!
	return Doc{
		ast: root
	}
}

// parse_dotted_key returns the parts of the dotted `key`.
// Parts delimited by `"` or `'` are kept as they are.
pub fn parse_dotted_key(key string, a mem.Allocator) ![]string {
	out := []string{@allocator: a}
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
					out << buf.clone(a)
				}
				buf.clear()
				delim = ` `
			}
			continue
		}
		if !in_string && ch == `.` {
			if buf.len > 0 && buf.str_view() != ' ' {
				out << buf.clone(a)
			}
			buf.clear()
			continue
		}
		buf.write_u8(ch)
	}
	if buf.len > 0 && buf.str_view() != ' ' {
		out << buf.clone(a)
	}
	if in_string {
		return error('parse_dotted_key: could not parse key, missing closing string delimiter `${delim.ascii_str()}`'@error)
	}
	return out
}

struct ArrayKey {
	key   string
	index int
}

// parse_array_key returns `key` split into a key and an index part.
fn parse_array_key(key string) ArrayKey {
	index := -1
	k := key
	if k.contains('[') {
		index = k.all_after('[', context.temp_allocator).all_before(']', context.temp_allocator).int()
		if k.starts_with('[') {
			k = ''
		} else {
			k = k.all_before('[', context.temp_allocator)
		}
	}
	return ArrayKey{
		key:   k
		index: index
	}
}

// decode returns the document decoded into a `T` struct.
// Fields without a value in the document keep their value in `defaults`.
pub fn (d &Doc) decode(defaults $T) !T {
	$if $typeof(T).kind == TypeInfoKind.struct {
		typ := defaults
		decode_struct(d.to_any(), &typ)
		return typ
	}
	return error('Doc.decode: expected struct, found ${$typeof(T).name}'@error)
}

// to_any returns the document as an `Any`.
pub fn (d &Doc) to_any() Any {
	return ast_to_any(d.ast.table)
}

// reflect returns `defaults` with the fields set to the values of the 1st level TOML keys of the same name.
pub fn (d &Doc) reflect(defaults $T) T {
	return d.to_any().reflect(defaults)
}

// value returns the value of `key` in the document, or `null`.
// `key` supports a small query syntax:
// maps can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (d &Doc) value(key string) Any {
	key_split := parse_dotted_key(key, context.temp_allocator) or { return null }
	return d.value_(d.ast.table, key_split)
}

pub null :: Any{} // value of keys that are not found

// value_opt returns the value of `key` in the document,
// or an error if the key is not valid or there is no value for the key.
pub fn (d &Doc) value_opt(key string) !Any {
	key_split := parse_dotted_key(key, context.temp_allocator) or { return error('invalid dotted key') }
	x := d.value_(d.ast.table, key_split)
	if x.kind == .null {
		return error('no value for key')
	}
	return x
}

// value_ returns the value of `key` in `value`.
fn (d &Doc) value_(value ast.Value, key []string) Any {
	if key.len == 0 {
		return null
	}
	ast_value := ast.Value{}
	array_key := parse_array_key(key[0])
	if array_key.key == '' {
		if value.kind != .array || array_key.index < 0 || array_key.index >= value.array.values.len {
			return null
		}
		ast_value = value.array.values[array_key.index]
	}
	if value.kind == .table {
		if array_key.key !in value.table.values {
			return null
		}
		ast_value = value.table.values[array_key.key]
		if array_key.index > -1 {
			if ast_value.kind != .array || array_key.index >= ast_value.array.values.len {
				return null
			}
			ast_value = ast_value.array.values[array_key.index]
		}
	}
	if key.len <= 1 {
		return ast_to_any(ast_value)
	}
	if ast_value.kind == .table || ast_value.kind == .array {
		rest := []string{cap: key.len - 1, @allocator: context.temp_allocator}
		for i in 1..key.len {
			rest << key[i]
		}
		return d.value_(ast_value, rest)
	}
	return ast_to_any(value)
}

// ast_to_any returns the `ast.Value` `value` as an `Any`.
pub fn ast_to_any(value ast.Value) Any {
	match value.kind {
		.date {
			return Any{
				kind: .date
				text: value.text
			}
		}
		.time {
			return Any{
				kind: .time
				text: value.text
			}
		}
		.date_time {
			return Any{
				kind: .date_time
				text: value.text
			}
		}
		.quoted {
			return Any{
				kind: .string
				text: value.text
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
					kind: .string
					text: 'nan'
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
			am := #[string]Any{}
			for k, v in value.table.values {
				am[k] = ast_to_any(v)
			}
			return Any{
				kind:      .map
				map_value: am
			}
		}
		.array {
			aa := []Any{cap: value.array.values.len}
			for val in value.array.values {
				aa << ast_to_any(val)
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
