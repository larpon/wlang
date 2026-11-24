// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `flag` maps command-line arguments (flags) to the fields of a user provided struct `T`.
// It is a port of V's `flag` module (the `to_struct`/`using`/`to_doc` parts) originally contributed by me.
//
// ```w
// $import flag
//
// struct Config {
//   show_version bool @[short: v]
//   debug_level  int  @[long: debug; short: d]
//   paths        []string @[tail]
// }
//
// m := flag.to_struct.<Config>(arguments(), skip: 1) or { panic(err.msg()) }
// config := m.res
// // m.no_matches contains a list of arguments that did not match any fields
// ```
//
// Field attributes:
// * `@[short: x]` single character alias
// * `@[long: name]` long name override
// * `@[only: x]` exact single (short) or long name
// * `@[tail]` positional argument(s) after last flag
// * `@[repeats]` occurrence count (`-vvv`)
// * `@[ignore]` ignore mapping field
// * `@[xdoc: 'doc string']` field documentation for `to_doc`
// * `@[complete: 'a|b|*.w']` shell completion of the value for `to_completion`, see `complete.parse_arg`
// NOTE: Multi word attribute values must be quoted: `@[xdoc: 'Show this help']`
//
// An enum field (`Mode`, `[]Mode`) takes the name of one of its variants.
//
// NOTE: All parse results (incl. every string put in `T`) are allocated via the config's
// `allocator` (`context.@allocator` per default).
$import mem
$import complete

// FlagData is one identified mapping between an `input` argument and a struct field.
struct FlagData {
	raw        string
	field_name string
	delimiter  string
	name       string
	arg        string
	has_arg    bool
	pos        int
	repeats    int = 1
}

struct FlagContext {
	raw       string // raw arg array entry. E.g.: `--id=val`
	delimiter string // usually `'-'`
	name      string // either struct field name or what is defined in `@[long: <name>]`
	next      string // peek at what is the next flag/arg
	pos       int // position in arg array
}

pub enum ParseMode {
	strict // return errors for unknown or malformed flags per default
	relaxed // relax flag match errors and add them to `no_match` list instead
}

pub enum Style {
	short // Posix short only, allows multiple shorts -def is `-d -e -f` and "sticky" arguments e.g.: `-ofoo` = `-o foo`
	long // GNU style long option *only*. E.g.: `--name` or `--name=value`
	short_long // extends `posix` style shorts with GNU style long options: `--flag` or `--name=value`
	w // W style flags as found in flags for the `wlang` tool. Single flag denote `-` followed by string identifier e.g.: `-verbose`, `-name value`, `-v`, `-n value` or `-d ident=value`
	v_flag_parser // V `flag.FlagParser` style flags as supported by V's `flag.FlagParser`. Long flag denote `--` followed by string identifier e.g.: `--verbose`, `--name value`, `-v` or `-n value`.
	go_flag // GO `flag` module style. Single flag denote `-` followed by string identifier e.g.: `-verbose`, `-name value`, `-v` or `-n value` and both long `--name value` and GNU long `--name=value`
	cmd_exe // `cmd.exe` style flags. Single flag denote `/` followed by lower- or upper-case character
}

// Attr is one `@[x]` / `@[x: y]` attribute read via reflection.
struct Attr {
	name  string
	value string
}

struct StructInfo {
	name   string // name of the struct itself
	attrs  []Attr // collection of `@[x: y]` sat on the struct, read via reflection
	fields []StructField
}

// FieldHints groups the flag parse relevant properties of a struct field.
struct FieldHints {
	is_bool     bool
	is_array    bool
	is_ignore   bool
	is_int_type bool
	has_tail    bool
	short_only  bool
	can_repeat  bool
}

// StructField is a representation of the data collected via reflection on the input `T` struct.
// `match_name` is resolved upon reflection and represents the longest flag name value the user wants
// to be mapped to this field. If users has indicated that they want to match a field as a short/abbrevation flag
// `short` is accounted instead of `match_name`
struct StructField {
	name       string // name of the field on the struct, *not used* for resolving mappings, use `match_name`
	match_name string // match_name is either `name` or the value of `@[long: x]` or `@[only: x]`
	short      string // single char short alias of field, sat via `@[short: x]` or `@[only: x]`
	hints      FieldHints
	attrs      []Attr // collection of `@[x: y]` sat on the field, read via reflection
	type_name  string
	doc        string // documentation string sat via `@[xdoc: x y z]`
	variants   []string // variant names of an enum or enum array field
}

fn (sf &StructField) shortest_match_name() ?string {
	name := sf.short // if `short` is sat it takes precedence over `match_name`
	if name == '' && int(sf.match_name.len) == 1 {
		name = sf.match_name
	}
	if name != '' {
		return name
	}
	return none
}

@[params]
pub struct ParseConfig {
	delimiter string = '-' // delimiter used for flags
	mode      ParseMode = .strict // return errors for unknown or malformed flags per default
	style     Style = .short_long // expected flag style
	stop      string // single, usually '--', string that stops parsing flags/options ('' = no stop)
	skip      u16 // skip this amount in the input argument array, usually `1` for skipping executable or subcmd entry
	allocator mem.Allocator // allocator backing all parse results (`context.@allocator` per default)
}

@[params]
pub struct DocConfig {
	delimiter   string = '-' // delimiter used for flags
	style       Style = .short_long // expected flag style
	name        string // application name
	version     string // application version
	description string // application description
	footer      string // application description footer written after auto-generated flags list/ field descriptions
	layout      DocLayout // documentation layout
	options     DocOptions // documentation options
	fields      #[string]string // doc strings for each field (overwrites @[xdoc: xxx] attributes)
	allocator   mem.Allocator // allocator backing the generated strings (`context.@allocator` per default)
}

// Show selects the parts `to_doc` renders. All parts are rendered per default.
pub struct Show {
	name         bool = true
	version      bool = true
	flags        bool = true
	flag_type    bool = true
	flag_hint    bool = true
	description  bool = true
	flags_header bool = true
	footer       bool = true
}

pub struct DocLayout {
	description_padding int = 28
	description_width   int = 50
	flag_indent         int = 2
}

pub struct DocOptions {
	flag_header string = '\nOptions:'
	compact     bool
	show        Show
}

// max_width returns the total width of the `DocLayout`.
pub fn (dl &DocLayout) max_width() int {
	return dl.flag_indent + dl.description_padding + dl.description_width
}

// Mapped is the result of a `to_struct`/`using` call: the mapped struct value in `res`
// and the flags from `input`, in order of appearance, that could *not* be matched in `no_matches`.
pub struct Mapped.<$T> {
	res        $T
	no_matches []string
}

