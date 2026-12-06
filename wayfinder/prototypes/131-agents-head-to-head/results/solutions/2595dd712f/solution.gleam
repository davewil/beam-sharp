import gleam/list
import gleam/set
import gleam/string
import simplifile

fn trees(block: String) -> List(#(Int, Int)) {
  string.split(block, "\n")
  |> list.index_map(fn(line, y) {
    string.to_graphemes(line)
    |> list.index_map(fn(c, x) { #(c, x) })
    |> list.filter(fn(t) { t.0 == "#" })
    |> list.map(fn(t) { #(t.1, y) })
  })
  |> list.flatten
}

fn count(block: String, rotated: Bool) -> Int {
  let ts = trees(block)
  let s = set.from_list(ts)
  list.fold(ts, 0, fn(acc, p) {
    list.fold(ts, acc, fn(acc, q) {
      let dx = q.0 - p.0
      let dy = q.1 - p.1
      let ok = dx > 0 && dy >= 0 && { rotated || dy == 0 }
      case ok {
        False -> acc
        True -> {
          let a = #(p.0 - dy, p.1 + dx)
          let b = #(q.0 - dy, q.1 + dx)
          case set.contains(s, a) && set.contains(s, b) {
            True -> acc + 1
            False -> acc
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
  |> list.map(fn(b) { count(b, rotated) })
  |> list.fold(0, fn(a, b) { a + b })
}

pub fn part1(path: String) -> Int {
  solve(path, False)
}

pub fn part2(path: String) -> Int {
  solve(path, True)
}
