enum Shape {
  circle
  rectangle
  triangle
}

struct Holder {
  shape Shape
}

fn pick(h Holder) int {
  return match h.shape {
    .circle {
      1
    }
    .rectangle {
      2
    }
    .triangle {
      3
    }
  }
}

fn main() {
  assert pick(Holder{ shape: .circle }) == 1
  assert pick(Holder{ shape: .rectangle }) == 2
  assert pick(Holder{ shape: .triangle }) == 3
}
