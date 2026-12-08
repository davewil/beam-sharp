import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  let #(_, total) =
    list.fold(read_program(path), #(0, 0), fn(state, color) {
      let #(position, total) = state
      #(color, total + distance(position, color))
    })
  total
}

pub fn part2(path: String) -> Int {
  let counts =
    list.fold(read_program(path), dict.new(), fn(counts, color) {
      dict.upsert(counts, color, fn(existing) {
        case existing {
          Some(n) -> n + 1
          None -> 1
        }
      })
    })
  travel_greedily(counts, 0, 0)
}

/// Repeatedly use the remaining instruction which moves the robot furthest.
fn travel_greedily(counts: Dict(Int, Int), position: Int, total: Int) -> Int {
  // Preference order: same color (6), then one behind (5), and so on.
  let next =
    [0, 5, 4, 3, 2, 1]
    |> list.map(fn(offset) { { position + offset } % 6 })
    |> list.find(fn(color) { result.unwrap(dict.get(counts, color), 0) > 0 })

  case next {
    Error(Nil) -> total
    Ok(color) -> {
      let remaining = result.unwrap(dict.get(counts, color), 0) - 1
      travel_greedily(
        dict.insert(counts, color, remaining),
        color,
        total + distance(position, color),
      )
    }
  }
}

/// Distance from a waypoint to the very next waypoint of the given color (1-6).
fn distance(from: Int, to: Int) -> Int {
  let assert Ok(offset) = int.modulo(to - from - 1, 6)
  offset + 1
}

/// Read the whole file as one program, ignoring surrounding whitespace and
/// line breaks.
fn read_program(path: String) -> List(Int) {
  let assert Ok(contents) = simplifile.read(path)
  contents
  |> string.to_graphemes
  |> list.filter(fn(char) { string.trim(char) != "" })
  |> list.map(color_index)
}

fn color_index(color: String) -> Int {
  case color {
    "r" -> 0
    "o" -> 1
    "y" -> 2
    "g" -> 3
    "b" -> 4
    "v" -> 5
    _ -> panic as { "unknown color: " <> color }
  }
}