pub struct FlagMapper.<$T> {
	config      ParseConfig
	input       []string
	si          StructInfo
	handled_pos []int // tracks handled positions in the `input` args array. NOTE: can contain duplicates
	field_flags []FlagData // one identified flag per struct field
	array_flags []FlagData // identified flags of array (`[]T`) fields, in order of appearance
	no_match    []int // indicies of unmatched flags in the `input` array
	allocator   mem.Allocator
}

fn contains_int(a []int, v int) bool {
	for x in a {
		if x == v {
			return true
		}
	}
	return false
}

fn attrs_value(attrs []Attr, name string) ?string {
	for attr in attrs {
		if attr.name == name {
			return attr.value
		}
	}
	return none
}

fn next_arg(flag_ctx FlagContext, input []string) !string {
	if flag_ctx.pos + 1 >= input.len {
		return error('flag `${flag_ctx.raw}` needs an argument'@error)
	}
	return flag_ctx.next
}

fn int_fits(s string, type_name string) bool {
	v := s.i64()
	return match type_name {
		'i8' { v >= -128 && v <= 127 }
		'u8' { v >= 0 && v <= 255 }
		'i16' { v >= -32768 && v <= 32767 }
		'u16' { v >= 0 && v <= 65535 }
		'int', 'i32' { v >= -2147483648 && v <= 2147483647 }
		'u32' { v >= 0 && v <= 4294967295 }
		'u64' { v >= 0 }
		else { true } // `i64` fits any integer literal W can parse
	}
}

fn check_int(raw string, type_name string, flag_raw string, struct_name string, field_name string) ! {
	if !raw.is_int() {
		return error('can not assign non-integer value `${raw}` from flag `${flag_raw}` to `${struct_name}.${field_name}`'@error)
	}
	if !int_fits(raw, type_name) {
		return error('value `${raw}` from flag `${flag_raw}` is out of range for the `${type_name}` field `${struct_name}.${field_name}`'@error)
	}
}

// make_mapper returns a `FlagMapper` for `input` with every internal array backed by the config's allocator.
fn make_mapper(input []string, config ParseConfig) FlagMapper.<$T> {
	alloc :: __pick_allocator(config.allocator, context.@allocator)
	return FlagMapper.<T>{
		config:      config
		input:       input
		allocator:   alloc
		handled_pos: []int{@allocator: alloc}
		field_flags: []FlagData{@allocator: alloc}
		array_flags: []FlagData{@allocator: alloc}
		no_match:    []int{@allocator: alloc}
	}
}

// to_struct returns `T` (in `Mapped.res`) with field values sat to any matching flags in `input`.
// to_struct also returns (in `Mapped.no_matches`) any flags from `input`, in order of appearance,
// that could *not* be matched with any field on `T`.
pub fn to_struct(input []string, config ParseConfig) !Mapped.<$T>
$modify {
	ti :: $typeof(T)
	if ti.kind != .struct {
		$error('flag.to_struct: `T` must be a struct')
		return false
	}
	return true
} {
	fm := make_mapper.<T>(input, config)
	fm.parse()!
	st :: fm.to_struct(T{})!
	return Mapped.<T>{
		res:        st
		no_matches: fm.no_matches()
	}
}

// using returns `defaults` (in `Mapped.res`) with field values overwritten with any matching flags in `input`.
// Any field that could *not* be matched with a flag will have the same value as the
// field(s) passed as `defaults`.
// using also returns (in `Mapped.no_matches`) any flags from `input`, in order of appearance,
// that could *not* be matched with any field on `T`.
pub fn using(defaults $T, input []string, config ParseConfig) !Mapped.<$T>
$modify {
	ti :: $typeof(T)
	if ti.kind != .struct {
		$error('flag.using: `T` must be a struct')
		return false
	}
	return true
} {
	fm := make_mapper.<T>(input, config)
	fm.parse()!
	st :: fm.to_struct(defaults)!
	return Mapped.<T>{
		res:        st
		no_matches: fm.no_matches()
	}
}

// to_doc returns a "usage" style documentation `string` generated from attributes on `T` or via the `dc` argument.
// `of` only selects the type: `flag.to_doc(Config{})`.
pub fn to_doc(of $T, dc DocConfig) !string
$modify {
	ti :: $typeof(T)
	if ti.kind != .struct {
		$error('flag.to_doc: `T` must be a struct')
		return false
	}
	return true
} {
	fm := make_mapper.<T>([]string{}, ParseConfig{
		delimiter: dc.delimiter
		style:     dc.style
		allocator: dc.allocator
	})
	fm.si = fm.get_struct_info()!
	return fm.to_doc(dc)!
}

// no_matches returns any flags from the `input` array, in order of appearance, that could *not* be matched against any fields.
// This method should be called *after* `to_struct()`.
pub fn (fm &FlagMapper.<$T>) no_matches() []string {
	non_matching := []string{@allocator: fm.allocator}
	for i in fm.no_match {
		non_matching << fm.input[i]
	}
	return non_matching
}

fn (fm &FlagMapper.<$T>) field_flag(field_name string) ?FlagData {
	for f in fm.field_flags {
		if f.field_name == field_name {
			return f
		}
	}
	return none
}

fn (fm &FlagMapper.<$T>) has_field_flag(field_name string) bool {
	for f in fm.field_flags {
		if f.field_name == field_name {
			return true
		}
	}
	return false
}

// set_field_flag records `fd` as the identified flag of its field, replacing any previous record.
fn (fm &FlagMapper.<$T>) set_field_flag(fd FlagData) {
	for i, f in fm.field_flags {
		if f.field_name == fd.field_name {
			fm.field_flags[i] = fd
			return
		}
	}
	fm.field_flags << fd
}

fn (fm &FlagMapper.<$T>) query_flag_with_name(name string) ?FlagData {
	for f in fm.field_flags {
		if f.name == name {
			return f
		}
	}
	return none
}

