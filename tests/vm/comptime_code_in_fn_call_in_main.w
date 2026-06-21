fn wee() string {
  $code 'fn coded() string { return "coded" }'
  return coded()
}

fn main() {
  msg :: wee()

  println(msg)
  assert msg == 'coded'
}
