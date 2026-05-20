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

### Better output for "V panic: [ERROR] The above tests failed" output

### A way to dump all types found in a program?

### Checker Remember TO DO

* Check + error for programs with only imports or loads (no actual statement)
* Check + error for empty files (whitespace tokens/default ignored parser tokens)

### Next up TODO

* use fixed size arrays for all shorter `in [...` usage cases
* comptime_top_level has *a lot* in common with the comptime walk functions they Should share logic somehow
* add tests that verify W can be built with all `-d ...` variants
* enforce wrapping of `$foreign` functions (e.g. `fn SDL_Init(flags u32) bool $foreign libsdl` -> `error: foreign functions like "SDL_Init" can only be used in the file they are declared. Make a W wrapper of the function to use it outside the file`)
* module (`$import`) level "`pub`" modifiers:
```v
// mod/mod.v
fn -private() int {}
fn public() int {}
fn (s St) -private() int {}
fn (s St) public() int {}
```
* access context in builtin and e.g. `mem`
* fixed size array syntax `$[1, 2, 3]` ?
* formatter
* consider `push-context` (kebab if builtin command)
* docs generator

* Make sanity checks for orphaned AST nodes (likely happening during CAT comptime/rewrites).

* Make sanity checks for this: "
// .<ident> (enum field shorthand, e.g. `.circle`)
// NOTE: This expression type is replaced/rewritten to MemberExpr in the CAT when the type has been resolved.
// So this node should never be present in a fully resolved AST.
pub struct EnumValueExpr
"

* Lots of tests uses `$if @os.linux {` for comptime tests which is not good on future platforms, it should be other
  deterministic `-d` flags or done in `_linux.` type files

### Fixed sized arrays

* Everything related to fixed size arrays should be known or be able to be evaluated at compile time.
* Fixed size array should be pure stack based (no heap allocation involved whatsoever).
* Fixed size arrays should always end up as fully resolved AST nodes.
* Fixed size arrays have their own type in the type system with the element type and `len`.
* Fixed sized array can be a Deferred type that resolves fully in the Cat.
* Constant element access in fixed size arrays (`fa[0]`) should be rewritten in Cat to result in an AST constant.
* Runtime element access in fixed size arrays (`fa[<runtime var>]`) should be handled dynamically.
* `[]<Type>{}` -> `[]` is ALWAYS dynamic, `[<expr>]<Type>` -> `[<expr>]` is ALWAYS fixed size.
* NOTE: Maps are/will be `#[<Type>]<Type>{}`.

```w
  // declaration / initialization
  fa := [5]int{}              // zero-initialized
  fa := [5]int{init: -1}      // all elements = -1, NOTE: parser should look for an explicit "init" token.
  fa := [5]int{1, 2, 3, 4, 5} // explicit values
  gg :: 3
  fab :: [5]int{1 + 1, 2 - 1, 0 + 3, 4 + gg, 5} // const compile-time expressions
  assert fab[0] == 2
  assert fab[3] == 7
  // fa := [5]int{cap: 5} // <-- compile error
  // fa := [5]int{len: 5} // <-- compile error

  // ---

  // with W's type-hint syntax
  fa :[5]int: [1, 2, 3, 4, 5] // NOTE: only place `[<expr>, ...]` is allowed for fixed size arrays
  assert fa.len == 5
  assert fa[0] == 1
  assert fa[1] == 2
  assert fa[2] == 3
  assert fa[3] == 4
  assert fa[4] == 5
  // fa[5] == 6 // <-- compile-time error

  // ---

  // compile-time size from a constant
  ne :: 5
  fa := [ne]int{}
  assert fa.len == 5

  // ---

  // compile-time size from a constant expression
  ne :: 5
  fa := [ne + 1]int{}
  assert fa.len == 6

  // ---

  // compile-time size from a comptime run constant expression
  fn elements() u8 { return 4 }
  ne :: $run elements()
  fa := [ne + 1]int{}
  assert fa.len == 5
  // fa[10] = 60 // <-- compile-time error
  // fa[12] == 60 // <-- compile-time error

  // ---

  // function signatures / return types
  fn sum(xs [5]int) int { ... }
  fn make() [5]int { return [5]int{} }

  // ---

  // user method signatures
  fn (fs [5]int) sum() int { ... }
  fn (fs [5]int) make() [5]int { return [5]int{} }

  // ---

  // pointer to a fixed array (avoids copying)
  p := &[5]int{1, 2, 3, 4, 5}
  fn fill(p &[5]int) { ... }

  // ---

  // typed in struct fields
  fn determine_moons() u8 { return 2 }
  moons :: $run determine_moons()

  struct Planet {
    in_solar_system bool
    moons_1 [moons]f64 // zero/default value initialized
    moons_2 [moons]f64 = [moons]f64{init: -1.0} // initialized via `init:`
  }

  // ---

  // type itself in aliases / nested arrays
  alias Row :: [8]u8
  alias RowCol :: [8]Row
  grid1 := RowCol{}
  assert grid1[1][1] == 0
  grid2 := [4][4]int{}

  // ---

  // dynamic array of fixed size arrays
  arr := [][4]f32{}
  arr << [4]f32{} // 0.0, 0.0, 0.0, 0.0
  arr << [4]f32{1.0, 2.0, 3.0, 4.0}

  // ---

  // typed at compile-time (via Deferred)
  fn elements() u8 { return 2 }
  ne :: $run elements()
  fn (fs [ne]int) make() [ne]int { return [ne]int{} }
  // fn (fs [ne]int) make() [ne]int { return [ne]int{1, 2, 3} } // <-- comptime error only if the amount of values exceeds `ne`

  // ---

  // typed from compile time `@`
  ne :: $if @os.linux { 2 } $else { 3 }
  fn (fs [ne]int) make() [ne]int { return [ne]int{} }

  // ---

  // typed from compile time constants from command line `-d` (only `@d.X` integer types allowed, error otherwise)
  fn (fs [@d.fixed_size_array]int) sum() int { for i in 0..@d.fixed_size_array { ... } ... }

```

Key properties to lock down:
  - .len is a compile-time constant
  - Out-of-bounds with a const index is a compile error; with a runtime index it traps (matching dynamic arrays)
  - Fixed arrays are value types - assignment/parameter passing copies; use &[N]T for reference semantics
  - No push/pop/insert/delete methods (those stay on dynamic array)
