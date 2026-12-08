import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

type Button {
  Append(String)
  Multiply(Int)
  Divide(Int)
  Replace(String, String)
  Octal
  Backspace
}

pub fn part1(path: String) -> Int {
  let buttons = read_buttons(path)
  let #(seen, _) =
    list.fold([1, 2, 3], #(set.from_list([0]), [0]), fn(state, _) {
      let #(seen, frontier) = state
      expand(buttons, seen, frontier, fn(_) { True })
    })
  sum(seen)
}

pub fn part2(path: String) -> Int {
  let buttons = read_buttons(path)
  sum(explore(buttons, set.from_list([0]), [0]))
}

fn explore(
  buttons: List(Button),
  seen: Set(Int),
  frontier: List(Int),
) -> Set(Int) {
  case frontier {
    [] -> seen
    _ -> {
      // A press that would overflow the screen does nothing, so it adds no
      // new value and can simply be discarded.
      let #(seen, next) =
        expand(buttons, seen, frontier, fn(value) { value <= 9999 })
      explore(buttons, seen, next)
    }
  }
}

/// Press every button on every frontier value, returning the updated set of
/// seen values and the newly discovered ones.
fn expand(
  buttons: List(Button),
  seen: Set(Int),
  frontier: List(Int),
  allowed: fn(Int) -> Bool,
) -> #(Set(Int), List(Int)) {
  list.fold(frontier, #(seen, []), fn(state, value) {
    list.fold(buttons, state, fn(state, button) {
      let #(seen, next) = state
      let result = press(button, value)
      case allowed(result) && !set.contains(seen, result) {
        True -> #(set.insert(seen, result), [result, ..next])
        False -> state
      }
    })
  })
}

fn sum(values: Set(Int)) -> Int {
  set.fold(values, 0, int.add)
}

fn press(button: Button, value: Int) -> Int {
  case button {
    Append(digits) ->
      case value {
        0 -> to_int(digits)
        _ -> to_int(int.to_string(value) <> digits)
      }
    Multiply(factor) -> value * factor
    // Division by zero is treated as having no effect.
    Divide(0) -> value
    Divide(divisor) -> value / divisor
    Replace(from, to) ->
      to_int(string.replace(int.to_string(value), each: from, with: to))
    Octal -> to_int(int.to_base8(value))
    Backspace -> value / 10
  }
}

/// An empty screen (possible after replacing digits with nothing) shows 0.
fn to_int(digits: String) -> Int {
  case digits {
    "" -> 0
    _ -> {
      let assert Ok(value) = int.parse(digits)
      value
    }
  }
}

fn read_buttons(path: String) -> List(Button) {
  let assert Ok(contents) = simplifile.read(path)
  // Every button is enclosed in brackets, whatever separates them.
  contents
  |> string.split("]")
  |> list.filter_map(fn(chunk) {
    case string.split_once(chunk, "[") {
      Ok(#(_, label)) -> Ok(parse_button(string.trim(label)))
      Error(Nil) -> Error(Nil)
    }
  })
}

fn parse_button(label: String) -> Button {
  case label {
    "oct" -> Octal
    "bksp" -> Backspace
    "*" <> number -> Multiply(to_int(number))
    "/" <> number -> Divide(to_int(number))
    _ ->
      case string.split_once(label, "->") {
        Ok(#(from, to)) -> Replace(from, to)
        Error(Nil) -> {
          let assert Ok(_) = int.parse(label)
          Append(label)
        }
      }
  }
}
