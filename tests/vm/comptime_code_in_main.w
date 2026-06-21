$code 'fn coded() string { return "coded" }'

fn main() {
  msg :: coded()

  println(msg)
  assert msg == 'coded'
}
