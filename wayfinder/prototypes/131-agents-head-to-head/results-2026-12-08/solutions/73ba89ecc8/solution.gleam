import gleam/int
import gleam/list
import gleam/set
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  // Only horizontal first edges give grid-aligned squares.
  solve(path, fn(dy) { dy == 0 })
}

pub fn part2(path: String) -> Int {
  solve(path, fn(_dy) { True })
}

/// Sums the squares of every map in the file (maps are separated by blank
/// lines). `allowed` filters edges by their vertical component.
fn solve(path: String, allowed: fn(Int) -> Bool) -> Int {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.replace("\r", "")
  |> string.split("\n\n")
  |> list.map(fn(block) { count_squares(parse(block), allowed) })
  |> int.sum
}

fn parse(block: String) -> List(#(Int, Int)) {
  block
  |> string.trim
  |> string.split("\n")
  |> list.index_map(fn(line, y) {
    line
    |> string.to_graphemes
    |> list.index_map(fn(char, x) { #(char, #(x, y)) })
    |> list.filter_map(fn(cell) {
      case cell {
        #("#", position) -> Ok(position)
        _ -> Error(Nil)
      }
    })
  })
  |> list.flatten
}

/// Each square has exactly one corner from which the edge to the next corner
/// (in a fixed rotational order) has dx > 0 and dy >= 0, so it is counted once.
fn count_squares(trees: List(#(Int, Int)), allowed: fn(Int) -> Bool) -> Int {
  let lookup = set.from_list(trees)
  use total, a <- list.fold(trees, 0)
  use count, b <- list.fold(trees, total)
  let dx = b.0 - a.0
  let dy = b.1 - a.1
  case
    dx > 0
    && dy >= 0
    && allowed(dy)
    && set.contains(lookup, #(a.0 - dy, a.1 + dx))
    && set.contains(lookup, #(b.0 - dy, b.1 + dx))
  {
    True -> count + 1
    False -> count
  }
}
