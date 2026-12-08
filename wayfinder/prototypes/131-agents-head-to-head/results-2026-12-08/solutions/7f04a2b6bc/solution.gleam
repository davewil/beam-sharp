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
  let buttons = read(path)
  let #(seen, _) =
    list.fold([1, 2, 3], #(set.from_list([0]), [0]), fn(state, _) {
      let #(seen, frontier) = state
      step(buttons, seen, frontier, fn(_) { True })
    })
  sum(seen)
}

pub fn part2(path: String) -> Int {
  let buttons = read(path)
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
      let #(seen, next) = step(buttons, seen, frontier, fn(n) { n <= 9999 })
      explore(buttons, seen, next)
    }
  }
}

// Presses every button on every frontier value, returning all values seen
// and the ones that are new. A disallowed result is ignored, which is the
// same as the button doing nothing.
fn step(
  buttons: List(Button),
  seen: Set(Int),
  frontier: List(Int),
  allowed: fn(Int) -> Bool,
) -> #(Set(Int), List(Int)) {
  use state, value <- list.fold(frontier, #(seen, []))
  use state, button <- list.fold(buttons, state)
  let #(seen, next) = state
  let result = press(button, value)
  case allowed(result) && !set.contains(seen, result) {
    True -> #(set.insert(seen, result), [result, ..next])
    False -> state
  }
}

fn sum(values: Set(Int)) -> Int {
  set.fold(values, 0, int.add)
}

fn press(button: Button, value: Int) -> Int {
  let shown = int.to_string(value)
  case button {
    Append(digits) ->
      case value {
        0 -> number(digits)
        _ -> number(shown <> digits)
      }
    Multiply(by) -> value * by
    Divide(0) -> value
    Divide(by) -> value / by
    Replace(from, to) -> number(string.replace(shown, from, to))
    Octal -> number(int.to_base8(value))
    Backspace -> value / 10
  }
}

// An empty screen (everything replaced by nothing) reads as zero.
fn number(digits: String) -> Int {
  case digits {
    "" -> 0
    _ -> {
      let assert Ok(n) = int.parse(digits)
      n
    }
  }
}

fn read(path: String) -> List(Button) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("]")
  |> list.map(string.trim)
  |> list.filter(fn(token) { token != "" })
  |> list.map(parse)
}

fn parse(token: String) -> Button {
  let body = string.trim(string.replace(token, "[", ""))
  case body {
    "oct" -> Octal
    "bksp" -> Backspace
    "*" <> n -> Multiply(number(n))
    "/" <> n -> Divide(number(n))
    _ ->
      case string.split_once(body, "->") {
        Ok(#(from, to)) -> Replace(from, to)
        Error(_) -> Append(body)
      }
  }
}
