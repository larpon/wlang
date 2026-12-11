# W Documentation

## Introduction

W is still WIP (work in progress).

W is a fairly small programming language inspired by Monkey, Go, V and Jai. W programs can be run
via a bytecode virtual machine, a C (C99) backend (transpiles W to C, then that C is compiled by
a C compiler), the `jit` backend or `wasm` backend (WASI preview1 WebAssembly module).

W is manually memory managed. There is no garbage collector, which means *you* decide when memory
is freed. To make this easy, every function has access to an implicit `context` that carries a
default allocator (see [Memory management](#memory-management)).

Files ending in `.w` is considered W source code.

W is implemented in W.
W is bootstrapped from a C source code seed file (see [wlang-seed](https://github.com/larpon/wlang-seed)).
So to build the stage0/w0 compiler you'll need a working C (C99) compatible compiler and libffi.

W was originally implemented in V (`git` tag `v-eol`).

This document tries to describe the language as it works in this very moment. Some things may
unfortunately get out of sync once in a while so please let the W developer team know if anything
is not working as described.

## Hello World

```w
println('Hello, World!')
```

Save it as `hello.w` and run it:

```bash
wlang run hello.w
```

or ... run it directly from a string:

```bash
wlang -e 'println("Hello, World!")'
```

A W file may be a *script* ("a list of statements") or it may define a `fn main()` that runs
as the *program* point:

```w
fn main() {
	println('Hello, World!')
}
```

Script code must be ordered so things are declared before they are used.
Program code does not have this limitation.

## Running W programs

Build the W `wlang` compiler:

```bash
make
```

Then:

```bash
# Run a file (the `run` subcommand is required for files)
wlang run path/to/file.w

# Run a file with arguments
wlang run path/to/file.w arg1 arg2

# Run (evaluate) a code string
wlang run '<W code>'
# .. same as
wlang -e '<W code>'

# Pass compile time defines (W flags go before `run`)
wlang -d flag run path/to/file.w
wlang -d key=value run path/to/file.w

# Do a production build. Optimized C, `assert` statements removed...
wlang -prod -o path/to/binary path/to/file.w

# Build without array and fixed array bounds checks
wlang -no-bounds-checking -o path/to/binary path/to/file.w

# Add flags to the C build
wlang -cflags -I/opt/include -ldflags -lm -b c run path/to/file.w

# Print the C compiler commands of the C build
wlang -show-cc -o path/to/binary path/to/file.w

# Build a shared library (no C `main`, see also "Exporting W functions to C")
wlang -shared -o path/to/libx.so path/to/file.w

# Run file via machine code compiled in memory (amd64 Linux, macOS and Windows, 32-bit ARM Linux)
wlang -b jit run path/to/file.w
```

The `jit` backend compiles to native machine code so no C compiler is needed.
NOTE: artifacts passed to `-o` builds with the C backend, except `.wasm`.

```bash
# Write a WebAssembly module (WASI preview1) `-o x.wasm` implicitly choose `wasm` backend
wlang -o path/to/file.wasm path/to/file.w

# Run it. (`run` uses `node`)
wlang -b wasm run path/to/file.w
wasmtime path/to/file.wasm
```

The WASM module imports `wasi_snapshot_preview1` and exports `memory` and `_start`.
Currently WASM modules has no thread (`spawn`) support, no C callbacks, and no other C libraries.
Compile time code runs on the host (like it does with cross builds).

## Dot w files (`.w`)

The "dot w" file is a special file named `.w`. `.w` files are usually located next W input.
(usually in the directory of the main input W source, or next to the input file).
`.w` is itself W source code - but it differs in that the code is never executed.
It is thus very useful, for developers and users, to use as, for example, configuration of a compile.
The `.w` is semi-standardized, but can contain any valid W code - which can be queried programmatically.
The semi-standard part is one `DotW{...}` value, its fields are in `w.dotw.DotW`:

```w dotw
// .w
w :: DotW{
	w_flags: WFlags{
		all:  ['-d', 'gfx_backend=gl'] // -> overridden by `W_FLAGS`, which is -> overridden by compiler flags
		prod: ['-d', 'release'] // only used by `-prod` builds, after all other flags
		os:   #{
			// only used by `-os <key>` builds, after `all`
			'wasm32_emcc': ['-ldflags', '-sSINGLE_FILE=1']
			'windows': ['-d', 'gfx_backend=vulkan']
		}
	}
	app:     App{
		name:    'Dogfight'
		id:      'org.example.dogfight'
		version: '1.0.0'
		icon:    './art/icon.png' // relative to the `.w` file
	}
}
```

**NOTE** `os` flags can not contain `-os`, use `W_FLAGS` or `all` instead.

The `app` field is used by W's internal app builder. Other declarations, like the section `android :: Android{...}`,
are read and validated by whatever tools use those specific entries.

All values for a semi-standard entry (including custom ones) MUST be literals,
since the code of a `.w` file is never run - this includes string interpolation code.

The exact standard is not yet set in stone.

### Querying W code programmatically

See the `w.ast.query` module.

## Comments

W has both line and block comments:

```w
// This is a comment.
x := 1 // It can sit after code too.
/* This is also a comment /* nested blocks are supported also */ */
```

## Writing Documentation

Documenting W code is very similar to how Go does things.

Documentation for each function/type/const must be placed right before the declaration:

```w
// clearall clears all bits in the array `a`.
fn clearall(a []int) {
	// ...
}
```

The comment must start with the name of the definition.

Sometimes one line is not enough to explain what a function does, in which case comments should
span to the documented function using single line comments:

```v
// copy_all recursively copies all elements of the array by their value,
// if `dupes` is false all duplicate values are eliminated in the process.
fn copy_all(dupes bool) {
	// ...
}
```

By convention it is preferred that all W comments are written in *present tense*.

## Functions

A function is declared with `fn`, a name, a parameter list and an optional return type. A parameter
is written as `<name> <type>`. If there is no return type, the function returns nothing ("void").

```w
fn add(a int, b int) int {
	return a + b
}

fn greet(name string) {
	println('Hello, ${name}')
}
```

A function with no `return` value just runs to its end.

W functions return a single value.

### Methods

A method is a function with a receiver written in parentheses before the name. A value receiver gets
a copy. A reference receiver (`&Type`) gets a pointer, so changes through it affect the original.

There is usually _very few_ cases where you should be passing a receiver by-value...

When you call a method with dot syntax, the receiver is passed for you:

```w
struct Point {
	x int
	y int
}

// pass-by-value receiver. Works on a copy
fn (p Point) sum() int {
	return p.x + p.y
}

// pass-by-reference receiver. Mutates the original
fn (p &Point) set_x(x int) {
	p.x = x
}

p := &Point{x: 1, y: 2}
p.set_x(10)
println(p.sum().str()) // 12
```

### Functions as values

Functions are (constant) values. You can store one in a variable or pass it to another function.

```w
twice :: fn(f fn () int) int {
	return f() * 2
}

five :: fn() int {
	return 5
}

println(twice(five).str()) // 10
```


### Closures

**IMPORTANT**: Closures are *experimental* in W. They are pretty well supported but may still be removed from the
language in the future. They have limitations on certain archs and targets.

A closure captures variables via `[...]` syntax. Captured variables are by-value *unless* passed as by-reference `&`:

```w
fn new_adder(n int) fn (int) int {
	// `n` is captured by-value
	return fn [n](x int) int {
		return x + n
	}
}

add_2 :: new_adder(2)
println(add_2(3).str()) // 5
```

```w
fn main() {
	total := 0

	add := fn [&total](n int) {
		// `total` is captured by-reference
		total += n
	}

	add(2)
	add(3)
	println(total.str()) // 5
}
```

Closures are not freed automatically in W. Use `f.free()` to free associated closure data.
**PITFALL** calling `f` after a `f.free()` and calling `f.free()` > 1 will panic the program.

Calling `free()` of a normal function or method (that does not capture) does nothing...

```w
fn new_adder(n int) fn (int) int {
	return fn [n](x int) int {
		return x + n
	}
}

add_2 := new_adder(2)
println(add_2(3).str()) // 5
add_2.free()
```

### Variadic functions

A parameter written as `<name> ...<type>` is *variadic*.
A function taking a *variadic* parameter allows a caller of the function to pass zero or more arguments of
type `<type` and the function then receives them as an (immutable) array.

```w
fn sum(nums ...int) int {
	total := 0
	for n in nums {
		total = total + n
	}
	return total
}

sum(1, 2, 3) // 6
sum(10) // 10
sum() // 0
```

Inside the function body, the variadic behaves like an array: `nums.len`, `nums[i]` and `for x in nums` all work.
Variadics have some differences from normal arrays though:
They are always **read-only**, which means you can not, for example, `<<` (push) to them,
and can not call `pop`/`insert`/`delete` on them etc.

The reason is that W collects the arguments into a semi-magic fixed-size array to avoid heap allocations,
so a variadic becomes a borrowed "view", not a real array.

A function may have only one variadic parameter, but it does not have to be the last one.
Parameters after the variadic bind from *the end*:

```w
fn between(xs ...int, last int) int {
	// `xs` is variadic, last is a normal parameter
	s := last
	for x in xs {
		s = s + x
	}
	return s
}

between(1, 2, 3, 1000) // xs = [1, 2, 3], last = 1000 -> 1006
```

This allows for trailing struct syntax (incl. `@[params]`) to work.
So, for example, `mem.Allocator` after a variadic is still optional, defaulting to `context.@allocator` when
omitted (see [Memory management](#memory-management)):

```w
// builtin `pub fn join(parts ...string, a mem.Allocator) string`
join('a', 'b') // `a` defaults to `context.@allocator`
join('a', 'b', context.temp_allocator) // `a` is `context.temp_allocator`
```

A trailing `@[params]` struct after the variadic is filled by named arguments, or takes its field
defaults when omitted (see [Attributes](#attributes)):

```w
@[params]
struct Opts {
	base int
	mult int = 1
}

fn scaled(xs ...int, opts Opts) int {
	s := opts.base
	for x in xs {
		s = s + x * opts.mult
	}
	return s
}

scaled(1, 2, 3, base: 100, mult: 2) // xs = [1, 2, 3], opts = {100, 2} -> 112
scaled(1, 2, 3) // opts uses defaults {0, 1}       -> 6
```

### Function attributes

W supports attributes above function and method definitions.

For example, `@[noreturn]` marks a function that never returns (like `panic` or `exit`).
It has no return type and no `return` statements:

```w
@[noreturn]
fn fail(msg string) {
	eprintln(msg)
	exit(1)
}

fn find(xs []int, x int) !int {
	for i, v in xs {
		if v == x {
			return i
		}
	}
	return error('not found')
}

at := find([1, 2, 3], 2) or { fail('no 2') }
```

## Variables

W has two simple declaration forms:

- `:=` declares a *mutable* variable you can reassign later.
- `::` declares an *immutable* constant. Its value is fixed and known at compile time.

```w
x := 10 // variable
x = 20 // reassign with =

pi :: 3.14 // constant, cannot be reassigned
// pi = 2.21 // ERROR
```

You can give an explicit type by putting it between two colons:

```w
struct Xyz {
	xyz int
}

count :u8: 1
ptr :&Xyz: nil
flag :bool: true
```

... or via casts:

```w
count :: u8(1)
```


This `name :type: value` form is how you tell W what type a literal or variable is when W cannot guess it, for example when
assigning `nil` to a pointer.

## Types

### Primitive types

```
bool

string  rune

i8  i16  i32  i64  int  isize
u8  u16  u32  u64  usize  char

f32  f64
```

`int` is the default integer type. `char` is an unsigned 8-bit byte type used mostly with C
functions. `isize`/`usize` are pointer sized integers.

You convert between types with a function style cast, `Type(value)`:

```w
a := 65
b := u8(a)
c := f64(a)
d := i16(-1)
```

Casting a float to an integer truncates toward zero.

### Numeric promotion

A number is promoted automatically if it fit into the data range of the target.
The promotions are:

```
   i8 → i16 → int → i64
                  ↘     ↘
                    f32 → f64
                  ↗     ↗
   u8 → u16 → u32 → u64 ⬎
      ↘     ↘     ↘      ptr
   i8 → i16 → int → i64 ⬏
```

So `int` promotes to `i64` or `f64`, but *not* to `u32` (risk of losing the sign for negative values)
nor to `i16` (which `int` does not fit fully).

Anything else needs an explicit cast:

```w failcompile
fn use(i int) int {
	return i
}

x := f32(1.5)
use(x) // error: cannot use `f32` as `int` for parameter `i`
use(int(x)) // ok (but truncates to 1!)
```

In W you can not cast anything to, or from, `bool`. `bool` is not a number.
*Untyped literals* like `123` or `4.56` are not in the table since they have no type until one is needed,
so `take(1)` is fine, but `take(1.5)` is not.

Note that a `::` constant does take a type, so `flags :: 1 << 5` becomes `int` and need
e.g. `flags :: u32(1 << 5)` to fit a `u32` parameter.

### Numbers

Integer literals can use different bases and underscores for readability:

```w
dec := 1_000_000
hex := 0xff_ff // or 0xFFFF
oct := 0o17
bin := 0b1010
```

Floats support scientific notation:

```w
a := 1e6
b := 1.5e2
c := 2.5E+4
d := 1e-3
```

### Strings

A string is a sequence of bytes. String literals use single or double quotes. Both support escape
sequences (`\n`, `\t`, `\r`, `\v`, `\f`, `\\`, `\"`, `\'`, `\0`), the ESC byte shorthand `\e` (0x1b), and
hex byte escapes `\xHH` (1-2 hex digits, e.g. `\x1b`).

```w nofmt
a := 'hello'
b := "world"
c := 'line one\nline two'
```

`r` prefixed strings are "raw" strings. They keep their contents as it is written in the source code.
Raw strings has no escape sequences, no `${...}` interpolation and no postfix `@` allocation marker.

```w
re := r'\d+\.\d+' // `\d+\.\d+`, 8 bytes
t := r'${x}' // `${x}`, no interpolation
```

Strings are immutable. `s.len` gives the length (a `u32`), and `s.str` is the raw (C style,
NULL terminated) byte pointer.

Strings support `${...}` interpolation.

```w
n := 42
name := 'W'
println('the answer is ${n}, from ${name}') // the answer is 42, from W
println('next is ${n + 1}') // next is 43
println('upper: ${name.to_upper()}') // upper: W
```

A `${...}` can be any W expression.

In W, an interpolation requires allocation, by default this allocation is done via `context.@allocator`.
W will automatically free (via generated code) everything used to build the resulting string.

You can explicitly control the allocator used for the *resulting string* with the trailing postfix `@` syntax:

```w
$import mem

struct FD {
	id int = 1
}

fd :: FD{}
my_alloc := mem.default_allocator()

s := 'fd: ${fd}'@(my_alloc) // result allocated via `my_alloc` (can be freed via `my_alloc.free(s)`)
t := 'fd: ${fd}'@temp // syntax sugar for `@(context.temp_allocator)`
e := 'fd: ${fd}'@error // syntax sugar for `@(context.error_allocator)`
c := 'field ${fd.id}'@comptime // resolved to a single literal, no allocation at all
```

`@error` is meant for only error message of an `error(...)` value: `return error('bad fd: ${fd}'@error)`.
Both `context.temp_allocator` and `context.error_allocator` are memory arenas, but the temp arena is meant
to be `reset` freely, and the error messages are meant to stay available until someone has handled
the error.

`@comptime` requires every `${...}` part to be a literal or `::` constant
(incl. `$for` variable members like `f.name` and members in polymorphic bodies).
Anything else in a `'${...}'@comptime` is a compile error.
Using `@(<allocator>)` on a literal with no `${...}` parts returns a copy allocated by `<allocator>`.

**NOTE**: Be aware that, currently, code like: `println('${a}')` will leak the result.
A remedy is to interpolate to a variable and free it, or write `println('${a}'@temp)`.

W does not support concatenating strings with `+`.

Common string methods (some take a trailing allocator, see
[Memory management](#memory-management)):

```w
alloc := context.temp_allocator
s := 'Hello'
s.len // length in bytes (u32)
s.is_empty() // true if empty
s.at(0) // byte at index 0
s.int() // parse to int ('0x1A'.int() == 26)
s.index_u8(`l`) // index of a byte, or -1
s.contains_u8(`l`)
s.starts_with('He')
s.ends_with('lo')
s.substr(0, 3, alloc)
s.clone(alloc)
s.to_upper(alloc)
s.to_lower(alloc)
s.repeat(3, alloc)
```

For C interop there is a C string literal with a `c` prefix:

```w
p := c'/some/path'
```

### Runes

A `rune` is a Unicode code point. It is an alias for `u32`. Rune literals use backticks:

```w
r := `A`
e := `🎉`
r.length_in_bytes() // number of UTF-8 bytes
```

### `.str()` on values

Most builtin types have a `.str()` method that returns their string form, and integers also have
`.hex()`:

```w
(42).str() // '42'
true.str() // 'true'
u8(255).hex() // 'ff'
```

### Arrays

A dynamic array is written `[]Type{}`, or as a literal `[1, 2, 3]`:

```w
a := []int{}
a << 1 // push with <<
a << 2
println(a.len.str()) // 2
println(a[0].str()) // 1
```

The `[]Type{...}` form accepts optional keys `len`, `cap`, `init` and `@allocator`:

```w
b := []int{cap: 100, len: 10, init: 42}
c := []int{len: 4, @allocator: context.temp_allocator}
```

This reserves `cap`, sets the length to `len`, and fills the first `len` slots with `init` (or the
type's default value when `init` is left out). The `@allocator` key controls what allocator backs
the array memory (see [Memory management](#memory-management)).

Array methods:

```w
a := []int{}
x := 1
a << x // push value to a
a.insert(0, x) // insert at index, shift the rest right
a.delete(0) // remove at index, shift the rest left
last := a.pop() // remove and return the last element
a.len
a.cap
```

Fixed-size arrays are written `[N]Type{}` or `[1, 2, 3]` (if type hinted):

```w
fa := [5]int{init: -1}
fae :[4]int= [1, 2, 3, 4]
```

Arrays can nest:

```w
m := [[1, 2], [3, 4]]
m[0] << 99
```

### Maps

A map literal is `#{key: value}` and a map type is `#[Key]Value`:

```w
m := #{1: 10, 2: 20}
m[3] = 30 // insert / assign
println(m[1].str()) // 10
println(m.len.str())
m.delete(2) // remove a key
m.compact() // free memory of deleted keys. TODO: currently NOT safe to call in loops over `m` :(
assert 1 in m // key test
assert 5 !in m
m.clear() // clear the map. TODO: currently NOT safe to call in loops over `m` :(
```

An explicit empty map init `#[Key]Value{}` accepts an optional `@allocator` key that controls what
allocator backs the map memory (see [Memory management](#memory-management)):

```w
em := #[int]int{@allocator: context.temp_allocator}
```

`in` and `!in` are map key tests. They are used as a standalone expression (as above).

`in` / `!in` can also be used for testing if an array contains an element:

```w
assert 2 in [1, 2, 3]
a := ['aa', 'bb']
assert 'bb' in a
assert 'cc' !in a
```

Iterating maps in W requires *both* a key and a value variable. Use `_` for values you do not need.

```w
m := #{1: 'one', 2: 'two'}
for k, v in m {
	println('${k}: ${v}')
}
for _, v in m {
	// values only
	println(v)
}
for k, _ in m {
	// keys only
	println(k.str())
}
// for x in m { ... } // ERROR: both key and value are required
```

Iteration order is NOT guaranteed.

Keys are typically integers or strings. Maps can nest:

```w
mm := #{1: #{2: 3}}
println(mm[1][2].str()) // 3
```

## Module imports

Other modules are pulled in with the compile time `$import` syntax. You can `alias` the name or
import by relative path:

```w oksyntax
$import mem
$import math as mt
$import w.token
$import './mymod' as mymod

fn main() {
	println(mt.sqrt(16.0).str())
}
```

After importing, reach into a module with `module.name`.

W has no `module` or `package` support. Modules are defined on the filesystem as:
`module_name/module_name.w`

A nested `$import x.y` resolves to `modules/x/y/y.w` and members are accessed as `y.ident`.

## Access modifiers

Top level declarations are **private to their module by default**.
The `pub` prefix exports the declaration so other modules can reach it through `module.name`:

```w
pub fn add(a int, b int) int {
	return a + b // can be called from other modules
}

fn helper() int {
	return 1 // private, can only be accessed inside the module
}

pub struct Point {
	x int
	y int
}

pub enum Size {
	small
	big
}

pub alias Meters = int

pub max :: 100
```

`pub` goes before `fn`, `struct`, `union`, `enum`, `alias` and `::` / `:=` declarations
(and after `@[...]` attributes, if any).
Within a module everything is `pub`.
`pub` only controls access from *other* modules.

Accessing a symbol with no `pub` from another module is a compile error:

```w failcompile
$import mem

c := mem.__align_up(8, 16) // ERROR: `mem.__align_up` is private to module `mem`
```

Three rules to know:

- **`$foreign` declarations can never be `pub`.** A foreign (C) binding must stay inside the
  module that declare it. It can, however, be wrapped in a W function that is exported instead.
- **`@[foreign]` structs, unions and enums can never be `pub`.** in modules.
  Instead export an `alias` to it to the C type:

```w
@[foreign: libsdl]
struct SDL_Window {}

pub alias Window = SDL_Window
```

- **Builtins is a global prelude, not a module.** The declarations in `modules/builtin` are
  injected into the global scope and are reachable everywhere without `pub` or a module prefix.

## Statements and expressions

### if

`if` / `else if` / `else` work as you would expect:

```w
x := 5
if x > 10 {
	println('big')
} else if x > 0 {
	println('small')
} else {
	println('minus')
}
```

`if` is also an expression: the last value in the chosen block becomes its result.

```w
x := 5
label := if x > 0 { 'positive' } else { 'other' }
```

### match

`match` chooses a branch by value. It works as a statement and as an expression, and it can have an
`else` branch. A case can list several values separated by commas. For enums you can use the short
`.variant` form.

```w
s :: 'two'

n := match s {
	'one' { 1 }
	'two', 'three' { 23 }
	else { 0 }
}

enum Shape {
	circle
	rectangle
	triangle
}

shape :: Shape.circle

kind := match shape {
	.circle { 'round' }
	.rectangle { 'boxy' }
	else { 'other' }
}
```

### for

`for` is the only loop keyword. It has several forms:

```w
x := 0
sum := 0

// condition loop (like a `while`)
for x < 100 {
	x = x + 1
}

// C-style
for i := 0; i < 10; i = i + 1 {
	println(i.str())
}

// range (0,1,...,9), end is not inclusive:
for n in 0..10 {
	sum = sum + n
}
```

```w ignore
// iterate over an array (value, or index, value)
for v in arr { ... }
for i, v in arr { ... }
for _, v in arr { ... }

// iterate over the bytes (`u8`) of a string (index, value byte)
for b in s { ... }
for i, b in s { ... }

// iterate over a map
for k, v in m { ... }
for _, v in m { ... }
for k, _ in m { ... }

// infinite loop
for {
  if done { break }
}
```

`break` and `continue` work inside any loop. The `++` increment and compound assignments (`+=`,
`-=`, `*=`, `/=`, `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`) are available.

Loops can have labels, so `break <label>` and `continue <label>` can better control outer loops from
inner loops:

```w
outer: for i in 0..3 {
	for j in 0..3 {
		if j == 1 {
			continue outer
		}
		if i == 2 {
			break outer
		}
	}
}
```

### defer

A `defer` block execute at the end of the current scope block, including early `return`.
Inside loops `defer`s run at the end of every iteration (including if `break`ed or `continue`d).

`defer(fn)` blocks executes on function return/exit - if used in loops, defers stack up and execute in reverse order
on function return/exit.

Variables in `defer` blocks, inside inner scopes (e.g. in loops) contains the value the variable had at the point
in time of the end of the iteration scope.

Multiple `defer`s run in *reverse* order (LIFO / last in first out).

```w
fn work() {
	defer {
		println('cleanup runs last')
	}
	defer {
		println('cleanup runs first')
	}
	println('body')
}

fn timed() {
	$if @d.time_all {
		sw := time.new_stopwatch()
		// `defer` would run at the end of this `$if` block
		defer(fn) {
			println('timed took ${sw.elapsed()}')
		}
	}
	println('body')
}
```

```w
struct File {}

fn (f &File) close() {}

fn close_all(files []&File) {
	for f in files {
		defer(fn) { // closes every file at function exit, the last file first
			f.close()
		}
	}
}
```

Inside a `defer` or `defer(fn)` block of functions that returns a value, the value is available as `$returned`:

```w
fn double(x int) int {
	defer {
		println('returning ${$returned}')
	}
	return x + x
}
```

## Structs

A struct is a group of named fields. Fields can have default values.

```w
struct Point {
	x int
	y int = 10 // default value
}

a := Point{x: 1} // y defaults to 10
b := Point{x: 1, y: 2}
println(a.y.str()) // field access
a.x = 5 // field mutation (a must be a variable)

// Heap allocated structs use a `&` prefix (`&` returns a pointer):

p := &Point{x: 5, y: 6}
p.x = 7 // mutates through the pointer
```

By default the memory comes from `context.@allocator`. The `@allocator:` init key puts the struct
in memory of your choosing:

```w
struct Point {
	x int
	y int = 10 // default value
}

arena := mem.make_arena(cap: 4096)
p := &Point{x: 5, @allocator: arena.allocator()}
```

W supports *spreading* on struct initialization. An existing struct value of the same type, can be
*spread* with the `...` operator. Any field you do not set explicitly is copied from the spread
source. The spread must be the first entry, and its source must be a variable or a field:

```w ignore
st1 := St{f1: 1, f2: 2.0, f3: '3'}
st2 := St{...st1, f3: '3, but altered'} // f1 and f2 is copied from st1
```

Structs can refer to themselves through a reference field, which is how you build linked structures:

```w
struct Node {
	v    int
	next &Node
}

b := &Node{v: 2, next: nil}
a := &Node{v: 1, next: b}
println(a.next.v.str()) // 2
```

### Attributes

A struct marked `@[params]` can be passed to a function as loose named arguments, without writing
the struct braces:

```w
@[params]
struct Opts {
	width  int
	height int
}

fn make(o Opts) {}

make(width: 800, height: 600) // no Opts{...} needed
```

## Unions

A `union` looks like a struct but all of its fields share the same memory. Writing one field changes
the bytes the other fields read.

```w
union Number {
	i int
	f f32
	b u8
}

u := Number{i: 42}
u.f = 99 // overwrites the shared bytes
```

Unions can have methods, just like structs.

## Comparisons

Values can be compared with the `==`/`!=` operators.
Primitives, `string`, `rune`, enums and pointers compare by their values.
Structs, arrays, fixed arrays and maps compare *by their contents*.

W automatically inserts comparison code whenever `==`,`!=`,`<`,`>`,`<=` or `>=` is used, the
inserted code is calls to the functions defined in the `cmp` module.

```w
struct Point {
	x int
	y int
}

p1 := Point{x: 1, y: 2}
p2 := Point{x: 1, y: 2}
assert p1 == p2 // field values via cmp.eq
assert [1, 2] == [1, 2] // element values via cmp.eq
```

| Operand | `==` result | Notes |
|---|---|---|
| int/uint/float/bool/rune/char | value | floats (IEEE `NaN != NaN`, `+0.0 == -0.0`) |
| `string` | content compare | value |
| enum | field value | value |
| `&T`, `&void`, `nil` | address | no deref |
| fn / closure | value | |
| struct | fields, declaration order | |
| fixed array | element value | |
| dynamic array | `len` first, then element value | |
| map | `len`, then every key with equal value | order independent |
| union | compile error | define custom `fn (a &T) == (b &T) bool` |

A user operator method is used instead of the auto generated comparison if defined.
Operator methods should take exactly one parameter of the receiver's *reference* type and return `bool`:

```w
struct Point {
	x int
	y int
}

fn (a &Point) == (b &Point) bool {
	return a.x == b.x
}
```

| op | default | user override |
|---|---|---|
| `==` | `cmp.eq(a, b)` | `fn (a &T) == (b &T) bool` |
| `!=` | `!cmp.eq(a, b)` | `fn (a &T) != (b &T) bool` |
| `<` | error for non-primitive | `fn (a &T) < (b &T) bool` |
| `<=` | error for non-primitive | `fn (a &T) <= (b &T) bool` |
| `>` | error for non-primitive | `fn (a &T) > (b &T) bool` |
| `>=` | error for non-primitive | `fn (a &T) >= (b &T) bool` |

`cmp.lt`/`le`/`gt`/`ge` can be called explicitly (`$import cmp; cmp.lt(1, 2)`).

Operands on both sides must be of the same kind, otherwise it is a compile error:

```w failcompile
'a' == 1 // error
true == 1 // error
Color.red == Shape.box // error
&Pt == &int // error
1 == nil // error
```

Numbers of any type compare to each other:

```w
i32(-1) < u32(1) == true
```

Float constants compares only to integers if the float value is a whole number:

```w failcompile
n := 1
n == 1.0 // OK
n == 1.5 // error
```

`string`s order by their bytes:

```w failcompile
'B' < 'a' < 'ab' // also in `$if` conditions
true < false // error, `bool`s have no order
```

## Enums

An `enum` is a fixed set of named values. You can set explicit numbers. Unset ones count up from the
previous value.

```w
enum Size {
	small = 1
	medium // 2
	big   = 500
}

s := Size.small
if s == .small { // .variant shorthand
	println('small')
}

n := int(s) // cast to its integer value

t := Size(500) // cast an integer back to an enum value (t == .big)
// Size(3)      // ERROR: `3` is not a valid value for enum `Size`
```

An integer cast to an enum should always match one of the enum's values.

Enums can have methods:

```w
enum Color {
	red
	blue
}

fn (c Color) is_warm() bool {
	return c == .red
}
```

## References

`&Type` is a pointer to a value of that type. `&` takes the address of something. `*` reads through
a pointer (dereference). `nil` is the empty pointer value.

```w ignore
p := &Point{x: 1, y: 2}
q := &p.x // pointer to a field
*c = Cell{v: 42} // overwrite the whole struct through a pointer
```

`&void` is an untyped pointer, used mostly with C functions and the allocator. You can cast it to a
typed pointer when you know what it points to: `&u8(p)`, `&Point(p)`.

## Constants

Constants are declared with `::`. Their value must be able to be resolved at compile time.

```w
max :: 100
name :: 'W'
area :: 3.14 * 10.0 * 10.0
```

Because constants are compile time values, you cannot initialise one from a *runtime* call. Instead
`constant :: $run func()` can be used or use `:=` (a variable) or a local `::` inside a function for that.

Constants are *immutable* and thus can not be modified. Doing so will be a compile error.

## Type aliases

`alias` gives an existing type a new name:

```w
alias Rune = u32
alias Builder = []u8
alias Callback = fn (x int) int
```

An alias can not name another alias.

An `alias` has access to the methods of the type it is an alias for.
A method that changes the array or map of an `alias` takes it by `&` (`fn (b &Bytes) write_u8(x u8)`), a by-value
receiver is read-only (`fn (b Bytes) total() int`), see [Passing arrays and maps](#passing-arrays-and-maps).
`alias` methods, can, by default, not shadow methods of the original type *unless* the method has
the `@[shadow]` attribute:

```w
$import mem

alias Celsius = f64

@[shadow]
pub fn (c Celsius) str(a mem.Allocator) string {
	return '${f64(c)} deg C'@(a)
}
```

As an example the builtin `rune` (an alias of `u32`) uses this for its `str()`, so a `rune` prints as UTF-8 text
where a `u32` would normally print a number.

## Builtin functions

These are always available, with no import:

```w oksyntax
print(s) // write s to stdout
println(s) // write s + newline to stdout
eprint(s) // write s to stderr
eprintln(s) // write s + newline to stderr
panic(msg) // print msg to stderr and exit with code 1
exit(code) // exit the program
arguments() // []string of command-line arguments
error(msg) // build an error value (see below)
error(msg, code: 3) // with a code
```

## Option and Result

W has two ways to express "this might fail".

- An **option** type `?T` means "a `T`, or nothing (`none`)".
- A **result** type `!T` means "a `T`, or an error".

Return `none` for a missing option, or `error('message')` for a failed result.

```w
struct User {
	name string
}

fn find_user(present bool) ?User {
	if present {
		return User{name: 'Amy'}
	}
	return none
}

fn parse_count(ok bool) !int {
	if ok {
		return 42
	}
	return error('bad count', code: 1)
}

// You handle these at the call site. The `or { ... }` block runs when the value is missing or an
// error. Inside it, `err` is the error and the block's last value is used as a fallback:

n := parse_count(false) or {
	eprintln(err.msg()) // err.msg() and err.code are available
	err.code
}

// `!` after a call propagates the error to the current function (which must itself return `!T`):

fn wrap() !int {
	c := parse_count(true)! // returns early if parse_count failed
	return c + 1
}

// An option can be unwrapped with `if`:

if u := find_user(true) {
	println(u.name)
} else {
	println('no user')
}
```

## The context system

Every function can use the keyword `context`, an implicit struct that is passed by-value through calls.
By default it carries an allocator and some (user +) other fields:

- `context.@allocator` - the default allocator, used by everything that allocates without being told otherwise.
- `context.temp_allocator` - a 1 MiB arena for short lived allocations (`'...'@temp`). Reset it when you please.
- `context.error_allocator` - a 64 KiB arena for `error(...)` messages (`'...'@error`).
- `context.user_index`, `context.user_data` - yours to use.

**NOTE**: `temp_allocator` and `error_allocator` allocate their buffer *on first use* and are freed when the program returns.

```w
context.user_index = 1
println(context.user_index.str())
p := context.@allocator.alloc(64)
context.@allocator.free(p)
```

When a function calls another, the callee gets a *copy* of the context, so changes a callee makes do
not leak back to the caller.

`push_context { ... }` saves the current context, gives the block a fresh copy to modify, and
restores the original when the block ends:

```w
context.user_index = 1
push_context {
	context.user_index = 2 // only visible inside this block
}

// context.user_index is 1 again here
```

## Memory management

W is manually memory managed. Memory that you allocate is yours to free.

The standard way to get memory is through an allocator. The implicit and default
`context.@allocator` is always available:

```w
p := context.@allocator.alloc(64) // 64 bytes
q := context.@allocator.resize(p, 64, 128) // the old size (64) and the new size (128)
context.@allocator.free(q)
```

### The allocator convention

Any builtin W function or method that allocates memory takes a `mem.Allocator` as its **last** argument.
If you do not pass one, the function falls back to `context.@allocator`.
This is why many string methods end in an allocator parameter:

```w
name := 'w'
upper := name.to_upper(context.temp_allocator)
```

Init expressions that allocate accept the `@allocator:` key instead:

```w ignore
p := &Point{x: 1, @allocator: my_allocator} // heap struct
a := []int{cap: 8, @allocator: my_allocator} // array
m := #[int]int{@allocator: my_allocator} // map
```

### Nested arrays and maps

Arrays or maps use the allocator they were *created* with.
So when arrays or maps need to grow, and thus need to allocate more memory, they use the
allocator they were created with:

```w
al := context.temp_allocator
a := []int{@allocator: al} // `a` allocates via `al`
b := []int{} // `b` allocates via `context.@allocator`
```

Empty arrays or maps allocate nothing. Memory is allocated by the first `<<` or `m[k] = v`.

#### Which allocator does a nested *inner* array or map use?

If W creates the inner array or map for you automatically, it uses the allocator of the
outer / parent:

```w
al := context.temp_allocator
m := #[string][]int{@allocator: al}
m['x'] << 1 // the new `m['x']` array allocates via `al`, like `m`

rows := [][]int{len: 3, @allocator: al}
rows[0] << 1 // the 3 rows allocate via `al`, like `rows`

struct Bag {
	items []int
}

bag := &Bag{items: [1, 2], @allocator: al} // `items` allocates via `al`, like `bag`
```

A custom literal added separately is a new container, so it uses `context.@allocator`:

```w
al := context.temp_allocator
lists := [][]int{@allocator: al}
lists << [1, 2] // `[1, 2]` allocates via `context.@allocator`, not `al`
```

You can use `push_context` to give all the literals in a block another allocator.

#### Freeing

`free()` frees the array's or map's used memory - not any memory of arrays and maps *inside* it.
So any inner arrays or maps needs to be freed before the outer:

```w
grid := [][]int{}
grid << [1, 2]
grid << [3]
for row in grid {
	row.free()
}
grid.free()
```

Arena memory allocators is very handy for lowering complexity of these types of constructs.

### The `mem` module

`$import mem` gives you:

- `mem.Allocator` - the allocator struct.
- `mem.default_allocator()` - the default allocator.
- `mem.make_allocator(on_alloc: proc, user_data: ..., label: ...)` - build a custom allocator.
- `mem.memcpy`, `mem.memmove`, `mem.memset`, `mem.memcmp` - raw memory ops.
- `mem.Arena` - a bump allocator. `mem.make_arena(cap: cap)` reserves a block,
  `arena.allocator()` returns an `Allocator`, `arena.reset()` reuses it and `arena.free()` frees it.
- `mem.Arena` does not grow by default (the arena will panic),
  use `mem.make_arena(grow: true)` to grow the arena by `cap` sized blocks instead.
  Pass `mem.make_arena(cap: cap, allocator: my_alloc, label: 'scratch')` to control what allocates
  *the arena buffer* and what label to use for debugging.
- `mem.malloc`, `mem.free`, `mem.realloc`, `mem.calloc` - raw heap allocation you own and free yourself.
  These are the libc pairs, so `mem.free` releases `mem.malloc`/`mem.calloc`/`mem.realloc` memory *only*.
  Anything allocated through a W `Allocator` (a `&T{...}` heap init, `mem.clone`, `mem.new`,
  `[]T{}`, ...) should be released by that same allocator with `alloc.free(ptr)`, or `arena.free()`.
  NOTE: Mixing the two will result in undefined behavior/crashes. See `examples/introduction/02_memory.w`.

```w
$import mem

fn main() {
	arena := mem.make_arena(cap: 4096)
	a := arena.allocator()
	s := 'hi'.repeat(3, a) // the repeated string 'hihihi' is in the memory provided by `a`.
	println(s)
	arena.free()
}
```

## Compile-time features

W can call W functions, while it compiles. Compile-time syntax start with `$` and pseudo
compile time syntax starts with `@`.

### Conditional compilation

`$if` / `$else $if` / `$else` choose code at compile time, often by operating system or arch:

```w
$if @os.linux {
	println('on linux')
} $else $if @os.windows {
	println('on windows')
} $else {
	println('other')
}
```

`$if` can also be an expression:

```w
mode :: $if @d.mode { @d.mode } $else { 0 }
```

### Compile-time constants

These built-in values are filled in at compile time:

- `@os.linux`, `@os.windows`, `@os.macos`, ... - which OS (boolean), can be forced via `-os <name>`.
- `@arch.amd64`, `@arch.arm64`, `@arch.arm32`, `@arch.wasm32`, ... - which CPU architecture (boolean), can be forced via `-arch <name>`.
- `@code.line` - current file source line number
- `@code.root` - absolute directory of *main* input file, the "compile root"
- `@code.file` - file name (no directory) of source file where the `@code.file` is located (`<memory>` for raw code input)
- `@code.file_abs` - absolute path of source file where the `@code.file_abs` is located (`<memory>` for raw code input)
- `@code.dir` - absolute directory of source file where the `@code.dir` is located
- `@code.fn` - name of the function (or method) the `@code.fn` is inside (`main` if outside of body)
- `@w.modules` - absolute path of the W standard `modules` directory that is used for the compile
- `@d.<key>` - a value you passed on the command line (see below).
- `@build.prod` - `true` if the program is built with `-prod` (see below).

### Including code at compile time

```w ignore
$load './helpers.w' // load AST from another file, to here
$code 'fn coded() string { return "x" }' // merge an AST from a source string, to here
c :: $run add(40, 2) // run a function at compile time, keep its result
```

The returned value from the function in `$run` is inserted as a *literal* in the program, which limits
the `$run` function to return *literal* values such as primitives, `string`, `struct` or fixed-size arrays.
Structs and fixed-size arrays must also only be made up of these types. `[3]Type`, `[2]string`, `[4][4]f32`, ...

```w
c_len :: 4

fn ramp() [c_len]u8 {
	out := [c_len]u8{}
	for i := 0; i < c_len; i++ {
		out[i] = u8(i * 3)
	}
	return out
}

baked :: $run ramp() // `[4]u8` is resolved during compilation
```

The length can be a constant expression (`[c_w * c_h]u8`), it is taken from the value the run
produced. References (`&T`), *dynamic* arrays (`[]u8`), maps, unions, enums and `@[foreign]` structs
are *not* supported.

```w
struct Planet {
	name  string
	moons int
}

fn planets() [2]Planet {
	return [2]Planet{Planet{name: 'Earth', moons: 1}, Planet{name: 'Mars', moons: 2}}
}

celestials :: $run planets() // constant `[2]Planet`, nothing to `free`
```

`$run` is executed by a comptime backend *while* the program compiles.
`$if`, `$for` and other compile time constructs are statically evaluated by the compiler.

The comptime backend used is the runtime backend unless `-comptime-backend` is passed.

If the C comptime backend fails, `$run` will fall back to using the VM.
The `jit` comptime backend compiles and runs `$run` code in the compiler's own process.

```sh
wlang -b c run program.w                            # `$run` code compiled with the C backend
wlang -b c -comptime-backend vm run program.w      # `$run` code interpreted by the VM
wlang -b jit run program.w                          # `$run` code compiled to machine code
wlang -b c -comptime-backend jit run program.w     # `$run` code compiled to machine code, the program to C
```

### Printing and errors at compile time

```w failcompile
$println('built at compile time')
$print('no newline')
$eprintln('to stderr')
$error('stop the build with this message')
```

These only run/execute during compilation and are removed from the final program.

### Compile-time type introspection

`$typeof(<type or value>)` returns a `TypeInfo` value describing the type. `$for` unrolls a loop over struct
fields or enum variants at compile time. `$sizeof(<type>)` gives a type's byte size and
`$offsetof(<type>.<field>)` a struct or union field's C-ABI byte offset:

```w
struct Point {
	x int
	y f64
}

ti := $typeof(Point) // TypeInfo{kind: .struct, name: 'Point', size: 16, ...}
p := Point{}
assert $typeof(p).name == 'Point'
ch := chan int{}
assert $typeof(ch).name == 'chan int'
$for f in $typeof(Point).fields {
	println('${f.name}: ${f.type.name} at ${f.offset}')
}
assert $sizeof(Point) == 16
assert $offsetof(Point.y) == 8
```

`has_eq` and `has_method('<name>')` are only known at compile time, in `$if` conditions and `$modify`
blocks. `has_method` is `true` if the type has a method that can be called with the name given:

```w
fn describe(v $T) string {
	$if $typeof(T).has_method('str') {
		return v.str()
	} $else {
		return $typeof(T).name
	}
}
```

### Reading back a value from an (untyped) pointer (`&void`)

`$to.<T>(<ptr>)` reads the `T` value a pointer points to. It is shorthand for `*&T(<ptr>)`.
It is a very handy way to convert `any` values back to their original type and value:

```w
$import mem

alloc := context.temp_allocator
a := any{type: $typeof(int), data: mem.clone(42, alloc)}
match a.type {
	$typeof(int) {
		println($to.<int>(a.data)) // 42
	}
	else {}
}
```

**NOTE:** The type argument may itself be a reference/pointer type, so `$to.<&int>(pp)` reads
an `&int` out of an `&&int`. `$to.<void>(...)` is a compile error.
Reading a type the memory does not contain yirlds undefined behavior
(like the `&T(<ptr>)` cast it desugars to also does).

Inside a [polymorphic function](#polymorphic-types) the type argument can be a type parameter:

```w
// value returns the `T` value stored at `p`
pub fn value(p &void) $T {
	return $to.<T>(p)
}

n := 42
assert value.<int>(&n) == 42
```

### Command-line defines

Pass values into a build with `-d`:

```bash
wlang -d debug run file.w          # @d.debug is "true"
wlang -d level=3 run file.w        # @d.level is "3"
```

Read them with `@d.debug`, `@d.level`, and so on.

You can also set flags through the `W_FLAGS` environment variable:

```bash
W_FLAGS="-d debug" wlang run file.w
```

### Production builds

`-prod` builds W programs for release:

```bash
wlang -prod -o myapp file.w
```

Currently it:
* Remove all `assert` statements from the program
* Compile generated C with `-DNDEBUG` and suggested optimization flags
  (without `-cc`, `-prod` will choose, in order, between `gcc`, `clang`, `cc`)

Production builds can be detected in W code via `@build.prod`:

```w
$if @build.prod {
	log_level :: 0
} $else {
	log_level :: 3
}
```

## Polymorphic types

Functions and methods can take polymorphic parameters.
A `$T` in the signature (a `$` followed by a single uppercase ASCII letter) is inferred from the call's argument types:

```w
fn max(a $T, b $T) $T {
	return if a > b { a } else { b }
}

max(1, 2) // T inferred = int
max(1.0, 2.0) // T inferred = f64
max('a', 'b') // T inferred = string
```

The compiler "bakes" one concrete copy of the function or method *per used type* at compile time.
In the **body** the parameter is referenced *without* the `$` (just `T`), e.g. `$sizeof(T)` or `&T(ptr)`.

When there is *nothing* to infer from (for example `fn f() $T`), pass the type explicitly with `.<...>` before
the `()` call:

```w
$import mem

struct Point {}

arena := mem.make_arena(cap: 4096)

p := mem.new.<Point>() // &Point, fields defaulted, from context.@allocator
n := mem.new.<int>(arena.allocator()) // &int on the arena
```

Type parameters only used in the body, is declared with `.<...>` after the function name:

```w
fn size_of.<$T>() int {
	return int($sizeof(T))
}

assert size_of.<i64>() == 8
```

Methods can have polymorphic receivers:

```w
struct Dice {}

fn (d &Dice) u32() u32 {
	return 4
}

// `rng` can be any type with a `u32()` method
fn (rng &$T) intn(max int) int {
	return int(rng.u32() % u32(max))
}

dice := &Dice{}
n := dice.intn(6)
```

Constraints are duck-typed by default. For *explicit* constraints, a `$modify { ... }` block
between the signature and the body runs at compile time and should return a `bool` value:
* `false` rejects the instantiation (use `$error('...')` for setting a message)
* `true` accepts the instantiation
* and `T = <type>` reassigns a parameter type:

```w
fn sum(xs []$T) $T
$modify {
	ti := $typeof(T)
	if ti.kind != .primitive {
		$error('sum requires a primitive element type')
		return false
	}
	return true
} {
	s := xs[0]
	for i in 1..xs.len {
		s = s + xs[i]
	}
	return s
}
```

## Calling C functions (FFI)

W can call functions in C libraries:

- `$system_library 'name'` - declare a system library (e.g. libc).
- `$library './path/to/lib.so'` - declare a library by path.
- `$foreign <lib>` - mark a function (or variable) as coming from that library.

```w
libc :: $system_library 'libc'
libm :: $system_library 'libm'

fn puts(s &char) int $foreign libc
fn power(x f64, y f64) f64 $foreign libm 'pow' // W name -> C symbol
```

A foreign function has no body. The declaration is the whole definition. If you do not give an
explicit C symbol name, the W function name is used.

C headers can define functions also as function-like macros (`sigemptyset` on macOS).
Use `@[no_macro]` to make the C backend select the function and not the macro:

```w oksyntax
@[no_macro]
fn sigemptyset(set &SigSet) int $foreign libc
```

External C variables use the `name :type:` form:

```w
optind :int: $foreign libc // symbol defaults to the name
stdout :&void: $foreign libc '__stdoutp' // explicit symbol
errno :int: $foreign libc fn '__errno_location' // value via an accessor fn
```

### Passing W functions as C callbacks

For now W functions can be cast via `&void(w_fn_name)` (C function pointer) that C code can then call:

```w oksyntax
fn on_signal(sig int) {
	_ = sig
}

fn compare(a &int, b &int) int {
	return *a - *b
}

c_signal(15, &void(on_signal))
c_qsort(&xs[0], 5, $sizeof(int), &void(compare))
```

C callbacks will run with *a copy* of the `context` at the time of casting.
Parameters and return values must be primitives or references.

On the W software VM, the callback *calls back into the VM*, so make sure the C callbacks does not outlive
the program/VM and only runs from the thread that started it (`raise` is fine, a signal from elsewhere is not).

### Calling C function pointers

All W functions, in most cases, gets an implicitly `context` parameter passed to them automatically.
This becomes a problem if you want to interoperate with C function pointers. To force a W function type
definition to use the C ABI calling convention you can use `@[c_abi]` together with a function type `alias`.

This is useful for cases where symbols is returned as `&void` C function pointers.

For example from `dl.sym` or a C struct of function pointers. These can then be typed and called through a
function type `alias` marked `@[c_abi]`, see also [Exporting W functions to C](#exporting-w-functions-to-c):

```w oksyntax
$import dl

@[c_abi]
alias AbsFn = fn (x int) int

@[c_abi]
alias FreeFn = fn (p &void)

// `libc_handle` here is a libc handle from `dl.open`, like `dl.open('libc.so.6', dl.c_rtld_lazy)` on Linux
abs := AbsFn(dl.sym(libc_handle, 'abs'))
println(abs(-5)) // 5
```

A `@[c_abi]` function value is a plain C function pointer. It can be a field of a struct, also of a `@[foreign]` struct
mirroring a C table of function pointers, an array element or a parameter:

```w oksyntax
@[foreign: libmath]
struct MathTable {
	add  AddFn
	half HalfFn
}

m := math_table() // a `&MathTable` from C
println(m.add(1, 2))
table := &AbsFn(fns) // `fns` points to a C array of function pointers
println(table[2](-1))
```

Parameters and return values must be C compatible primitives, enums or references (`nil` is a null function pointer).
A W function is not a `@[c_abi]` function, so `AbsFn(w_fn)` is a compile error. It should be cast to a C callback first:
`AbsFn(&void(w_fn))`. To obtain the function address of a `@[c_abi]` function use `&void(f)`.

**NOTE** C function pointers on the VM is called with libffi just like `$foreign` functions.
Currently the `wasm` backend can not call C function pointers.

### Exporting W functions to C

`@[export: 'c_name']` gives a W function or method a fixed name, here `c_name`, in the transpiled C, so C code can call it.
This is useful for, for example, a C program linked with W code, a shared library or JavaScript calling a
WebAssembly build:

W code:
```w
@[export: 'add_ints']
fn add(x int, y int) int {
	return x + y
}
```

C code:
```c
int32_t sum = add_ints(1, 2);
```

In W all functions and methods take an implicit `context` as a hidden first parameter. C code has no `context` to pass,
so `add_ints` only takes `x` and `y`. To keep support of W's `context`, each call of `add_ints`:

1. make a new `context` with default values (like the `context` a program *starts* with)
2. calls `add` with that `context`
3. frees `context.temp_allocator` and `context.error_allocator` on function end

Memory from `context.temp_allocator` is gone once the call returns. Return memory from `context.@allocator` instead.

Exported methods take the receiver as the first parameter: `@[export: 'point_x'] fn (p &Point) x() int` becomes
`int32_t point_x(w_Point* p)` in C.

Exported functions or methods are never removed as unused code.
`$T` templates, `$foreign` functions and functions returning an option or a result can currently not be exported.
Parameters and return values must be C compatible primitives or references.

W's VM ignores `@[export]`.

`-shared` builds in W contains no C `main` function. Dynamic libraries will get a `__w_init()` (thread safe)
that initializes things W needs, for example, globals. All exported functions in the dynamic library
will call `__w_init` once to ensure things works as expected.
The special exported function `__w_main(argc, argv)` will run `main`.
So exported entry functions (like `JNI_OnLoad`) can start `main` with:

```w
fn w_main(argc int, argv &&char) int $foreign libc '__w_main'
```

### `$c <lib> { ... }` blocks

C compiler and linker flags, plus raw C lines (`#include`, `#define` etc.), go in a `$c` block for
the matching library. This is used by the C backend.

```w
libsdl :: $library './libSDL3.so'
$c libsdl {
	#include <SDL3/SDL.h>     // raw C line
	$flag .c -I/opt/sdl/include // C compiler flag
	$flag .ld -lSDL3            // linker flag
}
```

### `@[foreign]` C types

A struct or union type from C is marked `@[foreign: <lib>]`.

If targeting the C backend only you can get away with declaring only the fields you need.
For W's VM, however, it is a different story. It, currently, has no way of knowing exactly how many
bytes any given struct or union is. So it needs some extra help from the programmer:

```w oksyntax
@[foreign: libvk; size: 24]
struct VkQueueFamilyProperties {
	queueFlags u32
	queueCount u32
}
```

W can not, currently, compute the byte size of the C type, so programmers can use `@[size: <bytes>]`
to hint the VM about what size the type is expected to have.

The VM uses the hints for things like C array element stride and C map value sizes and `$sizeof(T)` /
`$typeof(T).size` on both backends.

Without a declared size the *VM* will error if it needs to know the exact size (for e.g. FFI interop)

W's C backend currently checks both the declared size and every field offset with a static asserts,
so wrong values have a higher chance of being caught and minimize the chance of VM crashes.

## Testing and assertions

`assert` checks that a condition is `true` at *runtime*:

```w
x := 2
assert 1 + 1 == 2
assert 'ab'.len == 2
assert x == 2, 'x must be 2'
```

```
main.w:4: FAIL: fn main: assert x == 2
   left value: 1
  right value: 2
      message: x must be 2
```

Pass `-backtrace` to `wlang` to print the call stack (also for `panic`s).
`-prod` removes `assert` statements, except in `_test.w` files.

`_test.w` files should contain one or more `test_` functions and no `fn main`.
Running `wlang test <dirs and files>` will then execute each `fn test_` functions on all backends.
`wlang test -backend <backends>` selects the backends: `vm`, `c`, `jit`, `wasm`, `all` (default, `vm`, `c` and
`jit`) or a comma separated list like `vm,c`. The output of a file run on more than one backend must be the same on all of them.
Use one `$test { ... }` block per `_test.w` file to control various options.
(`backends: c, jit`, `os: linux`, `flags: -d x`, `retry: 2`, `skip: <reason>`, `compare: false`).

## Concurrency

For now W only has support for OS threads

### Backend differences

W's backends currently differ a bit in the thread implementation.

- **C backend** call OS functionality, so `spawn` work and runs in parallel on as many cores as possible.
- **bytecode VM** currently has no threads at all so `spawn` runs in sequence/call order.
- **`jit` backend** runs `spawn`ed calls one at a time in spawn order like the VM.

VM and `jit` thread support may, or may not, come at a later point.

### `spawn`

`spawn func()` runs a function (or method) in a new OS thread and returns a `thread` handle
(the bytecode VM and the `jit` backend run the call at the `spawn` instead, see
[Backend differences](#backend-differences)):

```w
fn add(a int, b int) int {
	return a + b
}

fn main() {
	t := spawn add(1, 2) // `add` runs on its own thread
	// ... do something else here ...
	sum := t.wait() // `wait()` block execution until `t` is finished, then return the value (`add`'s return value)
	assert sum == 3
}
```

Methods work too:

```w
struct Counter {
	n int
}

fn (c &Counter) bump(by int) int {
	return c.n + by
}

counter := Counter{n: 10}
t := spawn counter.bump(5)
```

The operand for `spawn` *must* be a call. So to, for example, run a block of work, put it in a function.
The callee can be a named function, a method, or a `fn` value:

```w oksyntax
f := add
t := spawn f(1, 2)
```

### The `thread` type

`spawn` of a function returning `T` is `thread T`.
`spawn` of a function returning nothing is just `thread`.
Both can be written wherever a type can - in declarations, as struct fields, as parameters or an array:

```w oksyntax
t :thread int: spawn add(1, 2)
v :thread: spawn log_line('hi')
ts := []thread int{}
```

The methods on a thread are:

| Method     | On            | Does |
|------------|---------------|------|
| `.wait()`  | `thread T`    | blocks, returns the `T` the call returned |
| `.wait()`  | `thread`      | blocks |
| `.wait()`  | `[]thread T`  | waits for all of them, returns `[]T` in order |
| `.wait()`  | `[]thread`    | waits for all of them |
| `.detach()`| any of them   | let call finish on its own. Can no longer be waited for after `detach` |
| `.id()`    | `thread`/`thread T` | its `async.ThreadId` |

To wait for multiple threads, and collect the results in one `.wait()` you'd do:

```w
fn square(x int) int {
	return x * x
}

ts := []thread int{}
for i in 0..4 {
	ts << spawn square(i)
}
squares := ts.wait() // []int, in spawn order
```

A `spawn` used as a statement discards `thread`, so you can not wait for it.
Such a thread is detached automatically:

```w
fn log_line(line string) {
	println(line)
}

spawn log_line('fire and forget')
```

**NOTE**: A `spawn`ed call cannot return an option or a result since a thread has no caller to propagate to.
Return a value the waiter can inspect instead.

Threads inherit the `context` of the code that spawned them, so `context.@allocator` (and anything
pushed with `push_context`) is the same inside the thread as it was at the time of `spawn`.

### The `async` module

`spawn` and `thread` are built on the `async` module itself. `async` is *implicitly imported as soon as
you use either. To use the full module you can `$import` it manually:

```w
$import async

fn main() {
	println('${async.nr_cpus()} cpus, on thread ${async.thread_id()}')
}
```

| Name | Does |
|------|------|
| `thread_id()` | the *calling* thread's id (unique among *live* threads) |
| `nr_cpus()` | processors currently online |
| `yield()` | give up the rest of this thread's time slice |
| `make_mutex(a)` | a `Mutex`: `lock()`, `try_lock()`, `unlock()`, `destroy()` |
| `make_rwmutex(a)` | an `RwMutex`: `rlock()`/`runlock()`, `wlock()`/`wunlock()`, the `try_*` forms, `destroy()` |
| `make_waitgroup(a)` | a `WaitGroup`: `add(n)`, `done()`, `count()`, `wait()`, `destroy()` |
| `make_once(a)` | a `Once`: `enter()` is `true` on exactly one thread, `done()`, `destroy()` |

To sleep, use `time.sleep`.

Anything shared *between* threads needs a lock.
`WaitGroup` is a good way to find out when several threads has reached some point, without waiting for them to finish:

```w
$import async

fn worker(wg async.WaitGroup, m async.Mutex, total &i64, n i64) {
	m.lock()
	*total = *total + n
	m.unlock()
	wg.done()
}

fn main() {
	m := async.make_mutex()
	wg := async.make_waitgroup()
	total := i64(0)

	wg.add(i64(4))
	for i in 0..4 {
		spawn worker(wg, m, &total, i64(i))
	}
	wg.wait()
	assert total == i64(6)

	m.destroy()
	wg.destroy()
}
```

On Linux, macOS and *BSD OS threads are POSIX threads (`pthread_create`, `pthread_mutex_t`, ...).
On Windows they are Win32 threads and reader/writer locks.

### Channels

Channels are the preferred way to communicate between threads. A channel of objects of type `T` is
`chan T`. `chan`, `<-` and `select` *implicitly* `$import async.sync`.

```w
ch := chan int{} // unbuffered - "synchronous"
ch2 := chan f64{cap: 100} // buffered with a capacity of 100
```

Channels can be passed to threads like other values:

```w
fn worker(ch chan int) {
	for i in 0..5 {
		ch <- i // push into the channel
	}
	ch.close()
}

fn main() {
	ch := chan int{cap: 5}
	spawn worker(ch)
	for {
		v := <-ch or { break } // pop from the channel, `or` runs when it is closed and empty
		println(v)
	}
}
```

Any `chan T` that is not initialized (struct field, array element) is considered a new
*unbuffered* channel.

The builtin members of a channel are:

| Member | Does |
|--------|------|
| `ch.len` | the number of objects in the buffer |
| `ch.cap` | the buffer capacity |
| `ch.closed` | `true` if the channel is closed |
| `ch.close()` | closes the channel for pushes, buffered objects can still be popped |
| `ch.try_push(x)` | tries `ch <- x` without waiting, returns a `ChanState` (`.success`, `.not_ready` or `.closed`) |
| `ch.try_pop(&x)` | tries `x = <-ch` without waiting, returns a `ChanState` |

`select` enables waiting on several channels at once and run the branch of the first activity that happens:

```w
$import time

ch := chan int{}
ch2 := chan int{}
ch3 := chan int{}
b := 0
c := 1

select {
	a := <-ch {
		// `a` was popped from `ch`
	}
	b = <-ch2 {
		// popped into the already declared `b`
	}
	ch3 <- c {
		// `c` was pushed to `ch3`
	}
	500 * time.millisecond {
		// no channel was ready within 0.5 seconds
	}
}
```

NOTE: The timeout branch is optional. If not specified, `select` wait until a channel is ready.
`else { }` branches run immediately if no channel is ready (`else` and a timeout are mutually exclusive).
`select` is also an expression, it is `false` if all its channels are closed:

```w
ch := chan int{}
for select {
	x := <-ch {
		println(x)
	}
} {
	// loop until `ch` is closed
}
```

Channels are implemented in the `async.sync` module (`sync.Chan.<T>`), with `sync.Semaphore` and
`sync.SpinLock`. A program that only uses `spawn` does not import it.

NOTE: The bytecode VM and the `jit` backend currently do not support threads, so on them a channel transfer that has to
wait for another thread waits forever.

## Android apps

`wlang` builds, packages, signs, deploys and runs W programs as Android apps (`.apk` and `.aab`).
**NOTE** You do NOT need the colossal Android Studio installed. You do need, though, the Android SDK, and NDK and
will also need a Java JDK (for `javac`).
Use `wlang android doctor` to view information about the status of `wlang` ability to produce Android apps.
(The `doctor` is also useful for bug reports)

```bash
# Build an APK of a file or a directory with `.w` files (all four Android ABIs by default)
wlang -os android -o game.apk examples/dogfight

# Build a release bundle for Google Play, signed with `release.keystore`
KEYSTORE_PASSWORD=... wlang -prod -os android -o game.aab -keystore release.keystore -keystore-alias upload game/

# Build, install and start on the first connected device and show its log
wlang -os android run -device auto -log game/

wlang android doctor
wlang android install "platforms;android-35,build-tools;35.0.0"
wlang android list devices
wlang android screenshot -device auto shot.png
wlang android keystore new release.keystore -alias upload
```

When building an Android app the W program is built as a shared library (`-shared`) for each ABI with
the Android NDK `clang` compiler. The minimum SDK level (`-min-sdk`) required is currently 21.
W programs built for Android, using `println`, will go to the device logs (`adb logcat`, `wlang android log`).
If the W program needs external assets they can be placed in an `assets` directory next to the main input.
Use `w.asset` to read the bundled assets on the actual device.

App flags (see `wlang android help`) can also be set in fields `app` and `android` in the `DotW{...}` section
in a ["dot w" / `.w` file](#dot-w-files-w).

Any fields in `android: Android{...}` are located in `w.dotw.Android`.
(`version_code: 3`, `archs: ['arm64-v8a']`,`keystore: Keystore{path: 'release.keystore', alias: 'upload'}`, ...).

Use `-package-id`, `-version-name`, `-app-id` and `-app-version` explicitly to use those values for build.

Package base files (`AndroidManifest.xml` is generated, the Java activity, resources) are in `platforms/android`
located in the root of the W distribution. To make your own overrides or custom Activity,
place your files in a `platforms/android` directory of your project (or `-platform-dir`) and `wlang` will use/override
with those instead.

## What W does not have

To set expectations, some things common in other languages are not in W:

- Multiple return values / tuples
- `spawn` / `thread` is only OS threads in the C backend, W's VM and `jit` backend execute single threaded /
  synchronously (channel transfers that wait for another thread never finish on them!)

## Appendix: keywords

```
fn      struct   union    enum    alias
return  if       else     match   for
break   continue defer    context push_context
or      none     nil      true    false
assert  in       pub      spawn
chan    select
```

## Appendix: operators

| Group       | Operators |
|-------------|-----------|
| Arithmetic  | `+  -  *  /  %` |
| Bitwise     | `&  \|  ^  ~  <<  >>  >>>` |
| Comparison  | `==  !=  <  >  <=  >=` |
| Logical     | `&&  \|\|  !` |
| Assignment  | `=  :=  ::  +=  -=  *=  /=  %=  &=  \|=  ^=  <<=  >>=  ++` |
| Pointers    | `&` (address-of) `*` (dereference) |
| Array / map | `<<` (push) `in` `!in` |
| Range       | `..` (half-open range, in `for`) |
| Channel     | `<-` (`ch <- x` push, `<-ch` pop) |
