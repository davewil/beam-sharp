import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  read_lines(path)
  |> list.map(shortest_period)
  |> int.sum
}

pub fn part2(path: String) -> Int {
  read_lines(path)
  |> string.concat
  |> shortest_period
}

fn read_lines(path: String) -> List(String) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

/// The smallest period p such that all known colors sharing an index
/// modulo p agree.
fn shortest_period(barcode: String) -> Int {
  let chars = string.to_graphemes(barcode)
  let known =
    chars
    |> list.index_map(fn(color, index) { #(index, color) })
    |> list.filter(fn(pair) { pair.1 != "?" })
  search(known, 1, list.length(chars))
}

fn search(known: List(#(Int, String)), period: Int, length: Int) -> Int {
  case period >= length || fits(known, period, dict.new()) {
    True -> period
    False -> search(known, period + 1, length)
  }
}

fn fits(
  known: List(#(Int, String)),
  period: Int,
  slots: Dict(Int, String),
) -> Bool {
  case known {
    [] -> True
    [#(index, color), ..rest] -> {
      let slot = index % period
      case dict.get(slots, slot) {
        Ok(existing) if existing != color -> False
        Ok(_) -> fits(rest, period, slots)
        Error(Nil) -> fits(rest, period, dict.insert(slots, slot, color))
      }
    }
  }
}
