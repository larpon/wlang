// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

$load './scripts.w'

// `complete` is a module to help integrate custom shell completion for terminal executables written in W.
//
// `complete` contains structures for a program to describe its features, flags and sub commands, that is then used
// when the shell completion mechanisms query and return completion results for the program.
//
// ```w
// app_completion := complete.Command{
//   name:     'app'
//   flags:    [
//     complete.Flag{name: '-v', help: 'verbose output'},
//     complete.Flag{
//       name: '-os',
//       has_arg: true,
//       arg: complete.Arg{
//         words: ['linux', 'windows']
//       }
//     }
//   ]
//   commands: [complete.Command{name: 'run', args: complete.Arg{files: true, extensions: ['.w']}}]
// }
// if request := complete.request_args(arguments()) {
//   println(app_completion.complete(request, allocator: a)!)
//   return
// }
// ```
//
// Often, for a program, to support completions - a small mechanism must be implemented, for the shell to
// resolve the wanted completions. This is often most conveiniently done inside the program itself, via a e.g.:
// `<program> complete ...` argument handling as demonstrated above.
//
// Use `Config.request` to tweak what triggers the auto-complete in your program (default is `<exe_name> complete`).
// NOTE: The same `Config` must be passed to `request_args`, `Command.complete` and `Command.setup_script`!
// The `setup` argument can be changed at compile time with `-d complete_setup=<word>`.
//
// Use `Arg.lookup` to implement custom *runtime* completions if needed.
// `lookup` is passed `Config.user_data` upon `Query` invocation.
//
// The user is expected to install completion of `exe_name` once, by adding a line in their "startup" file of their
// shell(s) (`exe_name complete setup` can be configured):
// * `source <(exe_name complete setup bash)` in `~/.bashrc`
// * `source <(exe_name complete setup zsh)` in `~/.zshrc`, after `compinit`
// * `exe_name complete setup fish | source` in `~/.config/fish/config.fish`
// * `exe_name complete setup powershell | Out-String | Invoke-Expression` in `$PROFILE`
//
// The helper scripts (see ./scripts.w) send all words (up until terminal cursor) to: `exe_name complete -- <words>`.
//
// The program is then expected to print, via STDOUT/`println`, the completion word candidates one line at a time.
// Shell completion systems are wildly different so `complete` makes it less painful to work with by returning
// completion word results in the in a format the shell mechanism understand.
//
// NOTE: words can optionally be followed by a <tab> and a description.
//
// Last line should be one of `:none`, `:dirs`, `:files` or `:files <extensions>` which are the paths the shell
// itself completes, besides the words candidates.

pub c_supported_shells :: [4]string{'bash', 'zsh', 'fish', 'powershell'}

pub struct Arg {
	words      []string // fixed word completion candidates
	files      bool // file and directory paths
	dirs       bool // directory paths
	extensions []string // limits file paths to these extensions, like `.w`, if not empty, implies `files`
	lookup     LookupFn // used for *runtime* word candidate completions
}

pub alias LookupFn = fn (query Query) []Candidate

pub struct Query {
	words     []string // command line up to cursor, `words[0]` is the program e.g. `app_name`
	current   string // word at cursor, without `-flag=` if completing a flag value after `=`
	user_data &void // `Config.user_data`
	allocator mem.Allocator
}

pub struct Flag {
	name    string
	short   string // `-s` or empty
	help    string
	has_arg bool // flag expects argument, as next word or after `=`
	arg     Arg
}

pub struct Command {
	name             string
	help             string
	flags            []Flag // flags of this command only, sub commands do not have them
	commands         []Command
	args             Arg
	has_program_args bool // arguments after the first s for another program, complete as files
}

pub struct Candidate {
	word string
	help string
}

pub enum PathKind {
	no_paths
	dirs
	files
}

pub struct Completion {
	candidates []Candidate
	paths      PathKind // paths the shell completes besides `candidates`
	extensions []string // limits file paths to these extensions if not empty
}

@[params]
pub struct Config {
	request   string = 'complete' // space separated arguments starting a completion request
	user_data &void // passed to `LookupFn`s in `Query.user_data`
	allocator mem.Allocator
}

