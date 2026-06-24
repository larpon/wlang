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

