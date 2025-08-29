a := 1
{
  b :: 0
  {
    c :: 1
    b = 2 // errors OK but:
    // TODO: also gives: "could not declare variable "b" another variable with this name exists. Shadowing is not allowed"
  }
}
