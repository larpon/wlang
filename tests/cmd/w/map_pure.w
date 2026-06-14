fn main() {
  m := #{1: 10, 2: 20, 3: 30}
  println(m[1])
  println(m[2])
  m[2] = 99
  println(m[2])
  println(m[5])
  println(m.len)

  g := #{0: 0}
  i := 1
  for i < 40 {
    g[i] = i * 2
    i = i + 1
  }
  println(g.len)
  println(g[7])
  println(g[39])

  println(m[1] + m[3])

  s := #{"alpha": 1, "beta": 2}
  s["beta"] = 22
  println(s["alpha"])
  println(s["beta"])
  println(s["zzz"])
  println(s.len)

  ma := #{1: [10, 20, 30]}
  av := ma[1]
  println(av[1])
  mm := #{1: #{2: 3}}
  inner := mm[1]
  println(inner[2])
  am := [#{5: 50}, #{6: 60}]
  am0 := am[0]
  println(am0[5])

  ar := mem.make_arena(u64(1048576))
  aem := #[int]int{allocator: ar.allocator()}
  i := 0
  for i < 20 {
    aem[i] = i * 5
    i = i + 1
  }
  println(aem.len)
  println(aem[7])

  println(1 in m)
  println(7 in m)
  println(7 !in m)
  m.delete(1)
  println(1 in m)
  println(m.len)
  s.delete("alpha")
  println("alpha" in s)
  println(s.len)
}
