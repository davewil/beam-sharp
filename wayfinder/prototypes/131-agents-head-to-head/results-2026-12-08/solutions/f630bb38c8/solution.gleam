import gleam/dict.{type Dict}
import gleam/list
import gleam/result
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  let #(_, total) =
    list.fold(read_program(path), #(0, 0), fn(state, target) {
      let #(position, total) = state
      // Distance is always in 1..6: staying on the same color means 6.
      let distance = { target - position + 5 } % 6 + 1
      #(target, total + distance)
    })
  total
}

pub fn part2(path: String) -> Int {
  let counts =
    list.fold(read_program(path), dict.new(), fn(counts, color) {
      dict.insert(counts, color, count(counts, color) + 1)
    })
  travel(counts, 0, 0)
}

/// Greedily use the remaining instruction which moves the furthest.
fn travel(counts: Dict(Int, Int), position: Int, total: Int) -> Int {
  let best =
    list.find([6, 5, 4, 3, 2, 1], fn(distance) {
      count(counts, { position + distance } % 6) > 0
    })
  case best {
    Error(Nil) -> total
    Ok(distance) -> {
      let color = { position + distance } % 6
      let counts = dict.insert(counts, color, count(counts, color) - 1)
      travel(counts, color, total + distance)
    }
  }
}

fn count(counts: Dict(Int, Int), color: Int) -> Int {
  dict.get(counts, color) |> result.unwrap(0)
}

/// Read the program as color indices. Whitespace and other characters are
/// ignored.
fn read_program(path: String) -> List(Int) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.to_graphemes
  |> list.filter_map(fn(letter) {
    case letter {
      "r" -> Ok(0)
      "o" -> Ok(1)
      "y" -> Ok(2)
      "g" -> Ok(3)
      "b" -> Ok(4)
      "v" -> Ok(5)
      _ -> Error(Nil)
    }
  })
}
