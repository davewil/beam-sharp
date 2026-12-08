import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/order.{type Order}
import gleam/string
import simplifile

/// Product of the three IDs which appear most often.
pub fn part1(path: String) -> Int {
  solve(path, order.reverse(int.compare))
}

/// Product of the three IDs which appear least often.
pub fn part2(path: String) -> Int {
  solve(path, int.compare)
}

/// Orders the distinct IDs by their frequency and multiplies the first three.
fn solve(path: String, by_count: fn(Int, Int) -> Order) -> Int {
  let assert Ok(contents) = simplifile.read(path)

  contents
  |> string.split("\n")
  |> list.filter_map(fn(line) { int.parse(string.trim(line)) })
  |> list.fold(dict.new(), fn(counts, id) {
    dict.upsert(counts, id, fn(count) { option.unwrap(count, 0) + 1 })
  })
  |> dict.to_list
  |> list.sort(fn(a, b) { by_count(a.1, b.1) })
  |> list.take(3)
  |> list.fold(1, fn(product, entry) { product * entry.0 })
}
