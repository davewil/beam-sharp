import gleam/int
import gleam/list
import gleam/string
import simplifile

fn idx(c: String) -> Int {
  case c {
    "r" -> 0
    "o" -> 1
    "y" -> 2
    "g" -> 3
    "b" -> 4
    _ -> 5
  }
}

fn dist(from: Int, to: Int) -> Int {
  case { { to - from } % 6 + 6 } % 6 {
    0 -> 6
    d -> d
  }
}

fn programs(path: String) -> List(List(Int)) {
  let assert Ok(s) = simplifile.read(path)
  s
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
  |> list.map(fn(l) { l |> string.to_graphemes |> list.map(idx) })
}

fn run1(p: List(Int)) -> Int {
  let #(_, total) =
    list.fold(p, #(0, 0), fn(acc, t) { #(t, acc.1 + dist(acc.0, t)) })
  total
}

fn run2(p: List(Int)) -> Int {
  go(p, 0, 0)
}

fn go(rem: List(Int), cur: Int, total: Int) -> Int {
  case rem {
    [] -> total
    [first, ..rest] -> {
      let best =
        list.fold(rest, first, fn(b, t) {
          case dist(cur, t) > dist(cur, b) {
            True -> t
            False -> b
          }
        })
      let assert Ok(left) = remove_one(rem, best)
      go(left, best, total + dist(cur, best))
    }
  }
}

fn remove_one(l: List(Int), x: Int) -> Result(List(Int), Nil) {
  case l {
    [] -> Error(Nil)
    [h, ..t] if h == x -> Ok(t)
    [h, ..t] ->
      case remove_one(t, x) {
        Ok(r) -> Ok([h, ..r])
        Error(e) -> Error(e)
      }
  }
}

pub fn part1(path: String) -> Int {
  programs(path) |> list.map(run1) |> int.sum
}

pub fn part2(path: String) -> Int {
  programs(path) |> list.map(run2) |> int.sum
}