fn (fm &FlagMapper.<$T>) get_struct_info() !StructInfo {
	alloc :: fm.allocator
	struct_fields := []StructField{@allocator: alloc}
	struct_attrs := []Attr{@allocator: alloc}
	struct_name := ''
	used_names := []string{@allocator: alloc}
	sample := T{}
	$if $typeof(T).kind == TypeInfoKind.struct {
		ti :: $typeof(T)
		struct_name = ti.name
		for raw_attr in ti.attributes {
			struct_attrs << parse_attr(raw_attr, alloc)
		}
		$for field in $typeof(T).fields {
			hints := FieldHints{}
			match_name := field.name.replace('_', '-', alloc)
			attrs := []Attr{@allocator: alloc}
			for raw_attr in field.attributes {
				attrs << parse_attr(raw_attr, alloc)
			}
			if long_alias := attrs_value(attrs, 'long') {
				match_name = long_alias.replace('_', '-', alloc)
			}
			short := ''
			if only := attrs_value(attrs, 'only') {
				if int(only.len) == 0 {
					return error('attribute @[only] on ${struct_name}.${match_name} can not be empty, use @[only: x]'@error)
				} else if int(only.len) == 1 {
					hints.short_only = true
					short = only
					if only in used_names {
						return error('attribute @[only: ${only}] on ${struct_name}.${field.name}, "${only}" is already in use'@error)
					}
				} else if int(only.len) > 1 {
					match_name = only
				}
			}
			if short_alias := attrs_value(attrs, 'short') {
				if int(short_alias.len) != 1 {
					return error('attribute @[short: ${short_alias}] on ${struct_name}.${field.name} can only be a single character'@error)
				}
				short = short_alias
				if short in used_names {
					return error('attribute @[short: ${short_alias}] on ${struct_name}.${field.name}, "${short}" is already in use'@error)
				}
				used_names << short
			}
			used_names << match_name

			type_name :: field.type.name
			if type_name == 'int' || type_name == 'i64' || type_name == 'u64' || type_name == 'i32' || type_name == 'u32'
				|| type_name == 'i16' || type_name == 'u16' || type_name == 'i8' || type_name == 'u8' {
				hints.is_int_type = true
			}
			if _ := attrs_value(attrs, 'repeats') {
				hints.can_repeat = true
			}
			if _ := attrs_value(attrs, 'tail') {
				hints.has_tail = true
			}
			if _ := attrs_value(attrs, 'ignore') {
				hints.is_ignore = true
			}
			if type_name == 'bool' {
				hints.is_bool = true
			}
			if field.type.kind == .array {
				hints.is_array = true
			}
			if !hints.is_int_type && hints.can_repeat {
				return error('`@[repeats] can only be used on integer type fields like `int`, `u32` etc.'@error)
			}
			doc := ''
			if docs := attrs_value(attrs, 'xdoc') {
				doc = docs
			}
			variants := []string{@allocator: alloc}
			$if field.type.kind == TypeInfoKind.enum {
				variants = enum_variant_names(sample.$(field.name), alloc)
			} $else $if field.type.kind == TypeInfoKind.array {
				variants = enum_array_variant_names(sample.$(field.name), alloc)
			}
			struct_fields << StructField{
				name:       field.name
				match_name: match_name
				hints:      hints
				short:      short
				attrs:      attrs
				type_name:  type_name
				doc:        doc
				variants:   variants
			}
		}
	} $else {
		tn :: $typeof(T).name
		return error('the type `${tn}` can not be decoded.'@error)
	}
	return StructInfo{
		name:   struct_name
		attrs:  struct_attrs
		fields: struct_fields
	}
}

// parse_attr splits a reflected attribute string ('x' or 'x: y') into an `Attr`.
fn parse_attr(raw string, alloc mem.Allocator) Attr {
	if raw.contains(':') {
		return Attr{
			name:  raw.all_before(':', alloc)
			value: raw.all_after(': ', alloc)
		}
	}
	return Attr{
		name:  raw.clone(alloc)
		value: 'true'
	}
}

// parse parses `T` to an internal data representation.
pub fn (fm &FlagMapper.<$T>) parse() ! {
	config :: fm.config
	style :: config.style
	delimiter := config.delimiter
	args :: fm.input
	alloc :: fm.allocator

	if int(config.skip) > 0 {
		// skip X entries. Could be the "exe", "executable" or "subcmd" - or more if the user wishes
		for i in 0..int(config.skip) {
			fm.handled_pos << i
		}
	}

	// Gather runtime information about T
	fm.si = fm.get_struct_info()!

	// Find the position of the last flag in `input`
	pos_last_flag := -1
	for pos, arg in args {
		if arg.starts_with(delimiter) {
			pos_last_flag = pos
		}
	}

	for pos, arg in args {
		pos_is_handled := contains_int(fm.handled_pos, pos)
		if arg == '' {
			// An empty entry can be the argument of the flag before it
			if !pos_is_handled {
				fm.no_match << pos
			}
			continue
		}

		if !pos_is_handled {
			// Stop parsing as soon as possible if `--` (or user defined) stop option is sat and encountered
			if config.stop != '' && arg == config.stop {
				// record all positions after this as not matching, unless pos is the last entry
				if pos < args.len - 1 {
					for unused_pos in pos + 1..args.len {
						fm.no_match << unused_pos
					}
				}
				break
			}
		}

		// peek next arg
		next :: if pos + 1 < args.len { args[pos + 1] } else { '' }

		// Parse arg entry (potential flag)
		is_flag := false // `flag` starts with `-` (default value) or user defined
		flag_name := ''
		if arg.starts_with(delimiter) {
			is_flag = true
			flag_name = arg.trim_left(delimiter, alloc)
			// Parse GNU (GO `flag`) `--name=value`
			if style == .long || style == .short_long || style == .go_flag {
				flag_name = flag_name.all_before('=', alloc)
			}
		}

		// A flag, find best matching field in struct, if any
		if is_flag {
			// Figure out and validate used delimiter
			used_delimiter := arg.all_before(flag_name, alloc)
			is_long_delimiter :: used_delimiter.count(delimiter) == 2
			is_short_delimiter :: used_delimiter.count(delimiter) == 1
			is_invalid_delimiter :: !is_long_delimiter && !is_short_delimiter
			if is_invalid_delimiter {
				if config.mode == .relaxed {
					fm.no_match << pos
					continue
				}
				return error('invalid delimiter `${used_delimiter}` for flag `${arg}`'@error)
			}
			if is_long_delimiter {
				if style == .w {
					if config.mode == .relaxed {
						fm.no_match << pos
						continue
					}
					return error('long delimiter `${used_delimiter}` encountered in flag `${arg}` in ${style} (W) style parsing mode. Maybe you meant `.v_flag_parser`?'@error)
				}
				if style == .short {
					if config.mode == .relaxed {
						fm.no_match << pos
						continue
					}
					return error('long delimiter `${used_delimiter}` encountered in flag `${arg}` in ${style} (POSIX) style parsing mode'@error)
				}
			}

			if is_short_delimiter {
				if style == .long {
					if config.mode == .relaxed {
						fm.no_match << pos
						continue
					}
					return error('short delimiter `${used_delimiter}` encountered in flag `${arg}` in ${style} (GNU) style parsing mode'@error)
				}
				if style == .short_long && int(flag_name.len) > 1 && flag_name.contains('-') {
					if config.mode == .relaxed {
						fm.no_match << pos
						continue
					}
					return error('long name `${flag_name}` used with short delimiter `${used_delimiter}` in flag `${arg}` in ${style} (POSIX/GNU) style parsing mode'@error)
				}
			}

			if flag_name == '' {
				if config.mode == .relaxed {
					fm.no_match << pos
					continue
				}
				return error('invalid delimiter-only flag `${arg}`'@error)
			}

			flag_ctx := FlagContext{
				raw:       arg
				delimiter: used_delimiter
				name:      flag_name
				next:      next
				pos:       pos
			}

			// Identify and match short clusters first. Example: `-yxz( arg)` = `-y -x -z( arg)`
			if is_short_delimiter && (style == .short || style == .short_long) {
				fm.map_posix_short_cluster(flag_ctx)!
			}

			pos_is_handled = contains_int(fm.handled_pos, pos)
			if pos_is_handled {
				continue
			}

			for field in fm.si.fields {
				if field.hints.is_ignore {
					continue
				}
				// Field already identified, skip
				if fm.has_field_flag(field.name) {
					continue
				}

				if is_short_delimiter {
					if style == .short || style == .short_long {
						if fm.map_posix_short(flag_ctx, field)! {
							continue
						}
					} else if style == .w {
						if fm.map_w(flag_ctx, field)! {
							continue
						}
					} else if style == .v_flag_parser {
						if fm.map_v_flag_parser_short(flag_ctx, field)! {
							continue
						}
					} else if style == .cmd_exe {
						if fm.map_cmd_exe(flag_ctx, field)! {
							continue
						}
					} else if style == .go_flag {
						if fm.map_go_flag_short(flag_ctx, field)! {
							continue
						}
					}
				}

				if is_long_delimiter {
					// Parse GNU `--name=value`
					if style == .long || style == .short_long {
						if fm.map_gnu_long(flag_ctx, field)! {
							continue
						}
					} else if style == .v_flag_parser {
						if fm.map_v_flag_parser_long(flag_ctx, field)! {
							continue
						}
					} else if style == .go_flag {
						if fm.map_go_flag_long(flag_ctx, field)! {
							continue
						}
					}
				}
			}
		}

		// Extract any tail(s) according to config
		if pos >= pos_last_flag + 1 {
			pos_is_handled = contains_int(fm.handled_pos, pos)
			if pos_is_handled {
				continue
			}
			for field in fm.si.fields {
				if field.hints.is_ignore {
					continue
				}
				// Field already mapped, skip
				if fm.has_field_flag(field.name) {
					continue
				}
				if field.hints.has_tail {
					last_handled_pos :: if fm.handled_pos.len > 0 {
						fm.handled_pos[fm.handled_pos.len - 1]
					} else {
						0
					}
					if pos == last_handled_pos + 1 || pos == pos_last_flag + 1 {
						if field.hints.is_array {
							fm.array_flags << FlagData{
								raw:        arg
								field_name: field.name
								arg:        arg
								has_arg:    true
								pos:        pos
							}
						} else {
							fm.set_field_flag(FlagData{
								raw:        arg
								field_name: field.name
								arg:        arg
								has_arg:    true
								pos:        pos
							})
						}
						fm.handled_pos << pos
						continue
					}
				}
			}
		}
		if !contains_int(fm.handled_pos, pos) && !contains_int(fm.no_match, pos) {
			fm.no_match << pos
			if already_flag := fm.query_flag_with_name(arg.trim_left(delimiter, alloc)) {
				already_arg :: if already_flag.has_arg { already_flag.arg } else { '' }
				return error('flag `${arg} ${next}` is already mapped to field `${already_flag.field_name}` via `${already_flag.delimiter}${already_flag.name} ${already_arg}`'@error)
			}
		}
	}
}

