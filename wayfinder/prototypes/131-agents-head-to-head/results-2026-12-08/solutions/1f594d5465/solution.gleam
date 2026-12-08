import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

type Point =
  #(Int, Int)

/// Count the grid-aligned squares.
pub fn part1(path: String) -> Int {
  solve(path, fn(_dx, dy) { dy == 0 })
}

/// Count the squares at any rotation.
pub fn part2(path: String) -> Int {
  solve(path, fn(_dx, dy) { dy >= 0 })
}

// The input is normally a single map. The example files hold several maps
// separated by blank lines, so each is counted separately and then summed.
fn solve(path: String, allowed: fn(Int, Int) -> Bool) -> Int {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.replace("\r", "")
  |> string.split("\n\n")
  |> list.fold(0, fn(total, map) {
    total + count_squares(parse(map), allowed)
  })
}

fn parse(map: String) -> List(Point) {
  map
  |> string.split("\n")
  |> list.filter(fn(line) { line != "" })
  |> list.index_map(fn(line, y) {
    line
    |> string.to_graphemes
    |> list.index_map(fn(char, x) { #(char, #(x, y)) })
    |> list.filter_map(fn(cell) {
      case cell {
        #("#", point) -> Ok(point)
        _ -> Error(Nil)
      }
    })
  })
  |> list.flatten
}

// Every square has exactly one side whose direction (going round the square
// consistently) satisfies dx > 0 and dy >= 0, so counting those sides counts
// each square once.
fn count_squares(trees: List(Point), allowed: fn(Int, Int) -> Bool) -> Int {
  let forest: Set(Point) = set.from_list(trees)
  use total, p <- list.fold(trees, 0)
  use total, q <- list.fold(trees, total)
  let dx = q.0 - p.0
  let dy = q.1 - p.1
  case
    dx > 0
    && allowed(dx, dy)
    && set.contains(forest, #(q.0 - dy, q.1 + dx))
    && set.contains(forest, #(p.0 - dy, p.1 + dx))
  {
    True -> int.add(total, 1)
    False -> total
  }
}
