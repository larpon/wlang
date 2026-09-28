# Welcome to the world of W

W is a language originally implemented as a mixture of the [Monkey](https://monkeylang.org/) programming language and
the [V](https://vlang.io/) programming language with a dash of my own preferences.
Over time, W's strong compile time logic has been inspired from the (at the time of writing, unreleased)
Jai programming language.

The name and character letter "W" was chosen because it's both an upside down "M" (for Monkey) and two
combined "V"'s (for V) - to symbolize the original sources of inspiration.

## Examples

```w
// main.w

fn main() {
  println('Hello, World!')
}
```

### Feature example

```w
// main.w

fn add(a int, b int) int {
  return a + b
}

sub :: fn (a int, b int) int {
  return a - b
}

struct User {
  name string
}

fn (u &User) change_name(new_name string) string {
  u.name = new_name
}

constant :: 40 // "::" declare constant at both *compile time* and *run time*
constant_value :: $add(2, constant / 2) // 2 + (40 / 2) == 22, call "add" function at *compile time* and declare constant with the output as value

constant_with_explicit_type :u8: 40 // *compile time* and *run time* constant of type `u8`
constant_empty_array :: []int{} // constant empty array of `int`s
constant_empty_map :: #[string]int{} // constant empty map of `string` keys to `int` values

variable_with_explicit_type :f32= 40 // mutable variable of type `f32`
variable_with_explicit_array := []int{} // mutable empty array of `int`s
variable_with_explicit_map_type := #[int]u16{} // mutable empty map of `int` keys to `u16` values

// mutable map of `string` keys to values of a map of `int` keys to `u8` values
variable_with_map_to_map_type := #[string]#[int]u8{}
// In V this would look like `mut x := map[string]map[int]u8{}`

fn main() {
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

### Threads

The `spawn` keyword spawns an OS thread and returns a `thread` handle (the bytecode VM runs the
call at the `spawn` itself, see [the docs](docs/DOCS.md#backends)).
`thread` handles makes it easy to, for example, collect threads and wait for all of them to finish:

```w
// main.w
$import time

fn work(n int) int {
  time.sleep(time.millisecond * 10)
  return n * n
}

fn main() {
  ts := []thread int{}
  for i in 0 .. 4 {
    ts << spawn work(i)
  }
  squares := ts.wait() // [0, 1, 4, 9]
  assert squares[3] == 9
}
```

The `async` module also has threading primitives like `Mutex`, `RwMutex`, `WaitGroup`, `Once`.
See also: [the docs](docs/DOCS.md#concurrency) and [examples/introduction/10_threads.w](examples/introduction/10_threads.w).
