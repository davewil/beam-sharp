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
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.split(" ")
  |> list.flat_map(string.split(_, "\n"))
  |> list.map(string.trim)
  |> list.filter(fn(s) { s != "" })
  |> list.map(fn(tok) {
    let inner = tok |> string.replace("[", "") |> string.replace("]", "")
    case inner {
      "oct" -> Oct
      "bksp" -> Bksp
      "*" <> n -> Mul(parse_int(n))
      "/" <> n -> Div(parse_int(n))
      _ ->
        case string.split(inner, "->") {
          [a, b] -> Replace(a, b)
          _ -> Append(inner)
        }
    }
  })
}

fn parse_int(s: String) -> Int {
  let assert Ok(v) = int.parse(s)
  v
}

fn press(b: Button, v: Int) -> Int {
  let s = int.to_string(v)
  case b {
    Append(a) ->
      case v {
        0 -> parse_int(a)
        _ -> parse_int(s <> a)
      }
    Mul(a) -> v * a
    Div(a) -> v / a
    Replace(a, c) -> parse_int(string.replace(s, a, c))
    Oct -> parse_int(int.to_base8(v))
    Bksp ->
      case string.drop_end(s, 1) {
        "" -> 0
        r -> parse_int(r)
      }
  }
}

fn step(bs: List(Button), v: Int, limit: Bool) -> List(Int) {
  list.filter_map(bs, fn(b) {
    let r = press(b, v)
    case limit && r > 9999 {
      True -> Error(Nil)
      False -> Ok(r)
    }
  })
}

fn expand(
  bs: List(Button),
  seen: Set(Int),
  frontier: List(Int),
  limit: Bool,
) -> #(Set(Int), List(Int)) {
  let next = frontier |> list.flat_map(step(bs, _, limit)) |> list.unique
  let new = list.filter(next, fn(x) { !set.contains(seen, x) })
  #(set.union(seen, set.from_list(new)), new)
}

pub fn part1(path: String) -> Int {
  let bs = parse(path)
  let #(seen, _) =
    list.fold([1, 2, 3], #(set.from_list([0]), [0]), fn(acc, _) {
      expand(bs, acc.0, acc.1, False)
    })
  set.fold(seen, 0, int.add)
}

fn closure(bs: List(Button), seen: Set(Int), frontier: List(Int)) -> Set(Int) {
  case frontier {
    [] -> seen
    _ -> {
      let #(s, f) = expand(bs, seen, frontier, True)
      closure(bs, s, f)
    }
  }
}

pub fn part2(path: String) -> Int {
  let bs = parse(path)
  closure(bs, set.from_list([0]), [0]) |> set.fold(0, int.add)
}
