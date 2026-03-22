enum Type {
  circle
  rectangle
  triangle
}

t :: Type.circle

if t == .circle {
  assert t == .circle
} else if t == .rectangle {
  assert t == .rectangle
} else if t == .triangle {
  assert t == .triangle
}
