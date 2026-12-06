import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/string
import simplifile

fn counts(path: String) -> List(#(Int, Int)) {
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.split("\n")
  |> list.filter_map(fn(l) { int.parse(string.trim(l)) })
  |> list.fold(dict.new(), fn(d, x) {
    dict.upsert(d, x, fn(o) { option.unwrap(o, 0) + 1 })
  })
  |> dict.to_list
}

fn product(items: List(#(Int, Int)), ascending: Bool) -> Int {
  items
  |> list.sort(fn(a, b) {
    case ascending {
      True -> int.compare(a.1, b.1)
      False -> int.compare(b.1, a.1)
    }
  })
  |> list.take(3)
  |> list.fold(1, fn(acc, p) { acc * p.0 })
}

pub fn part1(path: String) -> Int {
  product(counts(path), False)
}

pub fn part2(path: String) -> Int {
  product(counts(path), True)
}
