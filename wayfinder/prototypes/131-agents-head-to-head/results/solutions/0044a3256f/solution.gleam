import gleam/dict
import gleam/int
import gleam/list
import gleam/string
import simplifile

fn check(cs: List(#(Int, String)), p: Int, d: dict.Dict(Int, String)) -> Bool {
  case cs {
    [] -> True
    [#(i, c), ..rest] ->
      case dict.get(d, i % p) {
        Ok(x) if x != c -> False
        Ok(_) -> check(rest, p, d)
        Error(_) -> check(rest, p, dict.insert(d, i % p, c))
      }
  }
}

fn solve(s: String) -> Int {
  let cs =
    string.to_graphemes(s)
    |> list.index_map(fn(c, i) { #(i, c) })
    |> list.filter(fn(x) { x.1 != "?" })
  find(cs, 1)
}

fn find(cs: List(#(Int, String)), p: Int) -> Int {
  case check(cs, p, dict.new()) {
    True -> p
    False -> find(cs, p + 1)
  }
}

fn read(path: String) -> List(String) {
  let assert Ok(s) = simplifile.read(path)
  string.split(s, "\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
}

pub fn part1(path: String) -> Int {
  read(path) |> list.map(solve) |> int.sum
}

pub fn part2(path: String) -> Int {
  read(path) |> string.join("") |> solve
}
