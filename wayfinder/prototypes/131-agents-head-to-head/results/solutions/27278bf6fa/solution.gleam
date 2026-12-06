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

fn programs(path: String) -> List(List(Int)) {
  let assert Ok(s) = simplifile.read(path)
  s
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
  |> list.map(fn(l) { l |> string.to_graphemes |> list.map(idx) })
}

fn dist(from: Int, to: Int) -> Int {
  { { to - from - 1 + 12 } % 6 } + 1
}

fn run(prog: List(Int)) -> Int {
  let #(_, total) =
    list.fold(prog, #(0, 0), fn(acc, c) { #(c, acc.1 + dist(acc.0, c)) })
  total
}

pub fn part1(path: String) -> Int {
  programs(path) |> list.map(run) |> int.sum
}

fn greedy(prog: List(Int)) -> Int {
  let counts =
    [0, 1, 2, 3, 4, 5]
    |> list.map(fn(c) { list.count(prog, fn(x) { x == c }) })
  go(0, counts, list.length(prog), 0)
}

fn go(pos: Int, counts: List(Int), left: Int, total: Int) -> Int {
  case left {
    0 -> total
    _ -> {
      let d =
        list.find([6, 5, 4, 3, 2, 1], fn(d) {
          let assert Ok(n) = list.drop(counts, { pos + d } % 6) |> list.first
          n > 0
        })
      let assert Ok(d) = d
      let c = { pos + d } % 6
      let counts =
        list.index_map(counts, fn(n, i) {
          case i == c {
            True -> n - 1
            False -> n
          }
        })
      go(c, counts, left - 1, total + d)
    }
  }
}

pub fn part2(path: String) -> Int {
  programs(path) |> list.map(greedy) |> int.sum
}