// to_doc returns a "usage" style documentation `string` generated from the internal data structures generated via the `parse()` function.
pub fn (fm &FlagMapper.<$T>) to_doc(dc DocConfig) !string {
	alloc :: __pick_allocator(dc.allocator, fm.allocator)
	docs := []string{@allocator: alloc}

	name_and_version := ''
	// resolve name
	if dc.options.show.name {
		app_name := ''
		// struct `name: x` attribute, if defined
		if attr_name := attrs_value(fm.si.attrs, 'name') {
			app_name = attr_name
		}
		// user passed `name` overrides the attribute and default name
		if dc.name != '' {
			app_name = dc.name
		}
		if app_name != '' {
			name_and_version = app_name
		}
	}
	// resolve version
	if dc.options.show.version {
		app_version := ''
		// struct `version` attribute, if defined
		if attr_version := attrs_value(fm.si.attrs, 'version') {
			app_version = attr_version
		}
		// user passed `version` overrides the attribute
		if dc.version != '' {
			app_version = dc.version
		}

		if app_version != '' {
			if name_and_version != '' {
				name_and_version = '${name_and_version} ${app_version}'@(alloc)
			} else {
				name_and_version = app_version
			}
		}
	}

	if name_and_version != '' {
		docs << name_and_version
	}

	// Resolve the description if visible
	if dc.options.show.description {
		description := ''
		// Set the description from any `xdoc` from *struct*
		if attr_desc := attrs_value(fm.si.attrs, 'xdoc') {
			description = attr_desc
		}
		// user passed description overrides the attribute
		if dc.description != '' {
			description = dc.description
		}
		if description != '' {
			docs << keep_at_max(description, dc.layout.max_width(), alloc)
		}
	}

	if dc.options.show.flags {
		fields_docs :: fm.fields_docs(dc)!
		if fields_docs.len > 0 {
			if dc.options.show.flags_header {
				docs << dc.options.flag_header
			}
			for fd in fields_docs {
				docs << fd
			}
		}
	}

	if dc.options.show.footer {
		footer := ''
		// struct `footer` attribute, if defined
		if attr_footer := attrs_value(fm.si.attrs, 'footer') {
			footer = attr_footer
		}
		// user passed `footer` overrides the attribute
		if dc.footer != '' {
			footer = dc.footer
		}
		if footer != '' {
			docs << keep_at_max(footer, dc.layout.max_width(), alloc)
		}
	}

	if name_and_version != '' {
		longest_line := 0
		for doc_line in docs {
			width :: longest_line_width(doc_line)
			if width > longest_line {
				longest_line = width
			}
		}
		docs.insert(1, '-'.repeat(longest_line, alloc))
	}
	return docs.join('\n', alloc)
}

fn longest_line_width(s string) int {
	longest := 0
	cur := 0
	for i := 0; i < int(s.len); i++ {
		if s.str[i] == `\n` {
			if cur > longest {
				longest = cur
			}
			cur = 0
		} else {
			cur = cur + 1
		}
	}
	if cur > longest {
		longest = cur
	}
	return longest
}

