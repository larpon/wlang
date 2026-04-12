fn main() {
  $if @arch.amd64 {
    println('amd64')
    assert true
  } $else $if @arch.arm64 {
    println('arm64')
    assert true
  } $else {
    println('other arch')
    assert true
  }
}