// request_args returns arguments after `config.request` in program arguments `args`, or `none` if `args` is not a completion request.
pub fn request_args(args []string, config Config) ?[]string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	request := config.request.fields(a)
	if request.len == 0 || args.len < request.len + 1 {
		return none
	}
	for i, word in request {
		if args[i + 1] != word {
			return none
		}
	}
	return args.slice_clone(request.len + 1, args.len, a)
}

// complete returns setup script of `<request> setup <shell>` or completions of `<request> -- <words>`.
// `setup` is `-d complete_setup=<word>` if defined.
// `request` contains arguments after `config.request`, see `request_args`.
pub fn (c &Command) complete(request []string, config Config) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	if request.len >= 2 && request[0] == setup_word() {
		return c.setup_script(request[1], config)
	}
	if request.len >= 1 && request[0] == '--' {
		words := request.slice_clone(1, request.len, a)
		completion := c.completion(words, config)
		return completion.format(a)
	}
	return error('usage: ${c.name} ${config.request} ${setup_word()} [${c_supported_shells[0]}|${c_supported_shells[1]}|${c_supported_shells[2]}|${c_supported_shells[3]}]'@error)
}

// setup_word returns the argument requesting a setup script, `setup` or `-d complete_setup="<word>"`.
pub fn setup_word() string {
	$if @d.complete_setup {
		return @d.complete_setup
	}
	return 'setup'
}

// parse_arg returns `Arg` of `spec`, a `|` separated list of words, `files`, `dirs` and `*.<extension>`
// patterns, like `debug|release` or `*.w|*.wasm`.
pub fn parse_arg(spec string, a mem.Allocator) Arg {
	arg := Arg{
		words:      []string{@allocator: a}
		extensions: []string{@allocator: a}
	}
	for item in spec.split('|', a) {
		word := item.trim_space(a)
		if word == 'files' {
			arg.files = true
		} else if word == 'dirs' {
			arg.dirs = true
		} else if word.starts_with('*.') {
			arg.files = true
			arg.extensions << word.substr(1, int(word.len), a)
		} else if word != '' {
			arg.words << word
		}
	}
	return arg
}

// sub_command_index returns index of the last sub command in `words`, or `none`.
// `words` are like in `Query.words`, the last word is the one being completed.
pub fn (c &Command) sub_command_index(words []string, config Config) ?int {
	a :: __pick_allocator(config.allocator, context.@allocator)
	walk := c.walk(words, a)
	if walk.sub_command_index < 0 {
		return none
	}
	return walk.sub_command_index
}

// completion returns completions of (last) word in `words`.
pub fn (c &Command) completion(words []string, config Config) Completion {
	a :: __pick_allocator(config.allocator, context.@allocator)
	walk := c.walk(words, a)
	current := if words.len > 1 { words[words.len - 1] } else { '' }
	query := Query{
		words:     words
		current:   current
		user_data: config.user_data
		allocator: a
	}
	out := Completion{
		candidates: []Candidate{@allocator: a}
		extensions: []string{@allocator: a}
	}
	if walk.cmd.has_program_args && walk.arg_count > 0 {
		out.paths = .files
		return out
	}
	if walk.arg_flag_index >= 0 {
		out.add_arg(walk.flags[walk.arg_flag_index].arg, query, '')
		return out
	}
	if !walk.is_after_dash_dash && current.starts_with('-') {
		if eq_pos := current.index('=') {
			name := current.substr(0, eq_pos, a)
			if index := walk.flags.index_of(name) {
				if walk.flags[index].has_arg {
					arg_query := Query{
						...query
						current: current.substr(eq_pos + 1, int(current.len), a)
					}
					out.add_arg(walk.flags[index].arg, arg_query, current.substr(0, eq_pos + 1, a))
				}
			}
			return out
		}
		for f in walk.flags {
			for name in [f.name, f.short] {
				if name != '' && name.starts_with(current) && !has_candidate(out.candidates, name) {
					out.candidates << Candidate{
						word: name
						help: f.help
					}
				}
			}
		}
		return out
	}
	if !walk.is_after_dash_dash && walk.arg_count == 0 {
		for sub in walk.cmd.commands {
			if sub.name.starts_with(current) {
				out.candidates << Candidate{
					word: sub.name
					help: sub.help
				}
			}
		}
	}
	out.add_arg(walk.cmd.args, query, '')
	return out
}

