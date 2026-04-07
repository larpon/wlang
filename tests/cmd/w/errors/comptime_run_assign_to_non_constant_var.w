fn trigger_fn() bool {
  return true
}

clicked := $run trigger_fn() // Invalid W, compile time run/result can not be assigned to a runtime variable (:= vs. ::)
