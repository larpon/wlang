mode_a :: true
mode_b :: false

$if mode_a {
  $if mode_b {
    $println('a and b')
  } $else {
    $println('a only')
  }
} $else {
  $println('neither')
}

fn main() {
  result := 0
  $if mode_a {
    result = 1
  } $else {
    result = 2
  }
  assert result == 1
}
