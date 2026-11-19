// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

enum Operator {
	lt
	le
	eq
	ge
	gt
}

enum RangeOperator {
	none
	lt // `<`
	le // `<=`
	eq // `=`
	ge // `>=`
	gt // `>`
	tilde // `~` or `~>`
	caret // `^`
}

struct Comparator {
	op      Operator
	version Version
}

// Partial is a version of a range with `count` numbers, the numbers after a missing one or `x` are ignored.
struct Partial {
	numbers    [3]u32
	count      int
	prerelease string
}

// Range is a set of versions, see `parse_range`.
pub struct Range {
	text        string // the range text, `prerelease` of the comparator versions are views of it
	comparators []Comparator
	set_ends    []int // end of each comparator set in `comparators`
	allocator   mem.Allocator
}

// parse_range parses `input` as a range of versions with the syntax of npm, see https://github.com/npm/node-semver.
// A range is comparator sets separated by `||`, a version satisfies the range if it satisfies all comparators of one
// set. Comparators are separated by whitespace and are one of:
// `1.2.3`, `=1.2.3`, `<1.2.3`, `<=1.2.3`, `>1.2.3` or `>=1.2.3`;
// X-ranges `1.2.x`, `1.x` and `*`, a missing number is like `x`, `1.2` is `>=1.2.0 <1.3.0-0`;
// tilde ranges `~1.2.3`, `~1.2` and `~1`, they allow patch updates, or minor updates if no minor is given;
// caret ranges `^1.2.3`, `^0.2.3` and `^0.0.3`, they allow updates that do not change the first non-zero number;
// hyphen ranges `1.2.3 - 2.3.4`, `1.2 - 2` is `>=1.2.0 <3.0.0-0`.
// A prerelease version satisfies a comparator set only if a comparator of the set has a prerelease of the same
// major, minor and patch numbers, `1.2.3-rc.2` satisfies `>=1.2.3-rc.1` but not `>=1.2.0`.
pub fn parse_range(input string, a mem.Allocator) !Range {
	alloc :: __pick_allocator(a, context.@allocator)
	r := Range{
		text:        input.clone(alloc)
		comparators: []Comparator{@allocator: alloc}
		set_ends:    []int{@allocator: alloc}
		allocator:   alloc
	}
	r.read_sets() or {
		r.free()
		return err
	}
	return r
}

// free frees the memory of `r`.
pub fn (r &Range) free() {
	r.allocator.free(r.text.str)
	r.comparators.free()
	r.set_ends.free()
}

// satisfies returns `true` if `v` is in range `r`.
pub fn (r &Range) satisfies(v &Version) bool {
	start := 0
	for end in r.set_ends {
		if r.set_satisfies(v, start, end) {
			return true
		}
		start = end
	}
	return false
}

fn (r &Range) set_satisfies(v &Version, start int, end int) bool {
	for i in start..end {
		if !r.comparators[i].satisfies(v) {
			return false
		}
	}
	if v.prerelease.len == 0 {
		return true
	}
	for i in start..end {
		other :: r.comparators[i].version
		if other.prerelease.len > 0 && other.major == v.major && other.minor == v.minor && other.patch == v.patch {
			return true
		}
	}
	return false
}

fn (c &Comparator) satisfies(v &Version) bool {
	order :: compare(v, &c.version)
	return match c.op {
		.lt { order < 0 }
		.le { order <= 0 }
		.eq { order == 0 }
		.ge { order >= 0 }
		.gt { order > 0 }
	}
}

fn (r &Range) read_sets() ! {
	start := 0
	for {
		end := start
		for end < int(r.text.len) && !(r.text[end] == `|` && end + 1 < int(r.text.len) && r.text[end + 1] == `|`) {
			end++
		}
		c := make_cursor(r.text, 'range')
		c.pos = start
		c.end = end
		r.read_set(&c)!
		r.set_ends << r.comparators.len
		if end >= int(r.text.len) {
			return
		}
		start = end + 2
	}
}

fn (r &Range) read_set(c &Cursor) ! {
	set_start :: r.comparators.len
	c.skip_spaces()
	for !c.is_end() {
		op :: c.read_operator()
		c.skip_spaces()
		p := c.read_partial()!
		if op == .none && r.comparators.len == set_start && c.is_hyphen() {
			c.pos += 3
			c.skip_spaces()
			high := c.read_partial()!
			r.add_hyphen(&p, &high)!
		} else {
			r.add(op, &p)!
		}
		if !c.is_end() && !is_space(c.peek()) {
			return error('semver: invalid range `${c.text}`, unexpected character at offset ${c.pos}'@error)
		}
		c.skip_spaces()
	}
	if r.comparators.len == set_start {
		r.add_any()
	}
}

fn is_space(b u8) bool {
	return b == ` ` || b == `\t`
}

