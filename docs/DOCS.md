# W Documentation

## Introduction

W is still WIP (work in progress).

W is a fairly small programming language inspired by Monkey, Go, V and Jai. W programs can be run
via a bytecode virtual machine or a C (C99) backend (transpiles W to C, then that C is compiled by
a C compiler).

Currently the VM is a bit more mature than the C transpiler approach.

W is manually memory managed. There is no garbage collector, which means *you* decide when memory
is freed. To make this easy, every function has access to an implicit `context` that carries a
default allocator (see [Memory management](#memory-management)).

Files ending in `.w` is considered W source code.

W is currently bootstrapped (and implemented) in V. Due to some unforeseen development hazards
in V language, W currently needs a V compiler, bootstrapped from a specific commit.

This document tries to describe the language as it works in this very moment. Some things may
unfortunately get out of sync once in a while so please let the W developer team know if anything
is not working as described.

## Hello World

```w
println('Hello, World!')
```

Save it as `hello.w` and run it:

```bash
cmd/w run hello.w
```

or ... run it directly from a string:

```bash
cmd/w -e 'println("Hello, World!")'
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

First build the W tool from the V source:

```bash
v cmd/w.v -o cmd/w
```

Then:

```bash
# Run a file (the `run` subcommand is required for files)
cmd/w run path/to/file.w

# Run a file with arguments
cmd/w run path/to/file.w arg1 arg2

# Run (evaluate) a code string
cmd/w run '<W code>'
# .. same as
cmd/w -e '<W code>'

# Pass compile time defines (W flags go before `run`)
cmd/w -d flag run path/to/file.w
cmd/w -d key=value run path/to/file.w
```

## Comments

W has both line and block comments:

```w
// This is a comment.
x := 1 // It can sit after code too.
/* This is also a comment /* nested blocks are supported also */ */
```

## Functions

A function is declared with `fn`, a name, a parameter list and an optional return type. A parameter
is written as `<name> <type>`. If there is no return type, the function returns nothing ("void").

```w
fn add(a int, b int) int {
  return a + b
}

fn greet(name string) {
  println('Hello, ' + name)
}
```

A function with no `return` value just runs to its end.

W functions return a single value.

### Methods

A method is a function with a receiver written in parentheses before the name. A value receiver gets
a copy. A reference receiver (`&Type`) gets a pointer, so changes through it affect the original.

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
```

There is usually very few cases where you should pass a receiver by-value...

When you call a method with dot syntax, the receiver is passed for you:

```w
p := &Point{x: 1, y: 2}
p.set_x(10)
println(p.sum().str()) // 12
```

### Functions as values

Functions are (constant) values. You can store one in a variable or pass it to another function.

```w
twice :: fn(f fn() int) int {
  return f() * 2
}

five :: fn() int { return 5 }
println(twice(five).str()) // 10
```

## Variables

W has two simple declaration forms:

- `:=` declares a *mutable* variable you can reassign later.
- `::` declares an *immutable* constant. Its value is fixed and known at compile time.

```w
x := 10   // variable
x = 20    // reassign with =

pi :: 3.14 // constant, cannot be reassigned
// pi = 2.21 // ERROR
```

You can give an explicit type by putting it between two colons:

```w
count :u8: 1
ptr   :&Point: nil
flag  :bool: true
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
sequences (`\n`, `\t`, `\r`, `\\`, `\"`, `\'`, `\0`).

```w
a := 'hello'
b := "world"
c := 'line one\nline two'
```

Strings are immutable. `s.len` gives the length (a `u32`), and `s.str` is the raw (C style,
NULL terminated) byte pointer.

W has no `${}` interpolation yet (WIP). Build strings with `+`. The `+` operator turns non-string operands
into their string form automatically:

```w
n := 42
println('the answer is ' + n) // the answer is 42
```

Common string methods (some take a trailing allocator, see
[Memory management](#memory-management)):

```w
s := 'Hello'
s.len            // length in bytes (u32)
s.is_empty()     // true if empty
s.at(0)          // byte at index 0
s.int()          // parse to int ('0x1A'.int() == 26)
s.index_u8(`l`)  // index of a byte, or -1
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
(42).str()      // '42'
true.str()      // 'true'
u8(255).hex()   // 'ff'
```

### Arrays

A dynamic array is written `[]Type{}`, or as a literal `[1, 2, 3]`:

```w
a := []int{}
a << 1          // push with <<
a << 2
println(a.len.str())  // 2
println(a[0].str())   // 1
```

The `[]Type{...}` form accepts optional keys `len`, `cap`, `init` and `allocator`:

```w
b := []int{len: 10, cap: 100, init: 42}
```

This reserves `cap`, sets the length to `len`, and fills the first `len` slots with `init` (or the
type's default value when `init` is left out).

Array methods:

```w
a << x          // push value to a
a.insert(0, x)  // insert at index, shift the rest right
a.delete(0)     // remove at index, shift the rest left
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
m[3] = 30           // insert / assign
println(m[1].str()) // 10
println(m.len.str())
m.delete(2)        // remove a key

assert 1 in m      // key test
assert 5 !in m
```

`in` and `!in` are map key tests. They are used as a standalone expression (as above).

Keys are typically integers or strings. Maps can nest:

```w
mm := #{1: #{2: 3}}
println(mm[1][2].str()) // 3
```

