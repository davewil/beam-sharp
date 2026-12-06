import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

fn parse(block: String) -> List(#(Int, Int)) {
  string.split(block, "\n")
  |> list.index_map(fn(line, y) {
    string.to_graphemes(string.trim(line))
    |> list.index_map(fn(c, x) { #(c, x) })
    |> list.filter_map(fn(p) {
      case p.0 {
        "#" -> Ok(#(p.1, y))
        _ -> Error(Nil)
      }
    })
  })
  |> list.flatten
}

fn count(trees: List(#(Int, Int)), rotated: Bool) -> Int {
  let s: Set(#(Int, Int)) = set.from_list(trees)
  list.fold(trees, 0, fn(acc, p) {
    list.fold(trees, acc, fn(acc2, q) {
      let a = q.0 - p.0
      let b = q.1 - p.1
      case a > 0 && b >= 0 && { rotated || b == 0 } {
        False -> acc2
        True -> {
          let r = #(q.0 - b, q.1 + a)
          let t = #(p.0 - b, p.1 + a)
          case set.contains(s, r) && set.contains(s, t) {
            True -> acc2 + 1
            False -> acc2
          }
        }
      }
    })
  })
}

fn solve(path: String, rotated: Bool) -> Int {
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.replace("\r", "")
  |> string.trim
  |> string.split("\n\n")
  |> list.map(fn(b) { count(parse(b), rotated) })
  |> int.sum
}

pub fn part1(path: String) -> Int {
  solve(path, False)
}

pub fn part2(path: String) -> Int {
  solve(path, True)
}
