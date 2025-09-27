# Welcome to the world of W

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

constant :: 40 // "::" assign at *compile time*
constant_value :: $add(2, constant / 2) // == 22, call "add" function at *compile time* and assign value

constant_with_explicit_type :u8: 40 // constant of type `u8`
constant_with_explicit_array :int: [] // empty array of `int`s
constant_with_explicit_map_type :string|int: {} // empty map of `string` keys to `int` values

variable_with_explicit_type :f32:= 40 // mutable variable of type `f32`
variable_with_explicit_array :int:= [] // mutable empty array of `int`s
variable_with_explicit_map_type :int|u16:= {} // mutable empty map of `int` keys to `u16` values

fn main() {
  variable := 2 // ":=" assign at *run time*
  assert add(constant, variable) == 42 // call "add" function at *run time*
  assert add(constant_value, 2) == 22
  assert $add(constant_value, 2) == 22
}
```
