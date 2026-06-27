# NOTES

## V version
V v0.5.0 edd4a7129fa45c0bb5d5923b5b1a64cb5053ce46
VC hash e5adb92bcbc80689d80644028beac92b282e669e

V versions surrounding the above commit was the time Alex (maintainer) started heavily breaking the V project with
massive amounts of AI written code resulting in, among other things, spytheman leaving the project.
Shortly after Leo stopped support for monitoring speed regressions (#fast / https://fast2.vlang.io/).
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

Use `alias Alias = i32` for.. well... type aliases
Use `sumtype Type = Alias | u8 | &Type` for sum types?

## Ideas

* module (`$import`) level "`pub`" modifiers:
```v
// mod/mod.v
fn -private() int {}
fn public() int {}
fn (s St) -private() int {}
fn (s St) public() int {}
```

* a test-case / program reducer (https://tratt.net/laurie/blog/2026/test_case_reducers_are_underappreciated_debugging_tools.html)

### A way to dump all types found in a program?

### Checker Remember TO DO

* Check + error for programs with only imports or loads (no actual statement)
* Check + error for empty files (whitespace tokens/default ignored parser tokens)

### Strings

Port V's string interpolation syntax 1:1 to W via StringInterLiteral and StringInter and StringInterFormat.
Also make `'mon' + 'key'` syntax a checker error, some tests will have to be ported to the new syntax.

Interpolation of all const strings (that does all const captures) (e.g. `a :: 'mon'; b :: 'key'; c :: '${a}${b}'; c == 'monkey'`) should result in a BasicLit `string` node at compile time,
otherwise it is a runtime operation.
There's some existing string inter tests that also should pass. use "StringInterLitExpr"
runtime string interpolation should not be done in the VM. add a CAT rewrite/desugar solution (is it problematic?, memory/leaks or other concerns?)

## Find a simple way to check for VM / C leaks

W programs in `tests/leak` that leaked memory (at commit 13367881c061) when run with a `cmd/w` built with:
* `v -gc none -o cmd/w_leak_check cmd/w.v`
* `v -gc none -o cmd/w_leak_prod_check -prod cmd/w.v`

And then observing memory stats with each W file process in `tests/leak/`, for example:
* cmd/w_leak_check           run tests/leak/leak_sdl_gameplay.w
* cmd/w_leak_check      -b c run tests/leak/leak_sdl_gameplay.w
* cmd/w_leak_prod_check      run tests/leak/leak_sdl_gameplay.w
* cmd/w_leak_prod_check -b c run tests/leak/leak_sdl_gameplay.w

The problem is that the V implementation leaks when VM is compiling/executing etc. so it is hard
to get exact measurements for the `run` only...
Also note that it is only the VM `run` that leaks, while C backend has zero leaks - but it is not tested :(
Last known good commit is 5bc1a756b204 (the goal is to keep master leak free via test suite)
Last known bad commit is 13367881c061

*sigh*

## Fix excessive test outputs when vm_test.v fails:
```
1 heap_mem:
nil
2 heap_mem:
7f5e7c1fe010
nil
1 heap_mem:
... etc. ...
```

## Next up TODO

* C backend get c_known_diff list down
* w fmt -w is not working for sdl_brick_breaker anymore... make it part of formatter tests...
* Reconsider the context not passed by reference in the CAT? It need all that dumb `ensure_context_clone` crap..
* Let CAT rewrites always pass array and map by-reference to avoid duplicate work in VM / C transpiler?
* A faster ("less string based") scope / scope_id system ...
* rename `cmd/w.v` / `cmd/w` to `cmd/wlang`
* use fixed size arrays for all shorter `in [...` usage cases
* comptime_top_level has *a lot* in common with the comptime walk functions they Should share logic somehow
* add tests that verify W can be built with all `-d ...` variants
* enforce wrapping of `$foreign` functions (e.g. `fn SDL_Init(flags u32) bool $foreign libsdl` -> `error: foreign functions like "SDL_Init" can only be used in the file they are declared. Make a W wrapper of the function to use it outside the file`)
* consider `push-context` (kebab if multi word builtin command)
* docs generator
* Struct spread/copy: `In{ ...x; change: <expr> }`
* fix lots of tests using @DIR - use @VMODROOT instead
* Make sanity checks for orphaned AST nodes (likely happening during CAT comptime/rewrites).

* Make sanity checks for this: "
// .<ident> (enum field shorthand, e.g. `.circle`)
// NOTE: This expression type is replaced/rewritten to MemberExpr in the CAT when the type has been resolved.
// So this node should never be present in a fully resolved AST.
pub struct EnumValueExpr
"
* String interpolation via `'${var}'`, forbid `'mon' + 'key'`
* Lots of tests uses `$if @os.linux {` for comptime tests which is not good on future platforms, it should be other
  deterministic `-d` flags or done in `_linux.` type files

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