fn (c &Cursor) skip_spaces() {
	for is_space(c.peek()) {
		c.pos++
	}
}

// is_hyphen returns `true` if `c` is at the ` - ` of a hyphen range.
fn (c &Cursor) is_hyphen() bool {
	return is_space(c.peek()) && c.peek_at(1) == `-` && is_space(c.peek_at(2))
}

fn (c &Cursor) read_operator() RangeOperator {
	first :: c.peek()
	second :: c.peek_at(1)
	if second == `=` && (first == `<` || first == `>`) {
		c.pos += 2
		return if first == `<` { .le } else { .ge }
	}
	if first == `~` && second == `>` {
		c.pos += 2
		return .tilde
	}
	op :: match first {
		`<` { RangeOperator.lt }
		`>` { .gt }
		`=` { .eq }
		`~` { .tilde }
		`^` { .caret }
		else { .none }
	}
	if op != .none {
		c.pos++
	}
	return op
}

fn (c &Cursor) read_partial() !Partial {
	if c.peek() == `v` {
		c.pos++
	}
	p := Partial{}
	is_wildcard := false
	for i in 0..3 {
		b :: c.peek()
		if b == `x` || b == `X` || b == `*` {
			c.pos++
			is_wildcard = true
		} else {
			number :: c.read_number(false)!
			if !is_wildcard {
				p.numbers[i] = number
				p.count++
			}
		}
		if i == 2 || c.peek() != `.` {
			break
		}
		c.pos++
	}
	if p.count == 3 && c.peek() == `-` {
		c.pos++
		p.prerelease = c.read_identifiers(true)!
	}
	if c.peek() == `+` {
		c.pos++
		c.read_identifiers(false)!
	}
	return p
}

// lowest returns the lowest version of `p`, missing numbers are `0`.
fn (p &Partial) lowest() Version {
	v := version(p.numbers[0], p.numbers[1], p.numbers[2])
	v.prerelease = p.prerelease
	return v
}

// next returns the lowest prerelease of the version after `p` with its first `count` numbers,
// `1.2.3` is `1.3.0-0` for `count == 2`.
fn (p &Partial) next(count int) !Version {
	v := if count == 1 {
		version(next_number(p.numbers[0])!, 0, 0)
	} else if count == 2 {
		version(p.numbers[0], next_number(p.numbers[1])!, 0)
	} else {
		version(p.numbers[0], p.numbers[1], next_number(p.numbers[2])!)
	}
	v.prerelease = '0'
	return v
}

fn (r &Range) add_comparator(op Operator, v Version) {
	r.comparators << Comparator{
		op:      op
		version: v
	}
}

fn (r &Range) add_any() {
	r.add_comparator(.ge, version(0, 0, 0))
}

fn (r &Range) add_none() {
	none_version := version(0, 0, 0)
	none_version.prerelease = '0'
	r.add_comparator(.lt, none_version)
}

// add_between adds the comparators of `>=p <next`, `next` is the version after the first `count` numbers of `p`.
fn (r &Range) add_between(p &Partial, count int) ! {
	r.add_comparator(.ge, p.lowest())
	r.add_comparator(.lt, p.next(count)!)
}

fn (r &Range) add(op RangeOperator, p &Partial) ! {
	n :: p.count
	if n == 3 && op != .tilde && op != .caret {
		r.add_comparator(match op {
			.lt { .lt }
			.le { .le }
			.ge { .ge }
			.gt { .gt }
			else { .eq }
		}, p.lowest())
		return
	}
	if n == 0 {
		if op == .lt || op == .gt {
			r.add_none()
		} else {
			r.add_any()
		}
		return
	}
	match op {
		.none, .eq {
			r.add_between(p, n)!
		}
		.tilde {
			r.add_between(p, if n == 3 { 2 } else { n })!
		}
		.caret {
			// the first number that is not `0` can not change
			count := 3
			if p.numbers[0] > 0 || n == 1 {
				count = 1
			} else if p.numbers[1] > 0 || n == 2 {
				count = 2
			}
			r.add_between(p, count)!
		}
		.lt {
			lowest := p.lowest()
			lowest.prerelease = '0'
			r.add_comparator(.lt, lowest)
		}
		.le {
			r.add_comparator(.lt, p.next(n)!)
		}
		.ge {
			r.add_comparator(.ge, p.lowest())
		}
		.gt {
			after := p.next(n)!
			after.prerelease = ''
			r.add_comparator(.ge, after)
		}
	}
}

fn (r &Range) add_hyphen(low &Partial, high &Partial) ! {
	if low.count > 0 {
		r.add_comparator(.ge, low.lowest())
	}
	if high.count == 3 {
		r.add_comparator(.le, high.lowest())
	} else if high.count > 0 {
		r.add_comparator(.lt, high.next(high.count)!)
	}
	if low.count == 0 && high.count == 0 {
		r.add_any()
	}
}