// fields_docs returns every line of the combined field documentation.
pub fn (fm &FlagMapper.<$T>) fields_docs(dc DocConfig) ![]string {
	alloc :: __pick_allocator(dc.allocator, fm.allocator)
	short_delimiter :: short_delimiter_of(dc.style, dc.delimiter, alloc)
	long_delimiter :: long_delimiter_of(dc.style, dc.delimiter, alloc)

	pad_desc := if dc.layout.description_padding < 0 { 0 } else { dc.layout.description_padding }
	empty_padding :: ' '.repeat(pad_desc, alloc)
	indent_flags := if dc.layout.flag_indent < 0 { 0 } else { dc.layout.flag_indent }
	indent_flags_padding :: ' '.repeat(indent_flags, alloc)
	desc_max := if dc.layout.description_width < 1 { 1 } else { dc.layout.description_width }
	nl_padding := '\n${empty_padding}'@(alloc)

	docs := []string{@allocator: alloc}
	doc_fields :: dc.fields
	for field in fm.si.fields {
		if field.hints.is_ignore {
			continue
		}
		doc := if field.name in doc_fields { doc_fields[field.name] } else { field.doc }
		short :: field.shortest_match_name() or { '' }
		long := field.match_name

		// -f, --flag <type>
		flag_line := indent_flags_padding
		if short != '' {
			flag_line = '${flag_line}${short_delimiter}${short}'@(alloc)
		}
		if !field.hints.short_only && long != '' {
			if short != '' {
				flag_line = '${flag_line}, '@(alloc)
			}
			flag_line = '${flag_line}${long_delimiter}${long}'@(alloc)
		}
		if dc.options.show.flag_type && field.type_name != 'bool' {
			if !field.hints.can_repeat {
				elem_type_name :: if field.variants.len > 0 {
					field.variants.join('|', alloc)
				} else {
					field.type_name.replace('[]', '', alloc)
				}
				flag_line = '${flag_line} <${elem_type_name}>'@(alloc)
			}
		}
		if dc.options.show.flag_hint {
			if field.hints.is_array {
				flag_line = '${flag_line} (allowed multiple times)'@(alloc)
			}
			if field.hints.can_repeat {
				flag_line = '${flag_line}, ${short_delimiter}${short}${short}${short}... (can repeat)'@(alloc)
			}
		}
		flag_line_diff := int(flag_line.len) - pad_desc
		fitted_doc :: keep_at_max(doc, desc_max, alloc).replace('\n', nl_padding, alloc)
		if flag_line_diff < 0 {
			// This makes sure the description is put on a new line if the flag line is
			// longer than the padding.
			diff := -flag_line_diff
			pad :: ' '.repeat(diff, alloc)
			line := '${flag_line}${pad}${fitted_doc}'@(alloc)
			docs << line.trim_space_right(alloc)
		} else {
			docs << flag_line.trim_space_right(alloc)
			if doc != '' {
				line := '${empty_padding}${fitted_doc}'@(alloc)
				docs << line.trim_space_right(alloc)
			}
		}
		if !dc.options.compact {
			docs << ''
		}
	}
	// Look for custom flag entries starting with delimiter
	for entry, doc in doc_fields {
		if entry.starts_with(dc.delimiter) {
			flag_line_diff :: int(entry.len) - pad_desc + indent_flags
			entry_trim :: entry.trim(' ', alloc)
			fitted_doc :: keep_at_max(doc, desc_max, alloc).replace('\n', nl_padding, alloc)
			if flag_line_diff < 0 {
				// This makes sure the description is put on a new line if the flag line is
				// longer than the padding.
				diff := -flag_line_diff
				pad :: ' '.repeat(diff, alloc)
				line := '${indent_flags_padding}${entry_trim}${pad}${fitted_doc}'@(alloc)
				docs << line.trim_space_right(alloc)
			} else {
				docs << '${indent_flags_padding}${entry_trim}'@(alloc)
				line := '${empty_padding}${fitted_doc}'@(alloc)
				docs << line.trim_space_right(alloc)
			}
			if !dc.options.compact {
				docs << ''
			}
		}
	}
	if docs.len > 0 {
		if !dc.options.compact {
			// In non-compact mode the last item will be an empty line, delete it
			docs.delete(docs.len - 1)
		}
	}
	return docs
}

fn short_delimiter_of(style Style, delimiter string, alloc mem.Allocator) string {
	return match style {
		.short, .short_long, .w, .v_flag_parser, .go_flag, .cmd_exe { delimiter }
		.long { delimiter.repeat(2, alloc) }
	}
}

fn long_delimiter_of(style Style, delimiter string, alloc mem.Allocator) string {
	return match style {
		.short, .w, .go_flag, .cmd_exe { delimiter }
		.long, .v_flag_parser, .short_long { delimiter.repeat(2, alloc) }
	}
}

// keep_at_max returns `str` that is kept at a line width of `max` characters.
// User provided newlines is ignored in case the `str` has to be corrected to
// fit the provided `max` width value. Lines longer than `max` are not dealt with.
fn keep_at_max(str string, max int, alloc mem.Allocator) string {
	safe_max := if max <= 0 { 1 } else { max }
	if int(str.len) <= safe_max || str.count(' ') == 0 {
		return str
	}
	fitted := ''
	width := 0
	last_possible_break := str.index(' ') or { 0 }
	never_touched := true
	s := str.trim_space(alloc)
	for i := 0; i < int(s.len); i++ {
		c :: s.str[i]
		width = width + 1
		if c == ` ` {
			last_possible_break = i
		} else if c == `\n` {
			width = 0
		}
		if width == safe_max {
			never_touched = false
			head :: s.substr(0, last_possible_break, alloc)
			// At this point we are refitting the doc string so user provided newlines can not be kept
			// ... at least not without a tremendous increase in code complexity, that highly likely
			// will not suit all use-cases anyway.
			rest :: s.substr(last_possible_break, int(s.len), alloc).replace('\n', ' ', alloc).trim(' ', alloc)
			rest_fitted :: keep_at_max(rest, safe_max, alloc).trim(' ', alloc)
			fitted = '${head}\n${rest_fitted}'@(alloc)
		} else if width > safe_max {
			break
		}
	}
	if never_touched {
		return str
	}
	return fitted
}

