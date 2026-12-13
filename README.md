# Welcome to the world of W

<img src="docs/w.svg" alt="W logo" width="100">

W is a language originally implemented as a mixture of the [Monkey](https://monkeylang.org/),
[Go](https://go.dev/) and [V](https://vlang.io/) programming languages with a dash of my own preferences.

(My own preferences also happen to be close to some features of [Zig](https://ziglang.org/) and [Odin](https://odin-lang.org/))

W's strong compile time logic and syntax is inspired by the (at the time of writing, unreleased)
Jai programming language, but differs in that it does not depend on LLVM.

W depends on [libffi](https://github.com/libffi/libffi) and a working C compiler capable of compiling C99,
for example [TinyCC](https://github.com/TinyCC/tinycc/).
You will also need [git](https://git-scm.com/) for bootstrapping.

The name and, character letter, "W" was chosen because it's both an upside down "M" (for Monkey) and two
combined "V"'s (for V) - to symbolize the original sources of inspiration.

I made W to have a programming language I can enjoy writing games and useful software in.
W's syntax let me write code efficiently and explicitly.

Maybe you will enjoy programming in W as well!

## Features

- **Self-hosted**: the W compiler is written in W
- **Backends**: a bytecode VM, a C (C99) transpiler, a `jit` compiling to machine code in memory
  (amd64, arm64, 32-bit ARM) and a `wasm` backend writing WASI preview1 modules
- **Compile time execution**: `$run` calls W functions at compile time, plus conditional compilation,
  compile time type introspection and code inclusion
- **Manual memory management** no garbage collector. W instead use an implicit `context` (Jai, Odin) with
  default allocators
- **Polymorphic functions and types** `$T` parameters inferred from the call arguments
- **Option and Result types**, unions, enums, closures, `defer` and `match`
- **Easy C interop**: call C functions, pass W functions as C callbacks, export W functions to C
- **Concurrency** with `spawn`, threads, channels and an `async` module
- **Built in tooling**: `wlang run`, `test`, `fmt` (built in formatter)
- **Android apps**: build, package, sign and deploy `.apk`/`.aab` app files. No Android Studio required.
- **Cross platform**: Linux, macOS, Windows, Raspberry Pi, Android and the web (Emscripten and WebAssembly)
- **Standard library geared for games and apps**: native software and accelerated graphics.
  (`gfx` with OpenGL, Vulkan, Metal, DirectX, WebGPU and software backends), audio, fonts, UI, images,
  networking and HTTP, SQLite and a small ORM, JSON/TOML/XML, compression and archives (ZIP and more),
  cryptography and much more.

## Install

Requires a C99 compiler, `make`, `git` and [libffi](https://github.com/libffi/libffi).

W recommends installing [TinyCC](https://github.com/TinyCC/tinycc/) as C compiler for amazing compilation
speed and fast iteration times.

```bash
git clone https://github.com/larpon/wlang.git
cd wlang && make # or make.bat on Windows
cmd/wlang run 'println("Hello, World!")'
```

It is recommended to put `wlang` in your `$PATH`:

```bash
ln -s "$(pwd)/cmd/wlang" ~/.local/bin/wlang # NOTE: any name for the executable/link should be valid
wlang run 'println("Hello, World!")'
```

## Examples

```w
println('Hello, World!')
```

### Feature example

```w
// main.w

fn add(a int, b int) int {
	return a + b
}

struct User {
	name string
}

fn (u &User) change_name(new_name string) {
	u.name = new_name
}

constant :: 40 // "::" a constant available at both *compile time* and *run time*
constant_value :: $run add(2, constant / 2) // call "add" function at *compile time*, constant_value get the output as a const value

constant_with_explicit_type :u8: 40 // *compile time* and *run time* constant of type `u8` (`u8` is a byte in W)

fn main() {
	variable_with_explicit_type :f32= 40 // mutable variable of type `f32`
	variable_with_explicit_array := []int{} // mutable empty array of integers
	variable_with_explicit_map_type := #[int]u16{} // mutable empty map of `int` keys to `u16` values

	// mutable map of `string` keys to values of a map of `int` keys to `u8` values
	variable_with_map_to_map_type := #[string]#[int]u8{}

	variable := 2 // ":=" declare variable at *run time*
	assert add(constant, variable) == 42 // call "add" function at *run time*
	assert add(constant_value, 2) == 24

	// call "add" at *compile time* resulting in literal "assert 24 == 24" at *run time*
	assert $run add(constant_value, 2) == 24

	// instantiate a mutable struct of type `User` at *run time*
	user := User{
		name: 'Bob'
	}
	user.change_name('Amy')
	assert user.name == 'Amy'
}
```
