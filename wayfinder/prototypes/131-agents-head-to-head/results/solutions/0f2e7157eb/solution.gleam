import gleam/dict
import gleam/list
import gleam/string
import simplifile

fn known(s: String) -> List(#(Int, String)) {
  string.to_graphemes(s)
  |> list.index_map(fn(c, i) { #(i, c) })
  |> list.filter(fn(x) { x.1 != "?" })
}

fn ok(k: List(#(Int, String)), p: Int) -> Bool {
  check(k, p, dict.new())
}

fn check(k: List(#(Int, String)), p: Int, d: dict.Dict(Int, String)) -> Bool {
  case k {
    [] -> True
    [#(i, c), ..rest] -> {
      let r = i % p
      case dict.get(d, r) {
        Ok(c2) if c2 != c -> False
        Ok(_) -> check(rest, p, d)
        Error(_) -> check(rest, p, dict.insert(d, r, c))
      }
    }
  }
}

fn solve(s: String) -> Int {
  let n = string.length(s)
  let k = known(s)
  find(k, 1, int_max(n, 1))
}

fn int_max(a: Int, b: Int) -> Int {
  case a > b {
    True -> a
    False -> b
  }
}

fn find(k: List(#(Int, String)), p: Int, n: Int) -> Int {
  case p >= n || ok(k, p) {
    True -> p
    False -> find(k, p + 1, n)
  }
}

fn lines(path: String) -> List(String) {
  let assert Ok(c) = simplifile.read(path)
  string.split(c, "\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
}

pub fn part1(path: String) -> Int {
  lines(path) |> list.map(solve) |> list.fold(0, fn(a, b) { a + b })
}

pub fn part2(path: String) -> Int {
  solve(string.concat(lines(path)))
}