// to_struct returns `defaults` as a `T` instance that has the parsed flags from `input` mapped to the fields of struct `T`.
pub fn (fm &FlagMapper.<$T>) to_struct(defaults T) !T {
	// Generate T result
	result := defaults
	the_default := defaults
	struct_name :: fm.si.name
	alloc :: fm.allocator
	$if $typeof(T).kind == TypeInfoKind.struct {
		$for field in $typeof(T).fields {
			if f := fm.field_flag(field.name) {
				a_or_r := if f.has_arg { f.arg } else { '${f.repeats}'@(alloc) }
				$if field.type.name == 'int' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.int()
				} $else $if field.type.name == 'i64' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.i64()
				} $else $if field.type.name == 'u64' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.u64()
				} $else $if field.type.name == 'i32' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.i32()
				} $else $if field.type.name == 'u32' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.u32()
				} $else $if field.type.name == 'i16' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.i16()
				} $else $if field.type.name == 'u16' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.u16()
				} $else $if field.type.name == 'i8' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.i8()
				} $else $if field.type.name == 'u8' {
					check_int(a_or_r, field.type.name, f.raw, struct_name, field.name)!
					result.$(field.name) = a_or_r.u8()
				} $else $if field.type.name == 'f32' {
					if !f.has_arg {
						return error('failed appending ${f.raw} to ${field.name}'@error)
					}
					result.$(field.name) = f.arg.f32()
				} $else $if field.type.name == 'f64' {
					if !f.has_arg {
						return error('failed appending ${f.raw} to ${field.name}'@error)
					}
					result.$(field.name) = f.arg.f64()
				} $else $if field.type.name == 'bool' {
					if f.has_arg {
						return error('can not assign `${f.arg}` to bool field `${field.name}`'@error)
					}
					result.$(field.name) = !the_default.$(field.name)
				} $else $if field.type.name == 'string' {
					if !f.has_arg {
						return error('failed appending ${f.raw} to ${field.name}'@error)
					}
					result.$(field.name) = f.arg
				} $else $if field.type.kind == TypeInfoKind.enum {
					if !f.has_arg {
						return error('flag `${f.raw}` needs an argument'@error)
					}
					result.$(field.name) = enum_from_name(f.arg, result.$(field.name), f.raw)!
				} $else {
					return error('field type: ${field.type.name} for ${field.name} is not supported'@error)
				}
			}
			for af in fm.array_flags {
				if af.field_name == field.name {
					if !af.has_arg {
						return error('failed appending ${af.raw} to ${field.name}'@error)
					}
					$if field.type.name == '[]string' {
						result.$(field.name) << af.arg
					} $else $if field.type.name == '[]int' {
						result.$(field.name) << af.arg.int()
					} $else $if field.type.name == '[]i64' {
						result.$(field.name) << af.arg.i64()
					} $else $if field.type.name == '[]u64' {
						result.$(field.name) << af.arg.u64()
					} $else $if field.type.name == '[]i32' {
						result.$(field.name) << af.arg.i32()
					} $else $if field.type.name == '[]u32' {
						result.$(field.name) << af.arg.u32()
					} $else $if field.type.name == '[]i16' {
						result.$(field.name) << af.arg.i16()
					} $else $if field.type.name == '[]u16' {
						result.$(field.name) << af.arg.u16()
					} $else $if field.type.name == '[]i8' {
						result.$(field.name) << af.arg.i8()
					} $else $if field.type.name == '[]u8' {
						result.$(field.name) << af.arg.u8()
					} $else $if field.type.name == '[]f32' {
						result.$(field.name) << af.arg.f32()
					} $else $if field.type.name == '[]f64' {
						result.$(field.name) << af.arg.f64()
					} $else $if field.type.kind == TypeInfoKind.array {
						append_enum_from_name(&result.$(field.name), af.arg, af.raw, field.name)!
					} $else {
						return error('field type: ${field.type.name} for multi value ${field.name} is not supported'@error)
					}
				}
			}
		}
	} $else {
		tn :: $typeof(T).name
		return error('the type `${tn}` can not be decoded.'@error)
	}
	return result
}

