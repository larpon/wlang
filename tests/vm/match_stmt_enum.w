enum Shape {
  circle
  rectangle
  triangle
}

s :: Shape.rectangle

match s {
  .circle {
    assert false
  }
  .rectangle {
    assert s == .rectangle
  }
  .triangle {
    assert false
  }
}
