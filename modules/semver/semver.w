// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Parts ported from V's module see modules/semver/LICENSE.md

$import mem

$load './range.w'

c_max_number :: u32(0xFFFFFFFF)

// Version represents a semantic version data structure, see https://semver.org.
pub struct Version {
	major      u32
	minor      u32
	patch      u32
	prerelease string // dot separated identifiers after `-` if any
	metadata   string // dot separated identifiers after `+` if any
	allocator  mem.Allocator // allocates `prerelease` and `metadata`
}

pub enum Increment {
	major
	minor
	patch
}

// version returns the `Version` `major`.`minor`.`patch`.
pub fn version(major u32, minor u32, patch u32) Version {
	return Version{
		major: major
		minor: minor
		patch: patch
	}
}

// parse parses `input` as a semantic version, like `1.2.3`, `1.2.3-rc.1` or `1.2.3+build.5`.
// `prerelease` and `metadata` of the `Version` are allocated via `a`, see `Version.free`.
pub fn parse(input string, a mem.Allocator) !Version {
	v := read_version(input)!
	return v.clone(a)
}

// is_valid returns `true` if `input` is a semantic version, see `parse`.
pub fn is_valid(input string) bool {
	read_version(input) or { return false }
	return true
}

// coerce returns the first detected version in `input`. If something is missing in the version,
// like a missing minor and/or patch number - they are sat to `0`.
// Any text before the first digit in `input` is skipped. Numbers are allowed to have leading zeros.
// Valid prerelease and/or metadata after a number are kept - everything else is ignored.
// Examples:
// * `openjdk 21.0.1 2023-10-17` -> `21.0.1`
// * `1.8.0_392` -> `1.8.0`
// * `34.0.0-rc1` -> `34.0.0-rc1`
pub fn coerce(input string, a mem.Allocator) !Version {
	c := make_cursor(input, 'version')
	for c.pos < int(input.len) && !c.peek().is_digit() {
		c.pos++
	}
	if c.pos == int(input.len) {
		return error('semver: no version in `${input}`'@error)
	}
	numbers := [3]u32{}
	for i in 0..3 {
		numbers[i] = c.read_number(true)!
		if i == 2 || c.peek() != `.` || !c.peek_at(1).is_digit() {
			break
		}
		c.pos++
	}
	v := version(numbers[0], numbers[1], numbers[2])
	if c.peek() == `-` {
		c.pos++
		v.prerelease = c.read_identifiers(true) or { return v.clone(a) }
	}
	if c.peek() == `+` {
		c.pos++
		v.metadata = c.read_identifiers(false) or { '' }
	}
	return v.clone(a)
}

// clone returns a clone of `v` with `prerelease` and `metadata` allocated via `a`.
pub fn (v &Version) clone(a mem.Allocator) Version {
	alloc :: __pick_allocator(a, context.@allocator)
	return Version{
		major:      v.major
		minor:      v.minor
		patch:      v.patch
		prerelease: clone_if_not_empty(v.prerelease, alloc)
		metadata:   clone_if_not_empty(v.metadata, alloc)
		allocator:  alloc
	}
}

// free frees `prerelease` and `metadata` of a `Version` returned by `parse`, `coerce` or `clone`.
pub fn (v &Version) free() {
	if v.prerelease.len > 0 {
		v.allocator.free(v.prerelease.str)
	}
	if v.metadata.len > 0 {
		v.allocator.free(v.metadata.str)
	}
	v.prerelease = ''
	v.metadata = ''
}

// str returns `v` as text. For example: `1.2.3-rc.1+build.5`.
pub fn (v &Version) str(a mem.Allocator) string {
	core :: '${v.major}.${v.minor}.${v.patch}'@temp
	if v.prerelease.len > 0 && v.metadata.len > 0 {
		return '${core}-${v.prerelease}+${v.metadata}'@(a)
	}
	if v.prerelease.len > 0 {
		return '${core}-${v.prerelease}'@(a)
	}
	if v.metadata.len > 0 {
		return '${core}+${v.metadata}'@(a)
	}
	return core.clone(a)
}