fn (fm &FlagMapper.<$T>) map_w(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter
	alloc :: fm.allocator

	if field.hints.is_bool {
		if flag_name == field.match_name || flag_name == field.short {
			arg := if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
			if arg != '' {
				return error('flag `${flag_raw}` can not be assigned to bool field "${field.name}"'@error)
			}
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
	}

	if flag_name == field.match_name || flag_name == field.short {
		arg :: next_arg(flag_ctx, fm.input)!
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // arg
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_v_flag_parser_short(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter

	if int(flag_name.len) != 1 {
		return error('`${flag_raw}` is not supported in V `flag.FlagParser` (short) style parsing mode. Only single character flag names are supported. Use `-f value` instead'@error)
	}

	if flag_raw.contains('=') {
		return error('`=` in flag `${flag_raw}` is not supported in V `flag.FlagParser` (short) style parsing mode. Use `-f value` instead'@error)
	}

	if field.hints.is_bool {
		if flag_name == field.match_name || flag_name == field.short {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
	}

	if flag_name == field.match_name || flag_name == field.short {
		arg :: next_arg(flag_ctx, fm.input)!
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // arg
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_v_flag_parser_long(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter

	if flag_raw.contains('=') {
		return error('`=` in flag `${flag_raw}` is not supported in V `flag.FlagParser` (long) style parsing mode. Use `--flag value` instead'@error)
	}

	if field.hints.is_bool {
		if flag_name == field.match_name {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
	}

	if flag_name == field.match_name || flag_name == field.short {
		arg :: next_arg(flag_ctx, fm.input)!
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // arg
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_go_flag_short(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter
	alloc :: fm.allocator

	if field.hints.is_bool {
		if flag_name == field.match_name {
			arg := if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
			if arg != '' {
				return error('flag `${flag_raw}` can not be assigned to bool field "${field.name}"'@error)
			}
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
	}

	if flag_name == field.match_name || flag_name == field.short {
		arg :: next_arg(flag_ctx, fm.input)!
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // arg
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_go_flag_long(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter
	alloc :: fm.allocator

	if flag_name == field.match_name {
		if field.hints.is_bool {
			arg := if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
			if arg != '' {
				return error('flag `${flag_raw}` can not be assigned to bool field "${field.name}"'@error)
			}
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}

		if !flag_raw.contains('=') {
			if field.hints.is_int_type && field.hints.can_repeat {
				return error('field `${field.name}` has @[repeats], only POSIX short style allows repeating'@error)
			}
			return error('long delimiter `${used_delimiter}` flag `${flag_raw}` mapping to `${field.name}` in ${fm.config.style} style parsing mode, expects GO (GNU) style assignment. E.g.: --name=value'@error)
		}

		arg :: if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos // NOTE: arg is part of the flag in GO (GNU) long style args
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_gnu_long(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter
	alloc :: fm.allocator

	if flag_name == field.match_name {
		if field.hints.is_bool {
			arg := if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
			if arg != '' {
				return error('flag `${flag_raw}` can not be assigned to bool field "${field.name}"'@error)
			}
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		} else if (fm.config.style == .long || fm.config.style == .short_long) && !flag_raw.contains('=') {
			if field.hints.is_int_type && field.hints.can_repeat {
				return error('field `${field.name}` has @[repeats], only POSIX short style allows repeating'@error)
			}
			return error('long delimiter `${used_delimiter}` flag `${flag_raw}` mapping to `${field.name}` in ${fm.config.style} style parsing mode, expects GNU style assignment. E.g.: --name=value'@error)
		}

		arg :: if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos // NOTE: arg is part of the flag in GNU long style args
		return true
	}
	return false
}

// map_posix_short_cluster looks for multiple combined short flags and optional
// tail arguments e.g. `-yxz( a)` = `-y -x -z( a)` and maps them to the respective struct fields.
// map_posix_short_cluster adds data of the match in the internal structures for further processing if applicable.
fn (fm &FlagMapper.<$T>) map_posix_short_cluster(flag_ctx FlagContext) ! {
	flag_name := flag_ctx.name
	if int(flag_name.len) <= 1 {
		return
	}
	// Do not handle multiple `-vv`, `map_posix_short` does that
	if flag_name.str[0] == flag_name.str[1] {
		return
	}
	alloc :: fm.allocator

	n :: int(flag_name.len)
	// per split char, the index of the matching field in `fm.si.fields` (stops at the first unmatched char)
	matched := []int{@allocator: alloc}
	for i := 0; i < n; i++ {
		mflag :: flag_name.substr(i, i + 1, alloc)
		found := -1
		for fi, field in fm.si.fields {
			if smatch_name := field.shortest_match_name() {
				if mflag == smatch_name {
					found = fi
				}
			}
		}
		if found == -1 {
			break
		}
		matched << found
	}

	if matched.len == 0 {
		return
	}

	// Iterate the split chars in order of appearance
	for i := 0; i < matched.len; i++ {
		field :: fm.si.fields[matched[i]]
		mflag :: flag_name.substr(i, i + 1, alloc)
		if field.hints.is_bool {
			fm.set_field_flag(FlagData{
				raw:        flag_ctx.raw
				field_name: field.name
				delimiter:  flag_ctx.delimiter
				name:       mflag
				pos:        flag_ctx.pos
			})
			fm.handled_pos << flag_ctx.pos
		} else {
			arg := flag_name.substr(i + 1, n, alloc)
			next_is_used := false
			if arg == '' {
				arg = flag_ctx.next
				if arg != '' {
					next_is_used = true
				}
			}
			if field.hints.is_array {
				fm.array_flags << FlagData{
					raw:        flag_ctx.raw
					field_name: field.name
					delimiter:  flag_ctx.delimiter
					name:       mflag
					arg:        arg
					has_arg:    true
					pos:        flag_ctx.pos
				}
			} else {
				fm.set_field_flag(FlagData{
					raw:        flag_ctx.raw
					field_name: field.name
					delimiter:  flag_ctx.delimiter
					name:       mflag
					arg:        arg
					has_arg:    true
					pos:        flag_ctx.pos
				})
			}
			fm.handled_pos << flag_ctx.pos
			if next_is_used {
				fm.handled_pos << (flag_ctx.pos + 1) // next
			}
			break
		}
	}
}

// map_posix_short returns `true` if the POSIX (short) style flag in `flag_ctx` can be mapped to `field`.
// map_posix_short adds data of the match in the internal structures for further processing if applicable
// map_posix_short handles, amoung other things the mapping of repeatable short flags. E.g.: `-vvv vvv`
fn (fm &FlagMapper.<$T>) map_posix_short(flag_ctx FlagContext, field StructField) !bool {
	flag_raw := flag_ctx.raw
	flag_name := flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter := flag_ctx.delimiter
	next := flag_ctx.next
	alloc :: fm.allocator

	first_letter := flag_name.substr(0, 1, alloc)
	next_first_letter := if int(next.len) > 0 { next.substr(0, 1, alloc) } else { '' }
	count_of_first_letter_repeats :: flag_name.count(first_letter)
	count_of_next_first_letter_repeats := next.count(next_first_letter)

	if field.hints.is_bool {
		if flag_name == field.match_name {
			arg := if flag_raw.contains('=') { flag_raw.all_after('=', alloc) } else { '' }
			if arg != '' {
				return error('flag `${flag_raw}` can not be assigned to bool field "${field.name}"'@error)
			}
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}

		if field.short == flag_name {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
	}

	if first_letter == field.short {
		// `-vvvvv`, `-vv vvv` or `-v vvvv`
		if field.hints.can_repeat {
			do_continue := false
			if count_of_first_letter_repeats == int(flag_name.len) {
				fm.set_field_flag(FlagData{
					raw:        flag_raw
					field_name: field.name
					delimiter:  used_delimiter
					name:       flag_name
					pos:        pos
					repeats:    count_of_first_letter_repeats
				})
				fm.handled_pos << pos
				do_continue = true

				if next_first_letter == first_letter && count_of_next_first_letter_repeats == int(next.len) {
					fm.set_field_flag(FlagData{
						raw:        flag_raw
						field_name: field.name
						delimiter:  used_delimiter
						name:       flag_name
						pos:        pos
						repeats:    count_of_next_first_letter_repeats + count_of_first_letter_repeats
					})
					fm.handled_pos << pos
					fm.handled_pos << (pos + 1) // next
					do_continue = true
				}
				if do_continue {
					return true
				}
			}
		} else if field.hints.is_array {
			split := flag_name.trim_string_left(field.short, alloc)
			next_is_handled := true
			arg := next
			arg_name := flag_name
			if split != '' {
				arg = split
				arg_name = flag_name.trim_string_right(split, alloc)
				next_is_handled = false
			}

			if arg == '' {
				return error('flag "${flag_raw}" expects an argument'@error)
			}
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       arg_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
			fm.handled_pos << pos
			if next_is_handled {
				fm.handled_pos << (pos + 1) // next
			}
			return true
		} else if !flag_ctx.next.starts_with(used_delimiter) {
			if field.short == flag_name {
				arg := next_arg(flag_ctx, fm.input)!
				fm.set_field_flag(FlagData{
					raw:        flag_raw
					field_name: field.name
					delimiter:  used_delimiter
					name:       flag_name
					arg:        arg
					has_arg:    true
					pos:        pos
				})
				fm.handled_pos << pos
				fm.handled_pos << (pos + 1) // next
				return true
			}
		}
	}
	if (fm.config.style == .short || field.hints.short_only) && first_letter == field.short {
		split := flag_name.trim_string_left(field.short, alloc)
		next_is_handled := true
		arg := next
		arg_name := flag_name
		if split != '' {
			arg = split
			arg_name = flag_name.trim_string_right(split, alloc)
			next_is_handled = false
		}

		if arg == '' {
			return error('flag "${flag_raw}" expects an argument'@error)
		}
		fm.set_field_flag(FlagData{
			raw:        flag_raw
			field_name: field.name
			delimiter:  used_delimiter
			name:       arg_name
			arg:        arg
			has_arg:    true
			pos:        pos
			repeats:    count_of_first_letter_repeats
		})
		fm.handled_pos << pos
		if next_is_handled {
			fm.handled_pos << (pos + 1) // next
		}
		return true
	} else if flag_name == field.match_name && !(field.hints.short_only && flag_name == field.short) {
		if next == '' {
			return error('flag "${flag_raw}" expects an argument'@error)
		}
		fm.set_field_flag(FlagData{
			raw:        flag_raw
			field_name: field.name
			delimiter:  used_delimiter
			name:       flag_name
			arg:        next
			has_arg:    true
			pos:        pos
			repeats:    count_of_first_letter_repeats
		})
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // next
		return true
	}
	return false
}

fn (fm &FlagMapper.<$T>) map_cmd_exe(flag_ctx FlagContext, field StructField) !bool {
	flag_raw :: flag_ctx.raw
	flag_name :: flag_ctx.name
	pos :: flag_ctx.pos
	used_delimiter :: flag_ctx.delimiter

	if flag_name == field.match_name {
		if field.hints.is_bool {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				pos:        pos
			})
			fm.handled_pos << pos
			return true
		}
		// Not sure original CMD.EXE flags supported multiple flags with same name??
		arg := next_arg(flag_ctx, fm.input)!
		if field.hints.is_array {
			fm.array_flags << FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			}
		} else {
			fm.set_field_flag(FlagData{
				raw:        flag_raw
				field_name: field.name
				delimiter:  used_delimiter
				name:       flag_name
				arg:        arg
				has_arg:    true
				pos:        pos
			})
		}
		fm.handled_pos << pos
		fm.handled_pos << (pos + 1) // arg
		return true
	}
	// Not aware of CMD.EXE flags longer than one (ASCII??) character
	if shortest_match_name := field.shortest_match_name() {
		if flag_name == shortest_match_name {
			if field.hints.is_bool {
				fm.set_field_flag(FlagData{
					raw:        flag_raw
					field_name: field.name
					delimiter:  used_delimiter
					name:       flag_name
					pos:        pos
				})
				fm.handled_pos << pos
				return true
			}

			// Not sure original CMD.EXE flags supported multiple flags with same name??
			arg :: next_arg(flag_ctx, fm.input)!
			if field.hints.is_array {
				fm.array_flags << FlagData{
					raw:        flag_raw
					field_name: field.name
					delimiter:  used_delimiter
					name:       flag_name
					arg:        arg
					has_arg:    true
					pos:        pos
				}
			} else {
				fm.set_field_flag(FlagData{
					raw:        flag_raw
					field_name: field.name
					delimiter:  used_delimiter
					name:       flag_name
					arg:        arg
					has_arg:    true
					pos:        pos
				})
			}
			fm.handled_pos << pos
			fm.handled_pos << (pos + 1) // arg
			return true
		}
	}
	return false
}

fn enum_variant_names(of $T, alloc mem.Allocator) []string {
	names := []string{@allocator: alloc}
	$for variant in $typeof(T).variants {
		names << variant.name
	}
	return names
}

fn enum_array_variant_names(of []$E, alloc mem.Allocator) []string {
	$if $typeof(E).kind == TypeInfoKind.enum {
		return enum_variant_names(E(0), alloc)
	} $else {
		return []string{@allocator: alloc}
	}
}

fn enum_from_name(name string, of $T, flag_raw string) !$T {
	$for variant in $typeof(T).variants {
		if name == variant.name {
			return T(variant.value)
		}
	}
	names :: enum_variant_names(of, context.temp_allocator).join('`, `', context.temp_allocator)
	return error('value `${name}` from flag `${flag_raw}` is not any of `${names}`'@error)
}

fn append_enum_from_name(dst &[]$E, name string, flag_raw string, field_name string) ! {
	$if $typeof(E).kind == TypeInfoKind.enum {
		dst << enum_from_name(name, E(0), flag_raw)!
	} $else {
		type_name :: $typeof(E).name
		return error('field type: []${type_name} for multi value ${field_name} is not supported'@error)
	}
}

@[params]
pub struct CompletionConfig {
	delimiter string = '-' // flag delimiter
	style     Style = .short_long
	name      string // command name, `@[name: x]` of `T` if empty
	lookups   #[string]complete.LookupFn
	allocator mem.Allocator // allocator backing the command, `context.@allocator` if not set
}

// to_completion returns `complete.Command` of flags of `T` for shell completion via `complete.Command.complete`.
pub fn to_completion(of $T, cc CompletionConfig) !complete.Command
$modify {
	ti :: $typeof(T)
	if ti.kind != .struct {
		$error('flag.to_completion: `T` must be a struct')
		return false
	}
	return true
} {
	fm := make_mapper.<T>([]string{}, ParseConfig{
		delimiter: cc.delimiter
		style:     cc.style
		allocator: cc.allocator
	})
	fm.si = fm.get_struct_info()!
	return fm.to_completion(cc)
}

// to_completion returns `complete.Command` of flags of struct fields.
pub fn (fm &FlagMapper.<$T>) to_completion(cc CompletionConfig) complete.Command {
	alloc :: __pick_allocator(cc.allocator, fm.allocator)
	short_delimiter :: short_delimiter_of(cc.style, cc.delimiter, alloc)
	long_delimiter :: long_delimiter_of(cc.style, cc.delimiter, alloc)
	cmd := complete.Command{
		name:  if cc.name != '' { cc.name } else { attrs_value(fm.si.attrs, 'name') or { '' } }
		help:  attrs_value(fm.si.attrs, 'xdoc') or { '' }
		flags: []complete.Flag{@allocator: alloc}
	}
	for field in fm.si.fields {
		if field.hints.is_ignore {
			continue
		}
		arg := complete.Arg{
			words: field.variants
		}
		if spec := attrs_value(field.attrs, 'complete') {
			arg = complete.parse_arg(spec, alloc)
		}
		if field.name in cc.lookups {
			arg.lookup = cc.lookups[field.name]
		}
		if field.hints.has_tail {
			cmd.args = arg
			continue
		}
		short :: field.shortest_match_name() or { '' }
		short_name := if short != '' { '${short_delimiter}${short}'@(alloc) } else { '' }
		name := short_name
		if !field.hints.short_only && field.match_name != short {
			name = '${long_delimiter}${field.match_name}'@(alloc)
		} else {
			short_name = ''
		}
		cmd.flags << complete.Flag{
			name:    name
			short:   short_name
			help:    field.doc
			has_arg: !field.hints.is_bool && !field.hints.can_repeat
			arg:     arg
		}
	}
	return cmd
}
