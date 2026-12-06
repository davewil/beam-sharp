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
  case { to - from + 6 } % 6 {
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
  |> list.map(fn(l) { string.to_graphemes(l) |> list.map(idx) })
}

fn travel(p: List(Int)) -> Int {
  let #(_, total) =
    list.fold(p, #(0, 0), fn(acc, c) { #(c, acc.1 + dist(acc.0, c)) })
  total
}

fn greedy(p: List(Int)) -> Int {
  let counts =
    [0, 1, 2, 3, 4, 5]
    |> list.map(fn(c) { #(c, list.count(p, fn(x) { x == c })) })
  go(0, counts, 0)
}

fn go(pos: Int, counts: List(#(Int, Int)), total: Int) -> Int {
  let avail = list.filter(counts, fn(c) { c.1 > 0 })
  case avail {
    [] -> total
    _ -> {
      let best =
        list.fold(avail, #(-1, -1), fn(b, c) {
          let d = dist(pos, c.0)
          case d > b.1 {
            True -> #(c.0, d)
            False -> b
          }
        })
      let counts2 =
        list.map(counts, fn(c) {
          case c.0 == best.0 {
            True -> #(c.0, c.1 - 1)
            False -> c
          }
        })
      go(best.0, counts2, total + best.1)
    }
  }
}

pub fn part1(path: String) -> Int {
  programs(path) |> list.map(travel) |> int.sum
}

pub fn part2(path: String) -> Int {
  programs(path) |> list.map(greedy) |> int.sum
}