// increment returns `v` with its `kind` number incremented by 1 and any *lower* numbers set to `0`.
// NOTE: prerelease versions are "released" instead of zeroing lower numbers.
// This means `1.2.0-rc.1` "increments" to `1.2.0` with `kind == .minor`.
// The `Version` returned from increment never have prerelease and/or metadata sat
pub fn (v &Version) increment(kind Increment) !Version {
	is_prerelease :: v.prerelease.len > 0
	if kind == .major {
		if is_prerelease && v.minor == 0 && v.patch == 0 {
			return version(v.major, 0, 0)
		}
		return version(next_number(v.major)!, 0, 0)
	}
	if kind == .minor {
		if is_prerelease && v.patch == 0 {
			return version(v.major, v.minor, 0)
		}
		return version(v.major, next_number(v.minor)!, 0)
	}
	if is_prerelease {
		return version(v.major, v.minor, v.patch)
	}
	return version(v.major, v.minor, next_number(v.patch)!)
}

// satisfies returns `true` if `v` is in `range`, see `parse_range`.
pub fn (v &Version) satisfies(range string, a mem.Allocator) !bool {
	r := parse_range(range, a)!
	defer {
		r.free()
	}
	return r.satisfies(v)
}

// compare returns `-1` if `a` has lower precedence than `b`, `1` if higher and `0` if equal.
// Precedence follows semantic versioning 2.0.0, which means a prerelease is lower than its release and `metadata` is ignored.
pub fn compare(a &Version, b &Version) int {
	if a.major != b.major {
		return if a.major < b.major { -1 } else { 1 }
	}
	if a.minor != b.minor {
		return if a.minor < b.minor { -1 } else { 1 }
	}
	if a.patch != b.patch {
		return if a.patch < b.patch { -1 } else { 1 }
	}
	return compare_prerelease(a.prerelease, b.prerelease)
}

// == returns `true` if `v1` and `v2` have equal precedence, see `compare`.
pub fn (v1 &Version) == (v2 &Version) bool {
	return compare(v1, v2) == 0
}

// != returns `true` if `v1` and `v2` have different precedence, see `compare`.
pub fn (v1 &Version) != (v2 &Version) bool {
	return compare(v1, v2) != 0
}

// < returns `true` if `v1` has lower precedence than `v2`, see `compare`.
pub fn (v1 &Version) < (v2 &Version) bool {
	return compare(v1, v2) < 0
}

// > returns `true` if `v1` has higher precedence than `v2`, see `compare`.
pub fn (v1 &Version) > (v2 &Version) bool {
	return compare(v1, v2) > 0
}

// <= returns `true` if `v1` has lower or equal precedence to `v2`, see `compare`.
pub fn (v1 &Version) <= (v2 &Version) bool {
	return compare(v1, v2) <= 0
}

// >= returns `true` if `v1` has higher or equal precedence to `v2`, see `compare`.
pub fn (v1 &Version) >= (v2 &Version) bool {
	return compare(v1, v2) >= 0
}

fn compare_prerelease(a string, b string) int {
	if a.len == 0 || b.len == 0 {
		// version *without* prerelease is considered as "higher" than the same version *with* prerelease
		return if a.len == b.len { 0 } else if a.len == 0 { 1 } else { -1 }
	}
	i := 0
	j := 0
	for {
		a_end :: identifier_end(a, i)
		b_end :: identifier_end(b, j)
		order :: compare_identifier(view(a, i, a_end), view(b, j, b_end))
		if order != 0 {
			return order
		}
		i = a_end + 1
		j = b_end + 1
		if i > int(a.len) || j > int(b.len) {
			// version with more identifiers is higher
			return if i > int(a.len) && j > int(b.len) { 0 } else if i > int(a.len) { -1 } else { 1 }
		}
	}
	return 0
}

fn identifier_end(s string, start int) int {
	end := start
	for end < int(s.len) && s[end] != `.` {
		end++
	}
	return end
}

// compare_identifier compares numeric identifiers by value and others by ASCII order, numeric ones are lower.
fn compare_identifier(a string, b string) int {
	a_is_numeric :: is_numeric(a)
	b_is_numeric :: is_numeric(b)
	if a_is_numeric && b_is_numeric && a.len != b.len {
		// numeric identifiers have no leading zeros
		return if a.len < b.len { -1 } else { 1 }
	}
	if a_is_numeric != b_is_numeric {
		return if a_is_numeric { -1 } else { 1 }
	}
	for k in 0..int(if a.len < b.len { a.len } else { b.len }) {
		if a[k] != b[k] {
			return if a[k] < b[k] { -1 } else { 1 }
		}
	}
	if a.len == b.len {
		return 0
	}
	return if a.len < b.len { -1 } else { 1 }
}

