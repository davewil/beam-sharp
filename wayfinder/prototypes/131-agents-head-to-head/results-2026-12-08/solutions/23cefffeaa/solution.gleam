import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order.{type Order}
import gleam/result
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  product_of_three(path, fn(a, b) { int.compare(b, a) })
}

pub fn part2(path: String) -> Int {
  product_of_three(path, int.compare)
}

/// Multiplies the three IDs that come first when ordered by their counts.
fn product_of_three(path: String, by_count: fn(Int, Int) -> Order) -> Int {
  read_ids(path)
  |> list.fold(dict.new(), fn(counts, id) {
    dict.upsert(counts, id, fn(count) {
      case count {
        Some(n) -> n + 1
        None -> 1
      }
    })
  })
  |> dict.to_list
  |> list.sort(fn(a, b) { by_count(a.1, b.1) })
  |> list.take(3)
  |> list.fold(1, fn(product, entry) { product * entry.0 })
}

fn read_ids(path: String) -> List(Int) {
  let assert Ok(contents) = simplifile.read(path)
  contents
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
  |> list.map(fn(line) {
    int.parse(line)
    |> result.lazy_unwrap(fn() { panic as { "Invalid ID: " <> line } })
  })
}
