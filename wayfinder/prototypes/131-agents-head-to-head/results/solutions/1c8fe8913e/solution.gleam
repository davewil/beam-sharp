import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

type Button {
  Append(String)
  Mul(Int)
  Div(Int)
  Replace(String, String)
  Oct
  Bksp
}

fn parse(path: String) -> List(Button) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split(" ")
  |> list.flat_map(string.split(_, "\n"))
  |> list.map(string.trim)
  |> list.filter(fn(s) { s != "" })
  |> list.map(fn(tok) {
    let inner = tok |> string.drop_start(1) |> string.drop_end(1)
    case inner {
      "oct" -> Oct
      "bksp" -> Bksp
      "*" <> n -> {
        let assert Ok(v) = int.parse(n)
        Mul(v)
      }
      "/" <> n -> {
        let assert Ok(v) = int.parse(n)
        Div(v)
      }
      _ ->
        case string.split(inner, "->") {
          [a, b] -> Replace(a, b)
          _ -> Append(inner)
        }
    }
  })
}

fn parse_int(s: String) -> Int {
  case s {
    "" -> 0
    _ -> {
      let assert Ok(v) = int.parse(s)
      v
    }
  }
}

fn apply(b: Button, v: Int) -> Int {
  case b {
    Append(a) ->
      case v {
        0 -> parse_int(a)
        _ -> parse_int(int.to_string(v) <> a)
      }
    Mul(a) -> v * a
    Div(a) ->
      case a {
        0 -> v
        _ -> v / a
      }
    Replace(a, c) -> int.to_string(v) |> string.replace(a, c) |> parse_int
    Oct -> int.to_base_string(v, 8) |> unwrap |> parse_int
    Bksp -> int.to_string(v) |> string.drop_end(1) |> parse_int
  }
}

fn unwrap(r: Result(String, a)) -> String {
  let assert Ok(s) = r
  s
}

fn step(buttons: List(Button), frontier: Set(Int), limit: Bool) -> Set(Int) {
  set.fold(frontier, set.new(), fn(acc, v) {
    list.fold(buttons, acc, fn(acc, b) {
      let n = apply(b, v)
      case limit && n > 9999 {
        True -> set.insert(acc, v)
        False -> set.insert(acc, n)
      }
    })
  })
}

pub fn part1(path: String) -> Int {
  let buttons = parse(path)
  let start = set.from_list([0])
  let #(all, _) =
    list.fold([1, 2, 3], #(start, start), fn(st, _) {
      let #(all, frontier) = st
      let next = step(buttons, frontier, False)
      #(set.union(all, next), next)
    })
  set.fold(all, 0, int.add)
}

pub fn part2(path: String) -> Int {
  let buttons = parse(path)
  let start = set.from_list([0])
  loop(buttons, start, start)
  |> set.fold(0, int.add)
}

fn loop(buttons: List(Button), all: Set(Int), frontier: Set(Int)) -> Set(Int) {
  let next = step(buttons, frontier, True) |> set.difference(all)
  case set.size(next) {
    0 -> all
    _ -> loop(buttons, set.union(all, next), next)
  }
}
