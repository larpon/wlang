# NOTES

## V version
V v0.5.0 edd4a7129fa45c0bb5d5923b5b1a64cb5053ce46

## Ideas

### Parallel parsing

Parallel processing could be done by parsing top-level `$load` and `$import` statements in entry file(s),
resulting in a list of files for the *initial* compile - these could be processed in threads and
their `facts` merged somehow. Each file could be parsed for *all* top-level types via `p.parse_types`.
Then parse files normally, this ensures all types are known in a normal parse mode.

### A way to dump all types found in a program?

### Checker Remember TO DO

* Check for programs with only imports or loads (no actual statement)
* Check for empty files

### Find a subtle way to show if code is running at compile time vs. run time...

Current: `-d code_what_time`
Confusing when debugging code execution ... maybe hint via `RT` and `CT` in debug output if possible

### Next up TODO

* `&&` args/type see TODO in "examples/sdl_comptime_click_game.w"
* Compile time `$error('error message')` for emitting a compile error
* Compile time `$error_ast('error message')` for emitting an AST error
* Compile time `$println('message')`
* Support runtime `eprintln()` and compile time `$eprintln()`

### Weird stuff

```bash
v run cmd/w.v tests/vm/comptime_const_use_in_run_fn_expr.__TODO__w
```

