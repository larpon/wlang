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

* fixed size array syntax `$[1, 2, 3]` ?
* module (`$import`) level "`pub`" modifiers:
```v
// mod/mod.v
fn -private() int {}
fn public() int {}
fn (s St) -private() int {}
fn (s St) public() int {}
```

### Better output for "V panic: [ERROR] The above tests failed" output

### A way to dump all types found in a program?

### Checker Remember TO DO

* Check + error for programs with only imports or loads (no actual statement)
* Check + error for empty files (whitespace tokens/default ignored parser tokens)

### Strings

1. any function that allocates memory, like string.substr must take an Allocator as trailing struct `..., allocator: x`
2. those (e.g. substr) must then use `allocator` if provided, or fall back to context.allocator ?
3. ???
4. Profit

### Next up TODO

* delete_indicies is unused??
* use fixed size arrays for all shorter `in [...` usage cases
* comptime_top_level has *a lot* in common with the comptime walk functions they Should share logic somehow
* add tests that verify W can be built with all `-d ...` variants
* enforce wrapping of `$foreign` functions (e.g. `fn SDL_Init(flags u32) bool $foreign libsdl` -> `error: foreign functions like "SDL_Init" can only be used in the file they are declared. Make a W wrapper of the function to use it outside the file`)
* formatter
* consider `push-context` (kebab if multi word builtin command)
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
