// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import term.message

fn test_label() {
	a := context.temp_allocator
	assert message.label(.error, false, a) == 'error:'
	assert message.label(.warning, false, a) == 'warning:'
	assert message.label(.notice, false, a) == 'notice:'
	assert message.label(.note, false, a) == 'note:'
	assert message.label(.details, false, a) == 'details:'
	assert message.label(.error, true, a) == '\x1b[31m\x1b[1merror:\x1b[22m\x1b[39m'
	assert message.label(.note, true, a) == '\x1b[1mnote:\x1b[22m'
}

fn test_color() {
	a := context.temp_allocator
	assert message.color(.error, '~~', false, a) == '~~'
	assert message.color(.error, '~~', true, a) == '\x1b[31m~~\x1b[39m'
	assert message.color(.warning, 'x', true, a) == '\x1b[33mx\x1b[39m'
	assert message.color(.notice, 'x', true, a) == '\x1b[35mx\x1b[39m'
	assert message.color(.details, 'x', true, a) == '\x1b[94mx\x1b[39m'
	assert message.color(.note, 'x', true, a) == 'x'
}
