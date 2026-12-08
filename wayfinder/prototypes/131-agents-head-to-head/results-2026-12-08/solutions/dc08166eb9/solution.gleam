import gleam/dict
import gleam/int
import gleam/list
import gleam/option
import gleam/order
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  product_of_three(path, order.reverse(int.compare))
}

pub fn part2(path: String) -> Int {
  product_of_three(path, int.compare)
}

/// Multiply the first three IDs after sorting by their number of occurrences.
fn product_of_three(
  path: String,
  by_count: fn(Int, Int) -> order.Order,
) -> Int {
  let assert Ok(contents) = simplifile.read(path)

  contents
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
  |> list.map(fn(line) {
    let assert Ok(id) = int.parse(line)
    id
  })
  |> list.fold(dict.new(), fn(counts, id) {
    dict.upsert(counts, id, fn(count) {
      case count {
        option.Some(n) -> n + 1
        option.None -> 1
      }
    })
  })
  |> dict.to_list
  |> list.sort(fn(a, b) { by_count(a.1, b.1) })
  |> list.take(3)
  |> list.fold(1, fn(product, entry) { product * entry.0 })
}
