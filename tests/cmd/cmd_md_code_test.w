// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // no need to run this twice, also no OS threads on VM currently
}

$import mem
$import os
$import w.dotw
$import w.exe
$import w.util.jobs

c_tag_ignore :: 'ignore' // block is not checked
c_tag_failcompile :: 'failcompile' // block must not compile
c_tag_oksyntax :: 'oksyntax' // block must parse (`wlang fmt` succeeds) but is not compiled
c_tag_nofmt :: 'nofmt' // block is not checked to be formatted
c_tag_dotw :: 'dotw' // block is contents of a `.w` file

struct MdBlock {
	file      string // path relative to repo root
	line      int // line of opening fence
	tags      []string
	code      string
	is_closed bool // `false` if the file ends before a closing fence
}

fn (b &MdBlock) has_tag(tag string) bool {
	for block_tag in b.tags {
		if block_tag == tag {
			return true
		}
	}
	return false
}

struct BlockCheck {
	block  MdBlock
	is_fmt bool // `wlang fmt` output is also checked
}

// md_blocks returns W code blocks found in `content`.
fn md_blocks(relative_file_path string, content string, a mem.Allocator) []MdBlock {
	blocks := []MdBlock{@allocator: a}
	lines := content.split_into_lines(a)
	code_lines := []string{@allocator: a}
	in_block := false
	in_other_block := false
	tags := []string{@allocator: a}
	fence_line := 0
	for i, line in lines {
		trimmed := line.trim_space(a)
		is_fence := trimmed.starts_with('```')
		if in_block {
			if is_fence {
				blocks << MdBlock{
					file:      relative_file_path
					line:      fence_line
					tags:      tags
					code:      code_lines.join('\n', a)
					is_closed: true
				}
				in_block = false
			} else {
				code_lines << line
			}
			continue
		}
		if !is_fence {
			continue
		}
		if in_other_block {
			in_other_block = false
			continue
		}
		info := trimmed.trim_string_left('```', a)
		// NOTE: an info string with a backtick makes inline code (CommonMark), not a fence
		if info.contains('`') {
			continue
		}
		if info == 'w' || info.starts_with('w ') {
			in_block = true
			tags = info.trim_string_left('w', a).fields(a)
			fence_line = i + 1
			code_lines.clear()
		} else {
			in_other_block = true
		}
	}
	if in_block {
		blocks << MdBlock{
			file: relative_file_path
			line: fence_line
			tags: tags
			code: code_lines.join('\n', a)
		}
	}
	return blocks
}

fn error_reason(output string, a mem.Allocator) string {
	output_lines := output.trim_space(a).split_into_lines(a)
	for output_line in output_lines {
		if output_line.contains('error:') {
			return output_line
		}
	}
	return if output_lines.len > 0 { output_lines[0] } else { '' }
}

fn first_diff_line(want string, got string, a mem.Allocator) int {
	want_lines := want.split_into_lines(a)
	got_lines := got.split_into_lines(a)
	for i, want_line in want_lines {
		if i >= got_lines.len || got_lines[i] != want_line {
			return i + 1
		}
	}
	return want_lines.len + 1
}

