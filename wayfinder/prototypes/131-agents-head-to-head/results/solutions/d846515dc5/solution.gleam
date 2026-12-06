import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/string
import simplifile

fn ok(chars: List(String), p: Int) -> Bool {
  check(chars, 0, p, dict.new())
}

fn check(chars: List(String), i: Int, p: Int, seen: Dict(Int, String)) -> Bool {
  case chars {
    [] -> True
    ["?", ..rest] -> check(rest, i + 1, p, seen)
    [c, ..rest] -> {
      let r = i % p
      case dict.get(seen, r) {
        Ok(d) if d != c -> False
        Ok(_) -> check(rest, i + 1, p, seen)
        Error(_) -> check(rest, i + 1, p, dict.insert(seen, r, c))
      }
    }
  }
}

fn minimal(s: String) -> Int {
  let chars = string.to_graphemes(s)
  let n = list.length(chars)
  find(chars, 1, n)
}

fn find(chars: List(String), p: Int, n: Int) -> Int {
  case p >= n || ok(chars, p) {
    True -> int.max(p, 1)
    False -> find(chars, p + 1, n)
  }
}

fn lines(path: String) -> List(String) {
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
}

pub fn part1(path: String) -> Int {
  lines(path) |> list.map(minimal) |> int.sum
}

pub fn part2(path: String) -> Int {
  lines(path) |> string.concat |> minimal
}
