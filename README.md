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

constant :: 40 // "::" assign at *compile time*
constant_value :: $add(2, constant / 2) // == 22, call "add" function at *compile time* and assign value

fn main() {
  variable := 2 // ":=" assign at *run time*
  assert add(constant, variable) == 42 // call "add" function at *run time*
  assert add(constant_value, 2) == 22
  assert $add(constant_value, 2) == 22
}
```
