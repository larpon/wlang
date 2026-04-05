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
* Leave out map and array to start out with, implement when builtin enums, structs, methods, functions can be
  referenced.
* "Parse" out `$load`s on token level, replace with "missing-token-ID"-token, send to "open and lex" and merge
  in token stream, when done - OR open and merge directly?
* Strongly consider requiring a `fn main()` in *all* W programs, aka. no scripting mode (complicates everything).


## Ideas

### Parallel parsing

Parallel processing could be done by parsing top-level `$load` and `$import` statements in entry file(s),
resulting in a list of files for the *initial* compile - these could be processed in threads and
their `facts` merged somehow. Each file could be parsed for *all* top-level types via `p.parse_types`.
Then parse files normally, this ensures all types are known in a normal parse mode.

### A way to dump all types found in a program?

### Checker Remember TO DO

* Check + error for programs with only imports or loads (no actual statement)
* Check + error for empty files (whitespace tokens/default ignored parser tokens)

### Find a subtle way to show if code is running at compile time vs. run time...

Current: `-d code_what_time`
Confusing when debugging code execution ... maybe hint via `RT` and `CT` in debug output if possible

### Next up TODO

* Compile time `$error('error message')` for emitting a compile error
* Compile time `$error_ast('error message')` for emitting an AST error
* Compile time `$println('message')`
* Support runtime `eprintln()` and compile time `$eprintln()`
