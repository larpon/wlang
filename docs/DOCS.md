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

