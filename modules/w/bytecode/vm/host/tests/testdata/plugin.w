// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import './plugin_api' as api

counter := 0

pub fn plugin() api.Plugin {
	return api.Plugin{
		name:     'test-plugin'
		version:  3
		describe: describe
		fail:     fail
		crash:    crash
		check:    check
	}
}

pub fn add(a int, b int) int {
	return a + b
}

pub fn calls() int {
	counter++
	return counter
}

fn describe(req &api.Request) !api.Describe {
	tags := []string{}
	for arch in req.archs {
		tags << '${req.app_name}-${arch}'
	}
	return api.Describe{
		title:   'plugin for ${req.app_name}'
		is_ok:   true
		tags:    tags
		flags:   [
			api.Flag{name: 'fast', help: 'build fast', level: .high},
			api.Flag{name: 'slow', help: 'build slow'},
		]
		nested:  api.Flag{
			name:  'nested'
			level: .high
		}
		numbers: [3]int{1, req.count, 3}
	}
}

fn fail(req &api.Request) !api.Describe {
	return error('no ${req.app_name} here', code: 7)
}

fn crash(req &api.Request) !api.Describe {
	if req.count > 0 {
		panic('crashed with ${req.count}')
	}
	return api.Describe{}
}

fn check(req &api.Request) !api.Describe {
	assert req.count == 42, 'count must be 42'
	return api.Describe{
		title: 'checked'
	}
}

pub fn quit() int {
	exit(3)
	return 0
}

pub fn index(i int) int {
	numbers := [1, 2, 3]
	return numbers[i]
}

pub fn arch_count(req api.Request) int {
	return req.archs.len
}

pub fn level_of(count int) api.Level {
	return if count > 1 { .high } else { .low }
}

pub fn bits_of(f f32) api.Bits {
	return api.Bits{
		float: f
	}
}

pub fn text_of() api.Text {
	return api.Text{
		n: 1
	}
}

pub fn word_counts(words []string) #[string]int {
	counts := #[string]int{}
	for word in words {
		if word in counts {
			counts[word] += 1
		} else {
			counts[word] = 1
		}
	}
	counts.delete('skip')
	return counts
}

pub fn total(counts #[string]int) int {
	sum := 0
	for _, n in counts {
		sum += n
	}
	return sum
}
