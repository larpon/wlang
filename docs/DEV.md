# NOTES

## Bootstrapping

W is self-hosted.

Use `make` (or `make.bat` on Windows) to bootstrap from a C source seed file.

## Rewrite notes

* Let the parser, parse. Should be type system independent, no types mode and no normal mode - just parse.
* Leave out map and array to start out with, implement when builtin enums, structs, methods, functions can be referenced.
* "Parse" out `$load`s on token level, replace with "missing-token-ID"-token, send to "open and lex" and merge
  in token stream, when done - OR open and merge directly?
* Strongly consider requiring a `fn main()` in *all* W programs, aka. no scripting mode (scripting complicates *everything*).

## Syntax

Use `sumtype Type = Alias | u8 | &Type` for sum types?

## Ideas

* a test-case / program reducer (https://tratt.net/laurie/blog/2026/test_case_reducers_are_underappreciated_debugging_tools.html)

### A way to dump all types found in a program?

### Checker Remember TODO

* Check + error for programs with only imports or loads (no actual statement)
* Check + error for empty files (whitespace tokens/default ignored parser tokens)

## Formatter

Try to remember that fixes to Expr/Stmt `pos`(itions) should maybe be fixed in the parser since error message underlines
are not fully checked/wrong so they may benefit from the change. If they do not benefit/get more precise, however, it
should be fixed in `fmt`.

## Ongoing

* C backend get c_w_c_vs_vm_ignore_file list down
* ensure tests using @DIR instead of @VMODROOT makes sense
* use fixed size arrays for all shorter `in [...` usage cases

## Next up TODO

* Let `fmt` add 1 space after `//` in `//comment` -> `// comment`
* Add a way to list `### Function attributes` (add note to in DOCS.md) that W supports, destinct between known/user provided in that list
* add tests that verify W can be built with all `-d ...` variants
* add `wlang.w` option to view all `-d` that a program has (maybe categorized if some are in builtin / modules etc.??)
* fix formatting of `cmd_wlang_defines_test.w` (long struct cases)
* verify that `w_flags: ...` works in `ffi_libc_typedef_struct_ptr_arg_linux_test.w` ...
* Decide if `T` in decls `fn f(v $T) !$T {` should always be `$T` instead of just `T`??
* the `for x in <fixed array>` desugar registers the temp as a dynamic array?
* `__new_lazy_arena` returned `&Arena` over a *local*? only work because the VM secretly heap-allocates `&local`?
* CAT passes a fixed array where `[]T` is declared the C backend builds a special view for that - but for what? varargs?
* generic native `sort` function(s) ...
* Require `global` keyword for top level `var := ...`?? They are hard to spot...
* move `fn in_range(p usize, base usize, cap u64) bool` ... to `mem` module?
* remove facts.stats.all_imports it is not much in use anymore, or?...
* A faster ("less string based") scope / scope_id system ...
* enforce wrapping of `$foreign` functions (e.g. `fn SDL_Init(flags u32) bool $foreign libsdl` -> `error: foreign functions like "SDL_Init" can only be used in the file they are declared. Make a W wrapper of the function to use it outside the file`)
* consider `push-context` (kebab if multi word builtin command)
* docs generator
* Make sanity checks for orphaned AST nodes (likely happening during CAT comptime/rewrites).

## Long term / whishlist

### `archive` module

Full, compliant, compress AND decompress of:
* `tar`
* `gzip`

### `hash` module

* `crc16` / `crc64`, `md5`, `sha1`, `sha256`, `blake3`, ...

### `image` module

Full read AND write support of:

* QOI (https://qoiformat.org/)
* PNG
* JPEG
* SVG
* GIF (incl. animation)
* ILBM (Amiga format)
* IFF (Amiga format)

### `audio` module

Full encoding AND decoding of:

* WAV
* QOA (https://qoaformat.org/)
* AIFF

* Small language (WAL/`.wa`/W Audio Language) for producing sound and music programmatically (like Sonic PI / SuperCollider)

### Text Editor as a W module, in pure W

W Editor Engine

* heavily nvim / vim inspired modal editor
* heavy configurable (via W code? like nvim has lua)
* core is itself a W module that can be imported and used in other W apps, should be "the guts of a text-editor"
* heavily plugin based (plugins are pure W!), all, except core, parts should be a plugin
* ropes-based, multi-buffer support
* perfect nvim undo/redo system
* plugin: syntax highlighting via treesitter

* Terminal front end for the editor

### `gfx` module

A common sokol-like API over multiple comptime selectable backends:

* `opengl`
* `vulkan`
* `metal`
* `dx`
* `software` 3D/2D renderer/rasterizer, fully featured

### Drawing/Canvas as a W module

On top of the `gfx` module? Drawing of:

* Single pixels
* Primitives
* Images

Like the W text editor module the draw module should be an enigne for a medium sized infinite canvas
drawing program. Supporting *both* vector AND raster layers mixed in.

### NAT punchthrough for `net`

Go implementation https://github.com/smtucker/natpunch

### Hot reload

## Bugs

... :)

## History

### V version (legacy implementation)

W was implemented in V up until a self-hosted compiler replaced the V version.

The original V implementation is kept as the `git` tag `v-eol` (`git checkout v-eol`).

V maintained for W at https://github.com/larpon/v
V v0.5.0 553fc52ca5bbffec7233c729aa6753291ea42e67
VC hash e5adb92bcbc80689d80644028beac92b282e669e

V versions surrounding commit edd4a7129fa45c0bb5d5923b5b1a64cb5053ce46 was the time Alex (maintainer) started heavily
breaking the V project with massive amounts of AI written code resulting in, among other things, spytheman leaving
the project. Shortly after Leo stopped support for monitoring speed regressions (#fast / https://fast2.vlang.io/).
Commits started to contain stray, left-over files (some binary), and the CI broke quite often.

The changes also affected the W language test suite (in both speed and stability) for unknown reasons so for now we
use V at this commit.

If V still works for you, you should be able to build the legacy W compiler with:

```bash
v -gc none -o cmd/v0wlang cmd/wlang.v
```
