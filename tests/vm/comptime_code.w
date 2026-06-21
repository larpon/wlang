$code 'fn coded() string { return "coded" }'

msg :: coded()

println(msg)
assert msg == 'coded'
