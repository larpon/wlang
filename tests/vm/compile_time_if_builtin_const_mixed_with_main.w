debug :: true

fn main() {
  $if @os.linux && debug {
    println('linux debug')
    assert true
  } $else {
    println('other')
    assert true
  }
}
