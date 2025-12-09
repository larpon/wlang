# Welcome to the world of W

W is a language originally implemented as a mixture of the [Monkey](https://monkeylang.org/) programming language and
the [V](https://vlang.io/) programming language with a dash of my own preferences.

The name and character "W" was chosen because it's both an upside down "M" (for Monkey) and two
combined "V"'s (for V) - to symbolize the, current, sources of inspiration.

```v
module main

fn main() {
  println('Hello, World!')
}
```

## Feature example

```v
fn add(a int, b int) int {
  return a + b
}

sub :: fn (a int, b int) int {
  return a - b
}

struct User {
  name string
}

constant :: 40 // "::" assign at *compile time*
// TODO: constant_value :: $add(2, constant / 2) // == 22, call "add" function at *compile time* and assign value

// TODO: constant_with_explicit_type :u8: 40 // constant of type `u8`
constant_empty_array :: []int{} // constant empty array of `int`s
constant_empty_map :: #[string]int{} // constant empty map of `string` keys to `int` values

// TODO: variable_with_explicit_type :f32= 40 // mutable variable of type `f32`
variable_with_explicit_array := []int{} // mutable empty array of `int`s
variable_with_explicit_map_type := #[int]u16{} // mutable empty map of `int` keys to `u16` values

// mutable map of `string` keys to values of a map of `int` keys to `u8` values
variable_with_map_to_map_type := #[string]#[int]u8{}
// In V this would look like `mut x := map[string]map[int]u8{}`

fn main() {
  variable := 2 // ":=" assign at *run time*
  assert add(constant, variable) == 42 // call "add" function at *run time*
  assert add(constant_value, 2) == 22
  // TODO: assert $add(constant_value, 2) == 22
}
```

# NOTES

Parse *all* top-level types via `p.parse_types` for *all* files being compiled.
Then parse files normally this ensures all types are known and can thus be stuck on to
ast nodes without worry.
