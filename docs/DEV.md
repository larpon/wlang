# NOTES

## V version

V maintained for W at https://github.com/larpon/v
V v0.5.0 553fc52ca5bbffec7233c729aa6753291ea42e67
VC hash e5adb92bcbc80689d80644028beac92b282e669e

V versions surrounding commit edd4a7129fa45c0bb5d5923b5b1a64cb5053ce46 was the time Alex (maintainer) started heavily
breaking the V project with massive amounts of AI written code resulting in, among other things, spytheman leaving
the project. Shortly after Leo stopped support for monitoring speed regressions (#fast / https://fast2.vlang.io/).
Commits started to contain stray, left-over files (some binary), and the CI broke quite often.

The changes also affected the W language test suite (in both speed and stability) for unknown reasons so for now we
use V at this commit.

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

## Find a simple way to check for VM / C leaks

NOTE: Only an issue with the V implementation

W programs in `tests/leak` that leaked memory (at commit 13367881c061) when run with a `cmd/wlang` built with:
* `v -gc none -o cmd/wlang_leak_check cmd/wlang.v`
* `v -gc none -o cmd/wlang_leak_prod_check -prod cmd/wlang.v`

And then observing memory stats with each W file process in `tests/leak/`, for example:
* cmd/wlang_leak_check           run tests/leak/leak_sdl_gameplay.w
* cmd/wlang_leak_check      -b c run tests/leak/leak_sdl_gameplay.w
* cmd/wlang_leak_prod_check      run tests/leak/leak_sdl_gameplay.w
* cmd/wlang_leak_prod_check -b c run tests/leak/leak_sdl_gameplay.w

The problem is that the V implementation leaks when VM is compiling/executing etc. so it is hard
to get exact measurements for the `run` only...
Also note that it is only the VM `run` that leaks, while C backend has zero leaks - but it is not tested :(
Last known good commit is 5bc1a756b204 (the goal is to keep master leak free via test suite)
Last known bad commit is 13367881c061

*sigh*

## Formatter

Try to remember that fixes to Expr/Stmt `pos`(itions) should maybe be fixed in the parser since error message underlines
are not fully checked/wrong so they may benefit from the change. If they do not benefit/get more precise, however, it
should be fixed in `fmt`.

## Ongoing

* C backend get c_w_c_vs_vm_ignore_file list down
* ensure tests using @DIR instead of @VMODROOT makes sense
* use fixed size arrays for all shorter `in [...` usage cases

## Next up TODO

* the `for x in <fixed array>` desugar registers the temp as a dynamic array?
* `__new_lazy_arena` returned `&Arena` over a *local*? only work because the VM secretly heap-allocates `&local`?
* CAT passes a fixed array where `[]T` is declared the C backend builds a special view for that - but for what? varargs?
* `$T` support in `$run` -> generic `sort` function ...
* Require `global` keyword for top level `var := ...`?? They are hard to spot...
* move `fn in_range(p usize, base usize, cap u64) bool` ... to `mem` module?
* remove facts.stats.all_imports it is not much in use anymore, or?...
* VM performance suffers due to `context` deep copy, even for functions that never use/write context
  but the VM must work the same as e.g. C's "context by value" (`tests/vm/context_by_value.w`).
* A faster ("less string based") scope / scope_id system ...
* comptime_top_level has *a lot* in common with the comptime walk functions they Should share logic somehow
* add tests that verify W can be built with all `-d ...` variants
* enforce wrapping of `$foreign` functions (e.g. `fn SDL_Init(flags u32) bool $foreign libsdl` -> `error: foreign functions like "SDL_Init" can only be used in the file they are declared. Make a W wrapper of the function to use it outside the file`)
* consider `push-context` (kebab if multi word builtin command)
* docs generator
* Make sanity checks for orphaned AST nodes (likely happening during CAT comptime/rewrites).
* Lots of tests uses `$if @os.linux {` for comptime tests which is not good on future platforms, it should be other
  deterministic `-d` flags or done in `_linux.` type files
* Many (Cat) methods validate id inputs, first thing like:
  ```w
    if expr_id == ast.c_nothing {
        return
    }
  ```
  or
  ```w
    if stmt !is ast.BlockStmt {
        return none
    }
  ```
  Where the caller should have checked before calling. They should ideally be `assert`s so the checks has no runtime
  cost in prod builds and the burden must be laid on call sites to call methods correctly.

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

Running 2 full test-suites in parallel (2 terminal sessions):
Terminal/tab 1: `VFLAGS="-gc none" v test .`
Terminal/tab 2: `v test .`

NOTE: they have only occurred in the `-gc none` runs so far

Can yield:
```
FAIL  [45/99] C:  2222.5 ms, R:   316.277 ms /home/user/Projects/vdev/w/tests/vm/vm_test.v
[INFO] running /home/user/Projects/vdev/w/tests/vm/pointer_index_read_script_mode.w
...
[INFO] running /home/user/Projects/vdev/w/tests/vm/if_expr_nested_in_branches.w
0x7fb0f1f8b252: at ???: RUNTIME ERROR: invalid memory access
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:14411: by builtin__array_ensure_cap
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:14666: by builtin__array_push
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:52156: by main__NormalTestRunner_assert_pass
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:28498: by w__facts__ScopeKey_pop
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:29298: by w__facts__Facts_scope_leave
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:40214: by w__parser__Parser_block_stmt
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:40398: by w__parser__Parser_if_expr
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:38491: by w__parser__if_prefix_expr
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:38316: by w__parser__Parser_expr
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:40315: by w__parser__Parser_decl_stmt
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:39958: by w__parser__Parser_stmt
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:40204: by w__parser__Parser_block_stmt
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:39130: by w__parser__fn_expr
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:38788: by w__parser__Parser_fn_expr
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:41014: by w__parser__Parser_fn_decl
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:39974: by w__parser__Parser_stmt
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:39894: by w__parser__Parser_parse
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:51987: by w__code__compile
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:51908: by w__code__interpret
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:52217: by main__run
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:52260: by main__run_cb
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:38063: by w__util__sync_run
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:38036: by w__util__async_run
/dev/shm/tsession_7fba4c58b740_01KT9HN407KAA3CC5W4X31CWD2/vm_test.01KT9HNE1XK00Z092PS8BGP7VP.tmp.c:29853: by sync__pool__process_in_thread
 OK    [46/99] C:  3275.2 ms, R:    20.456 ms /home/user/Projects/vdev/w/tests/types/types_top_level_reverse_order_var_ref_chain_test.v
 OK    [47/99] C:  1701.2 ms, R:     7.847 ms /home/user/Projects/vdev/w/tests/vm_boolean_array_eq_test.v
 OK    [48/99] C:  2252.0 ms, R:   208.727 ms /home/user/Projects/vdev/w/tests/vm_array_primitive_test.v
```

Another:

```
[INFO] running /home/user/Projects/vdev/w/tests/vm/for_in_array_nested_array_literal_fn.w
0x7f0ad7d8b286: at ???: RUNTIME ERROR: invalid memory access
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:14411: by builtin__array_ensure_cap
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:14666: by builtin__array_push
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:52156: by main__NormalTestRunner_assert_pass
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:29693: by w__facts__Scope_insert
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:51062: by w__cat__Cat_register_fn_expr
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:50148: by w__cat__Cat_resolve_types_in
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:42518: by w__cat__Cat_prepare
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:42214: by w__cat__Cat_finalize
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:52004: by w__code__compile
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:51908: by w__code__interpret
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:52217: by main__run
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:52260: by main__run_cb
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:38063: by w__util__sync_run
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:38036: by w__util__async_run
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:29853: by sync__pool__process_in_thread
/dev/shm/tsession_7f98c9445740_01KT9J9X7PGAM47WSTTD3MWP7V/vm_test.01KT9JA54Z0G5RJN2R8PZ06SKY.tmp.c:11422: by sync__pool__process_in_thread_thread_wrapper
0x7f0ad7c981b9: by ???
0x7f0ad7d1d21c: by ???
```

### vm_test fails *sometimes* (but consistently on the `archive_lha_memory_write_and_read.w`)

```
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:42565: at w__vm__Memory_gc_mark_children: RUNTIME ERROR: invalid memory access
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:42558: by w__vm__Memory_gc_mark
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45122: by w__vm__VM_gc_pass
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45768: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45452: by w__vm__VM_call_value
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:45562: by w__vm__VM_execute
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:15982: by w__code__interpret
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:16359: by main__run
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:15143: by anon_fn_ade4bf472f9aa8c3_string__string_1065
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:46913: by w__util__spawn_jobs
/dev/shm/tsession_7f7e31acf740_01M0FX0R8R6Y8W1Z2P6955B7EB/vm_test.01M0FX1KDMNVZG7DVSNHCMF4DD.tmp.c:16436: by main__test_vm
196418
[ERROR] /home/lmp/Projects/vdev/w/tests/vm/archive_lha_memory_write_and_read.w:
<child produced no result (crashed?)>
V panic: [ERROR] The above tests failed
 v hash:
    pid: 0x6c2f
    tid: 0x6c2f
```

also shows up in rare cases in serialize_test:
```
--- wbc RUN failures ---
tests/vm/archive_lha_memory_write_and_read.w
    child produced no result (crashed?)
/home/lmp/Projects/vdev/w/tests/wbc/serialize_test.v:520: ✗ fn test_wbc_save_and_load_all_w_files
   > assert run_failures.len == 0, 'wbc run failed on ${run_failures.len} files (see above)'
     Left value (len: 1): `1`
    Right value (len: 1): `0`
        Message: wbc run failed on 1 files (see above)
--------------------------------------------------------------------------------------------------------------------------------------------
To reproduce just failure 1 run:    '/home/lmp/Projects/v/v'  '/home/lmp/Projects/vdev/w/tests/wbc/serialize_test.v'
VFLAGS was: "-gc none"
```
