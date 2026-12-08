import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  read_program(path)
  |> list.fold(0, fn(position, color) {
    position + distance(position, color)
  })
}

pub fn part2(path: String) -> Int {
  let counts =
    read_program(path)
    |> list.fold(dict.new(), fn(counts, color) {
      dict.upsert(counts, color, fn(count) {
        case count {
          Some(n) -> n + 1
          None -> 1
        }
      })
    })
  travel_furthest(counts, 0)
}

/// Reads the file as a single program, as color indices.
/// Characters that are not colors (such as newlines) are skipped.
fn read_program(path: String) -> List(Int) {
  let assert Ok(contents) = simplifile.read(path)
  contents
  |> string.to_graphemes
  |> list.filter_map(color_index)
}

fn color_index(letter: String) -> Result(Int, Nil) {
  case letter {
    "r" -> Ok(0)
    "o" -> Ok(1)
    "y" -> Ok(2)
    "g" -> Ok(3)
    "b" -> Ok(4)
    "v" -> Ok(5)
    _ -> Error(Nil)
  }
}

/// Distance from `position` to the very next waypoint of `color`(1 to 6).
fn distance(position: Int, color: Int) -> Int {
  { color - position % 6 + 5 } % 6 + 1
}

/// Greedily uses the remaining instruction that moves the robot furthest,
/// returning the final position.
fn travel_furthest(counts: Dict(Int, Int), position: Int) -> Int {
  let best =
    [6, 5, 4, 3, 2, 1]
    |> list.find_map(fn(step) {
      let color = { position + step } % 6
      case result.unwrap(dict.get(counts, color), 0) {
        0 -> Error(Nil)
        n -> Ok(#(step, color, n))
      }
    })

  case best {
    Ok(#(step, color, n)) ->
      travel_furthest(dict.insert(counts, color, n - 1), position + step)
    Error(Nil) -> position
  }
}