fn check_blocks(wlang string, blocks []MdBlock, dir string, a mem.Allocator) []string {
	failures := []string{@allocator: a}
	checks := []BlockCheck{@allocator: a}
	code_contents := []string{@allocator: a}
	cmds := []string{@allocator: a}
	for block in blocks {
		if !block.is_closed {
			failures << '${block.file}:${block.line}: no closing fence'@(a)
			continue
		}
		if block.has_tag(c_tag_ignore) {
			continue
		}
		has_unknown_tag := false
		for tag in block.tags {
			if tag != c_tag_failcompile && tag != c_tag_oksyntax && tag != c_tag_nofmt && tag != c_tag_dotw {
				failures << '${block.file}:${block.line}: unknown tag `${tag}`'@(a)
				has_unknown_tag = true
			}
		}
		if has_unknown_tag {
			continue
		}
		code_file := os.join_path_single(dir, '${code_contents.len}.w'@(a), a)
		if block.has_tag(c_tag_dotw) {
			block_dir := os.join_path_single(dir, '${code_contents.len}'@(a), a)
			os.mkdir_all(block_dir, allocator: a) or { panic('${block_dir}: ${err.msg()}') }
			code_file = os.join_path_single(block_dir, '.w', a)
		}
		code_content := '${block.code}\n'@(a)
		os.write_file(code_file, code_content, a) or { panic('${code_file}: ${err.msg()}') }
		if !block.has_tag(c_tag_nofmt) || block.has_tag(c_tag_oksyntax) {
			checks << BlockCheck{
				block:  block
				is_fmt: true
			}
			code_contents << code_content
			cmds << '"${wlang}" fmt "${code_file}"'@(a)
		}
		if block.has_tag(c_tag_oksyntax) {
			continue
		}
		if block.has_tag(c_tag_dotw) {
			// NOTE: a `.w` file is not compiled, `wlang` loads it like this
			dot_w_file := dotw.load(code_file, a) or {
				if !block.has_tag(c_tag_failcompile) {
					failures << '${block.file}:${block.line}: invalid `.w` file: ${error_reason(err.msg(), a)}'@(a)
				}
				continue
			}
			dot_w_file.free()
			if block.has_tag(c_tag_failcompile) {
				failures << '${block.file}:${block.line}: `failcompile` block compiles'@(a)
			}
			continue
		}
		checks << BlockCheck{
			block: block
		}
		code_contents << code_content
		cmds << '"${wlang}" -b vm -o "${code_file}.out" "${code_file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)
	for i, check in checks {
		res := results[i]
		block := check.block
		if check.is_fmt {
			if res.exit_code != 0 {
				failures << '${block.file}:${block.line}: `wlang fmt` failed: ${error_reason(res.output, a)}'@(a)
			} else if !block.has_tag(c_tag_nofmt) && res.output != code_contents[i] {
				md_line := block.line + first_diff_line(code_contents[i], res.output, a)
				failures << '${block.file}:${block.line}: line ${md_line} is not formatted with `wlang fmt`'@(a)
			}
		} else if block.has_tag(c_tag_failcompile) {
			if res.exit_code == 0 {
				failures << '${block.file}:${block.line}: `failcompile` block compiles'@(a)
			}
		} else if res.exit_code != 0 {
			failures << '${block.file}:${block.line}: does not compile: ${error_reason(res.output, a)}'@(a)
		}
	}
	return failures
}

fn make_tmp_dir(name string, a mem.Allocator) string {
	// NOTE: use PID to keep parallel runs separate
	dir := os.join_path_single(os.w_tmp_dir(a), '${name}_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	return dir
}

fn test_md_blocks_tags() {
	a := context.temp_allocator
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	md_file := os.join_path_single(os.join_path_single(@code.dir, 'testdata', a), 'md_code.md', a)
	content := os.read_file(md_file, a) or { panic(err.msg()) }
	blocks := md_blocks('md_code.md', content, a)
	assert blocks.len == 15, blocks.len.str()
	assert blocks[9].tags.len == 2 && blocks[9].tags[0] == c_tag_oksyntax && blocks[9].tags[1] == c_tag_nofmt
	dir := make_tmp_dir('w_md_code_tags', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	failures := check_blocks(wlang, blocks, dir, a)
	assert failures.len == 7, failures.join('\n', a)
	assert failures[0] == 'md_code.md:${blocks[10].line}: unknown tag `wip`'@(a), failures[0]
	assert failures[1].starts_with('md_code.md:${blocks[13].line}: invalid `.w` file: '@(a)), failures[1]
	assert failures[2] == 'md_code.md:${blocks[14].line}: no closing fence'@(a), failures[2]
	assert failures[3] == 'md_code.md:${blocks[3].line}: `failcompile` block compiles'@(a), failures[3]
	assert failures[4].starts_with('md_code.md:${blocks[4].line}: does not compile: '@(a)), failures[4]
	assert failures[5].starts_with('md_code.md:${blocks[6].line}: `wlang fmt` failed: '@(a)), failures[5]
	assert failures[6] == 'md_code.md:${blocks[7].line}: line ${blocks[7].line + 1} is not formatted with `wlang fmt`'@(a), failures[6]
}

fn test_repo_md_w_code_blocks() {
	a := context.temp_allocator
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	repo_root := os.real_path(os.join_path(@code.dir, '..', '..', a), a)
	// NOTE: only tracked git files
	git := os.execute('git -C "${repo_root}" ls-files "*.md"'@(a), a)
	assert git.exit_code == 0, 'install `git` to list the `.md` files: ${git.output}'
	blocks := []MdBlock{@allocator: a}
	for rel in git.output.trim_space(a).split_into_lines(a) {
		if rel.starts_with('tests/cmd/testdata/') {
			continue
		}
		content := os.read_file(os.join_path_single(repo_root, rel, a), a) or { panic('${rel}: ${err.msg()}') }
		for block in md_blocks(rel, content, a) {
			blocks << block
		}
	}
	assert blocks.len > 0, 'no W code blocks found in any `.md` files under ${repo_root}'
	dir := make_tmp_dir('w_md_code_repo', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	failures := check_blocks(wlang, blocks, dir, a)
	if failures.len > 0 {
		eprintln('${failures.len} check(s) of ${blocks.len} W code block(s) in `.md` files failed:'@(a))
		for failure in failures {
			eprintln('  ${failure}'@(a))
		}
	}
	assert failures.len == 0, '${failures.len} check(s) of W code blocks in `.md` files failed'
}
