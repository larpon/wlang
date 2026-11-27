// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

pub enum Status {
	ok
	notice
	warning
	error
}

pub struct Item {
	key    string
	value  string
	status Status
	source string // e.g. how the value was found, e.g. `env ANDROID_SDK_ROOT`
	remedy string // what to do about a status other than `.ok`
}

pub struct Section {
	title string
	items []Item
}

pub struct Report {
	sections []Section
}

// add adds an item to the last section of `r`.
pub fn (r &Report) add(key string, value string, item Item) {
	if r.sections.len == 0 {
		r.sections << Section{}
	}
	r.sections[r.sections.len - 1].items << Item{
		...item
		key:   key
		value: value
	}
}

// section starts a new section titled `title` in `r`.
pub fn (r &Report) section(title string) {
	r.sections << Section{
		title: title
	}
}

// has_errors returns `true` if an item of `r` has status `.error`.
pub fn (r &Report) has_errors() bool {
	for s in r.sections {
		for it in s.items {
			if it.status == .error {
				return true
			}
		}
	}
	return false
}

// text returns `r` as indented text.
pub fn (r &Report) text(a mem.Allocator) string {
	b := strings.new_builder(4096, a)
	for s in r.sections {
		b.writeln(s.title)
		width := 0
		for it in s.items {
			if int(it.key.len) > width {
				width = int(it.key.len)
			}
		}
		for it in s.items {
			pad := ' '.repeat(width - int(it.key.len), a)
			mark := match it.status {
				.ok { '' }
				.notice { ' (notice)' }
				.warning { ' (warning)' }
				.error { ' (error)' }
			}
			b.write_string('\t${it.key}${pad} ${it.value}${mark}'@(a))
			if it.source != '' {
				b.write_string(' [${it.source}]'@(a))
			}
			b.writeln('')
			if it.remedy != '' {
				b.writeln('\t  ${it.remedy.replace('\n', '\n\t  ', a)}'@(a))
			}
		}
	}
	return b.clone(a)
}

// host_arch returns the CPU architecture of the running program.
pub fn host_arch() string {
	$if @arch.amd64 {
		return 'amd64'
	} $else $if @arch.arm64 {
		return 'arm64'
	} $else $if @arch.arm32 {
		return 'arm32'
	} $else $if @arch.i386 {
		return 'i386'
	} $else {
		return 'unknown'
	}
}

// to_json returns `r` as JSON.
pub fn (r &Report) to_json(a mem.Allocator) string {
	// TODO: use the generic `encoding.json`
	b := strings.new_builder(4096, a)
	b.write_string('{"sections": [')
	for i, s in r.sections {
		if i > 0 {
			b.write_string(',')
		}
		b.write_string('\n  {"title": ${json_string(s.title, a)}, "items": ['@(a))
		for j, it in s.items {
			if j > 0 {
				b.write_string(',')
			}
			b.write_string('\n    {"key": ${json_string(it.key, a)}, "value": ${json_string(it.value, a)}, "status": "${status_name(it.status)}", "source": ${json_string(it.source, a)}, "remedy": ${json_string(it.remedy, a)}}'@(a))
		}
		b.write_string(']}')
	}
	b.write_string('\n]}\n')
	return b.clone(a)
}

fn status_name(status Status) string {
	return match status {
		.ok { 'ok' }
		.notice { 'notice' }
		.warning { 'warning' }
		.error { 'error' }
	}
}

fn json_string(s string, a mem.Allocator) string {
	b := strings.new_builder(int(s.len) + 2, a)
	b.write_u8(`"`)
	for c in s {
		match c {
			`"` { b.write_string('\\"') }
			`\\` { b.write_string('\\\\') }
			`\n` { b.write_string('\\n') }
			`\r` { b.write_string('\\r') }
			`\t` { b.write_string('\\t') }
			else {
				if c < 0x20 {
					b.write_string('\\u00${u8(c).hex()}'@(a))
				} else {
					b.write_u8(c)
				}
			}
		}
	}
	b.write_u8(`"`)
	return b.clone(a)
}
