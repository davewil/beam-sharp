import gleam/dict.{type Dict}
import gleam/list
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  read_lines(path)
  |> list.fold(0, fn(total, line) { total + shortest(line) })
}

pub fn part2(path: String) -> Int {
  shortest(string.concat(read_lines(path)))
}

fn read_lines(path: String) -> List(String) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

/// Length of the shortest instruction list that can print the barcode.
fn shortest(barcode: String) -> Int {
  let colors = string.to_graphemes(barcode)
  let known =
    colors
    |> list.index_map(fn(color, i) { #(i, color) })
    |> list.filter(fn(pair) { pair.1 != "?" })
  search(colors, known, 1, list.drop(colors, 1))
}

/// `shifted` is `colors` with the first `period` items dropped.
fn search(
  colors: List(String),
  known: List(#(Int, String)),
  period: Int,
  shifted: List(String),
) -> Int {
  case shifted {
    [] -> period
    [_, ..rest] ->
      // The pairwise test is a cheap filter; `fits` is the full check.
      case agrees(colors, shifted) && fits(known, period, dict.new()) {
        True -> period
        False -> search(colors, known, period + 1, rest)
      }
  }
}

/// No two known colors exactly one period apart differ.
fn agrees(a: List(String), b: List(String)) -> Bool {
  case a, b {
    [x, ..xs], [y, ..ys] ->
      case x == y || x == "?" || y == "?" {
        True -> agrees(xs, ys)
        False -> False
      }
    _, _ -> True
  }
}

/// Every known color in the same residue class is the same.
fn fits(
  known: List(#(Int, String)),
  period: Int,
  seen: Dict(Int, String),
) -> Bool {
  case known {
    [] -> True
    [#(i, color), ..rest] -> {
      let slot = i % period
      case dict.get(seen, slot) {
        Ok(other) ->
          case other == color {
            True -> fits(rest, period, seen)
            False -> False
          }
        Error(Nil) -> fits(rest, period, dict.insert(seen, slot, color))
      }
    }
  }
}
