fn main() {
  $if @os.linux && @arch.amd64 {
    println('linux amd64')
  } $else {
    println('other')
  }
}
