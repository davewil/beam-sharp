import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

type Button {
  Append(digits: String)
  Multiply(by: Int)
  Divide(by: Int)
  Replace(from: String, to: String)
  Octal
  Backspace
}

pub fn part1(path: String) -> Int {
  let buttons = read_buttons(path)
  let start = set.from_list([0])
  explore_steps(buttons, start, start, 3)
  |> sum
}

pub fn part2(path: String) -> Int {
  let buttons = read_buttons(path)
  explore_all(buttons, set.from_list([0]), [0])
  |> sum
}

fn sum(values: Set(Int)) -> Int {
  set.fold(values, 0, int.add)
}

fn explore_steps(
  buttons: List(Button),
  seen: Set(Int),
  frontier: Set(Int),
  steps: Int,
) -> Set(Int) {
  case steps {
    0 -> seen
    _ -> {
      let next =
        set.to_list(frontier)
        |> list.flat_map(fn(value) { list.map(buttons, press(value, _)) })
        |> set.from_list
      explore_steps(buttons, set.union(seen, next), next, steps - 1)
    }
  }
}

fn explore_all(
  buttons: List(Button),
  seen: Set(Int),
  pending: List(Int),
) -> Set(Int) {
  case pending {
    [] -> seen
    [value, ..rest] -> {
      let #(seen, pending) =
        list.fold(buttons, #(seen, rest), fn(state, button) {
          let #(seen, pending) = state
          let next = press(value, button)
          // A press that would overflow the four-digit screen does nothing.
          case next > 9999 || set.contains(seen, next) {
            True -> state
            False -> #(set.insert(seen, next), [next, ..pending])
          }
        })
      explore_all(buttons, seen, pending)
    }
  }
}

fn press(value: Int, button: Button) -> Int {
  let shown = int.to_string(value)
  case button {
    Append(digits) ->
      case value {
        0 -> to_int(digits)
        _ -> to_int(shown <> digits)
      }
    Multiply(by) -> value * by
    Divide(by) -> value / by
    Replace(from, to) -> to_int(string.replace(shown, from, to))
    Octal -> to_int(int.to_base8(value))
    Backspace -> value / 10
  }
}

fn to_int(digits: String) -> Int {
  let assert Ok(n) = int.parse(digits)
  n
}

fn read_buttons(path: String) -> List(Button) {
  let assert Ok(text) = simplifile.read(path)
  // Every button is enclosed in brackets, whatever separates them.
  text
  |> string.split("[")
  |> list.drop(1)
  |> list.map(fn(chunk) {
    let assert Ok(#(label, _)) = string.split_once(chunk, "]")
    parse_button(string.trim(label))
  })
}

fn parse_button(label: String) -> Button {
  case label {
    "oct" -> Octal
    "bksp" -> Backspace
    "*" <> n -> Multiply(to_int(n))
    "/" <> n -> Divide(to_int(n))
    _ ->
      case string.split_once(label, "->") {
        Ok(#(from, to)) -> Replace(from, to)
        Error(_) -> {
          // Fail loudly on an unknown button.
          let _ = to_int(label)
          Append(label)
        }
      }
  }
}
