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

fn parse_button(tok: String) -> Result(Button, Nil) {
  let inner =
    tok |> string.replace("[", "") |> string.replace("]", "") |> string.trim
  case inner {
    "oct" -> Ok(Oct)
    "bksp" -> Ok(Bksp)
    "*" <> n -> int.parse(n) |> result_map(Mul)
    "/" <> n -> int.parse(n) |> result_map(Div)
    _ ->
      case string.split(inner, "->") {
        [a, b] -> Ok(Replace(a, b))
        _ ->
          case int.parse(inner) {
            Ok(_) -> Ok(Append(inner))
            Error(_) -> Error(Nil)
          }
      }
  }
}

fn result_map(r: Result(a, Nil), f: fn(a) -> b) -> Result(b, Nil) {
  case r {
    Ok(x) -> Ok(f(x))
    Error(e) -> Error(e)
  }
}

fn read(path: String) -> List(Button) {
  let assert Ok(s) = simplifile.read(path)
  s
  |> string.split(" ")
  |> list.flat_map(string.split(_, "\n"))
  |> list.map(string.trim)
  |> list.filter(fn(t) { t != "" })
  |> list.filter_map(parse_button)
}

fn parse(s: String) -> Int {
  case int.parse(s) {
    Ok(n) -> n
    Error(_) -> 0
  }
}

fn apply(b: Button, v: Int) -> Int {
  case b {
    Append(a) ->
      case v {
        0 -> parse(a)
        _ -> parse(int.to_string(v) <> a)
      }
    Mul(a) -> v * a
    Div(a) ->
      case a {
        0 -> v
        _ -> v / a
      }
    Replace(a, c) -> parse(string.replace(int.to_string(v), a, c))
    Oct -> parse(int.to_base_string(v, 8) |> unwrap)
    Bksp -> parse(string.drop_end(int.to_string(v), 1))
  }
}

fn unwrap(r: Result(String, a)) -> String {
  case r {
    Ok(s) -> s
    Error(_) -> "0"
  }
}

fn step(bs: List(Button), v: Int, limit: Bool) -> List(Int) {
  list.map(bs, fn(b) {
    let r = apply(b, v)
    case limit && r > 9999 {
      True -> v
      False -> r
    }
  })
}

fn sum(s: Set(Int)) -> Int {
  set.fold(s, 0, fn(a, b) { a + b })
}

fn expand(
  bs: List(Button),
  seen: Set(Int),
  frontier: List(Int),
  limit: Bool,
) -> #(Set(Int), List(Int)) {
  let next =
    frontier
    |> list.flat_map(step(bs, _, limit))
    |> list.unique
    |> list.filter(fn(x) { !set.contains(seen, x) })
  #(set.union(seen, set.from_list(next)), next)
}

pub fn part1(path: String) -> Int {
  let bs = read(path)
  let #(seen, _) =
    list.fold([1, 2, 3], #(set.from_list([0]), [0]), fn(acc, _) {
      expand(bs, acc.0, acc.1, False)
    })
  sum(seen)
}

pub fn part2(path: String) -> Int {
  let bs = read(path)
  sum(loop(bs, set.from_list([0]), [0]))
}

fn loop(bs: List(Button), seen: Set(Int), frontier: List(Int)) -> Set(Int) {
  case frontier {
    [] -> seen
    _ -> {
      let #(s, n) = expand(bs, seen, frontier, True)
      loop(bs, s, n)
    }
  }
}
