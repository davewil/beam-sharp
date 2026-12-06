import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/option
import gleam/string
import simplifile

fn sorted_counts(path: String) -> List(#(Int, Int)) {
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.split("\n")
  |> list.filter_map(fn(l) { int.parse(string.trim(l)) })
  |> list.fold(dict.new(), fn(d, id) {
    dict.upsert(d, id, fn(o) { option.unwrap(o, 0) + 1 })
  })
  |> dict.to_list
  |> list.sort(fn(a, b) {
    case int.compare(a.1, b.1) {
      order.Eq -> int.compare(a.0, b.0)
      o -> o
    }
  })
}

fn product(l: List(#(Int, Int))) -> Int {
  l |> list.take(3) |> list.fold(1, fn(acc, p) { acc * p.0 })
}

pub fn part1(path: String) -> Int {
  sorted_counts(path) |> list.reverse |> product
}

pub fn part2(path: String) -> Int {
  sorted_counts(path) |> product
}
