import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/option
import gleam/string
import simplifile

fn counts(path: String) -> List(#(Int, Int)) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.filter_map(fn(l) { int.parse(string.trim(l)) })
  |> list.fold(dict.new(), fn(d, id) {
    dict.upsert(d, id, fn(o) { option.unwrap(o, 0) + 1 })
  })
  |> dict.to_list
}

fn product(items: List(#(Int, Int))) -> Int {
  items |> list.take(3) |> list.fold(1, fn(acc, p) { acc * p.0 })
}

pub fn part1(path: String) -> Int {
  counts(path)
  |> list.sort(fn(a, b) { int.compare(b.1, a.1) |> order.break_tie(int.compare(a.0, b.0)) })
  |> product
}

pub fn part2(path: String) -> Int {
  counts(path)
  |> list.sort(fn(a, b) { int.compare(a.1, b.1) |> order.break_tie(int.compare(a.0, b.0)) })
  |> product
}