// format returns `c` as lines of word candidates and a last line with paths to complete.
pub fn (c &Completion) format(a mem.Allocator) string {
	lines := []string{cap: c.candidates.len + 1, @allocator: a}
	for candidate in c.candidates {
		if candidate.word == '' || candidate.word.contains_any('\t\n\r') {
			continue
		}
		help := first_line(candidate.help, a)
		if help == '' {
			lines << candidate.word
		} else {
			lines << '${candidate.word}\t${help}'@(a)
		}
	}
	lines << match c.paths {
		.no_paths {
			':none'
		}
		.dirs {
			':dirs'
		}
		.files {
			if c.extensions.len == 0 {
				':files'
			} else {
				':files ${c.extensions.join(' ', a)}'@(a)
			}
		}
	}
	return lines.join('\n', a)
}

struct Walk {
	cmd                &Command
	flags              Flags
	arg_flag_index     int // flag of the word being completed, or `-1`
	is_after_dash_dash bool
	arg_count          int
	sub_command_index  int // index in `words` of the last sub command, or `-1`
}

// walk returns state of `words` before the word being completed.
fn (c &Command) walk(words []string, a mem.Allocator) Walk {
	out := Walk{
		cmd:               c
		flags:             []Flag{@allocator: a}
		arg_flag_index:    -1
		sub_command_index: -1
	}
	for f in c.flags {
		out.flags << f
	}
	for i := 1; i < words.len - 1; i++ {
		word := words[i]
		if out.arg_flag_index >= 0 {
			out.arg_flag_index = -1
			continue
		}
		if !out.is_after_dash_dash && word == '--' {
			out.is_after_dash_dash = true
			continue
		}
		if !out.is_after_dash_dash && is_flag(word) {
			if index := out.flags.index_of(word) {
				if out.flags[index].has_arg && !word.contains('=') {
					out.arg_flag_index = index
				}
			}
			continue
		}
		if !out.is_after_dash_dash && out.arg_count == 0 {
			if index := out.cmd.command_index_of(word) {
				out.cmd = &out.cmd.commands[index]
				out.flags = []Flag{@allocator: a}
				for f in out.cmd.flags {
					out.flags << f
				}
				out.sub_command_index = i
				continue
			}
		}
		out.arg_count++
		if out.cmd.has_program_args {
			// assume rest of words are arguments of another program
			return out
		}
	}
	return out
}

fn is_flag(word string) bool {
	return word.len > 1 && word.starts_with('-')
}

alias Flags = []Flag

// index_of returns index of flag with name `word`, or `word` up to `=`, or `none`.
fn (f Flags) index_of(word string) ?int {
	name := word
	if eq_pos := word.index('=') {
		name = word.substr(0, eq_pos, context.temp_allocator)
	}
	for i, flag in f {
		if name == flag.name || (flag.short != '' && name == flag.short) {
			return i
		}
	}
	return none
}

fn (c &Command) command_index_of(word string) ?int {
	for i, sub in c.commands {
		if sub.name == word {
			return i
		}
	}
	return none
}

fn has_candidate(candidates []Candidate, word string) bool {
	for c in candidates {
		if c.word == word {
			return true
		}
	}
	return false
}

fn (c &Completion) add_arg(arg Arg, query Query, prefix string) {
	a :: query.allocator
	for word in arg.words {
		if word.starts_with(query.current) {
			c.candidates << Candidate{
				word: if prefix == '' { word } else { '${prefix}${word}'@(a) }
			}
		}
	}
	if arg.lookup != nil {
		for candidate in arg.lookup(query) {
			if candidate.word.starts_with(query.current) {
				c.candidates << Candidate{
					word: if prefix == '' { candidate.word } else { '${prefix}${candidate.word}'@(a) }
					help: candidate.help
				}
			}
		}
	}
	if arg.files || arg.extensions.len > 0 {
		c.paths = .files
		for ext in arg.extensions {
			c.extensions << ext
		}
	} else if arg.dirs {
		c.paths = .dirs
	}
}

// first_line returns first line of `s`, with tabs as spaces.
fn first_line(s string, a mem.Allocator) string {
	line := s.trim_space(a)
	if eol := line.index('\n') {
		line = line.substr(0, eol, a).trim_space(a)
	}
	return line.replace('\t', ' ', a).replace('\r', '', a)
}