fn is_numeric(s string) bool {
	for c in s {
		if !c.is_digit() {
			return false
		}
	}
	return s.len > 0
}

fn is_identifier_char(c u8) bool {
	return c.is_digit() || c.is_letter() || c == `-`
}

fn next_number(n u32) !u32 {
	if n == c_max_number {
		return error('semver: ${n} is the largest version number'@error)
	}
	return n + 1
}

fn clone_if_not_empty(s string, a mem.Allocator) string {
	if s.len == 0 {
		return ''
	}
	return s.clone(a)
}

// view returns bytes from `start` to `end` of `s` as a string in the memory of `s`.
// NOTE: careful that a view does not leave without being cloned
fn view(s string, start int, end int) string {
	return string{
		str: s.str + start
		len: u32(end - start)
	}
}

// read_version returns the version of `input`.
// NOTE: `prerelease` and `metadata` are string views of `input`!
fn read_version(input string) !Version {
	c := make_cursor(input, 'version')
	v := Version{
		major: c.read_number(false)!
	}
	c.expect_dot()!
	v.minor = c.read_number(false)!
	c.expect_dot()!
	v.patch = c.read_number(false)!
	if c.peek() == `-` {
		c.pos++
		v.prerelease = c.read_identifiers(true)!
	}
	if c.peek() == `+` {
		c.pos++
		v.metadata = c.read_identifiers(false)!
	}
	if !c.is_end() {
		return error('semver: invalid version `${input}`, unexpected character at offset ${c.pos}'@error)
	}
	return v
}

struct Cursor {
	text string
	what string // for error messages
	pos  int
	end  int
}

fn make_cursor(text string, what string) Cursor {
	return Cursor{
		text: text
		what: what
		end:  int(text.len)
	}
}

fn (c &Cursor) is_end() bool {
	return c.pos >= c.end
}

// peek returns byte at position `c`. `0` if cursor is at the end.
fn (c &Cursor) peek() u8 {
	return c.peek_at(0)
}

fn (c &Cursor) peek_at(offset int) u8 {
	if c.pos + offset >= c.end {
		return 0
	}
	return c.text[c.pos + offset]
}

fn (c &Cursor) expect_dot() ! {
	if c.peek() != `.` {
		return error('semver: invalid ${c.what} `${c.text}`, expected `.` at offset ${c.pos}'@error)
	}
	c.pos++
}

fn (c &Cursor) read_number(allow_leading_zero bool) !u32 {
	start :: c.pos
	value := u64(0)
	for c.peek().is_digit() {
		value = value * 10 + u64(c.peek() - `0`)
		if value > u64(c_max_number) {
			return error('semver: invalid ${c.what} `${c.text}`, number at offset ${start} is too large'@error)
		}
		c.pos++
	}
	if c.pos == start {
		return error('semver: invalid ${c.what} `${c.text}`, expected a number at offset ${start}'@error)
	}
	if !allow_leading_zero && c.text[start] == `0` && c.pos - start > 1 {
		return error('semver: invalid ${c.what} `${c.text}`, number at offset ${start} has a leading zero'@error)
	}
	return u32(value)
}

// NOTE: careful. returned `string` is a view!
fn (c &Cursor) read_identifiers(is_prerelease bool) !string {
	start :: c.pos
	for {
		identifier_start :: c.pos
		for is_identifier_char(c.peek()) {
			c.pos++
		}
		if c.pos == identifier_start {
			return error('semver: invalid ${c.what} `${c.text}`, empty identifier at offset ${c.pos}'@error)
		}
		if is_prerelease && c.text[identifier_start] == `0` && c.pos - identifier_start > 1
			&& is_numeric(view(c.text, identifier_start, c.pos)) {
			return error('semver: invalid ${c.what} `${c.text}`, identifier at offset ${identifier_start} has a leading zero'@error)
		}
		if c.peek() != `.` {
			break
		}
		c.pos++
	}
	return view(c.text, start, c.pos)
}
