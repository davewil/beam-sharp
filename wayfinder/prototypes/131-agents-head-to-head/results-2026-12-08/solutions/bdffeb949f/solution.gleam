import gleam/int
import gleam/list
import gleam/string
import simplifile

pub fn part1(path: String) -> Int {
  lines(path)
  |> list.filter(fn(line) { line != "" })
  |> list.fold(0, fn(total, line) { total + shortest(line) })
}

pub fn part2(path: String) -> Int {
  lines(path)
  |> string.concat
  |> shortest
}

fn lines(path: String) -> List(String) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.map(string.trim)
}

/// Length of the shortest repeating instruction list for a barcode.
/// Each colour is held as a bitmask of the positions where it appears.
fn shortest(barcode: String) -> Int {
  let chars = string.to_graphemes(barcode)
  let length = list.length(chars)
  let masks =
    ["r", "o", "y", "g", "b", "v"]
    |> list.map(fn(colour) { mask(chars, colour) })
  search(masks, length, 1)
}

fn mask(chars: List(String), colour: String) -> Int {
  // Folding from the end of the list makes the first character bit 0.
  list.fold_right(chars, 0, fn(acc, char) {
    let shifted = int.bitwise_shift_left(acc, 1)
    case char == colour {
      True -> shifted + 1
      False -> shifted
    }
  })
}

fn search(masks: List(Int), length: Int, period: Int) -> Int {
  case period >= length || fits(masks, length, period, 0) {
    True -> period
    False -> search(masks, length, period + 1)
  }
}

/// A period fits if no residue class contains two different colours.
fn fits(masks: List(Int), length: Int, period: Int, seen: Int) -> Bool {
  case masks {
    [] -> True
    [first, ..rest] -> {
      let low = int.bitwise_shift_left(1, period) - 1
      let residues = int.bitwise_and(spread(first, length, period), low)
      case int.bitwise_and(seen, residues) {
        0 -> fits(rest, length, period, int.bitwise_or(seen, residues))
        _ -> False
      }
    }
  }
}

/// ORs together all shifts of the mask by multiples of the period, doubling
/// the step each time.
fn spread(bits: Int, length: Int, step: Int) -> Int {
  case step < length {
    True ->
      spread(
        int.bitwise_or(bits, int.bitwise_shift_right(bits, step)),
        length,
        step * 2,
      )
    False -> bits
  }
}
