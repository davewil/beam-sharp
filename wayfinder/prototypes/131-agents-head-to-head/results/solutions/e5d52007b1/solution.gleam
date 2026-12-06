import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

fn load(path: String) -> List(List(#(Int, Int))) {
  let assert Ok(content) = simplifile.read(path)
  content
  |> string.replace("\r", "")
  |> string.split("\n\n")
  |> list.map(fn(block) {
    block
    |> string.split("\n")
    |> list.index_map(fn(line, y) {
      line
      |> string.to_graphemes
      |> list.index_map(fn(c, x) { #(c, x) })
      |> list.filter_map(fn(p) {
        case p.0 {
          "#" -> Ok(#(p.1, y))
          _ -> Error(Nil)
        }
      })
    })
    |> list.flatten
  })
  |> list.filter(fn(trees) { trees != [] })
}

fn int_max(a: Int, b: Int) -> Int {
  case a > b {
    True -> a
    False -> b
  }
}

fn count1(trees: List(#(Int, Int))) -> Int {
  let s: Set(#(Int, Int)) = set.from_list(trees)
  let size = list.fold(trees, 0, fn(m, t) { int_max(m, int_max(t.0, t.1)) })
  list.fold(trees, 0, fn(acc, p) {
    let #(x, y) = p
    int.range(from: 1, to: size + 1, with: acc, run: fn(a, d) {
      case
        set.contains(s, #(x + d, y))
        && set.contains(s, #(x, y + d))
        && set.contains(s, #(x + d, y + d))
      {
        True -> a + 1
        False -> a
      }
    })
  })
}

fn count2(trees: List(#(Int, Int))) -> Int {
  let s: Set(#(Int, Int)) = set.from_list(trees)
  let total =
    list.fold(trees, 0, fn(acc, p) {
      list.fold(trees, acc, fn(a, q) {
        case p == q {
          True -> a
          False -> {
            let dx = q.0 - p.0
            let dy = q.1 - p.1
            let rx = 0 - dy
            let ry = dx
            case
              set.contains(s, #(p.0 + rx, p.1 + ry))
              && set.contains(s, #(q.0 + rx, q.1 + ry))
            {
              True -> a + 1
              False -> a
            }
          }
        }
      })
    })
  total / 4
}

pub fn part1(path: String) -> Int {
  load(path) |> list.map(count1) |> list.fold(0, fn(a, b) { a + b })
}

pub fn part2(path: String) -> Int {
  load(path) |> list.map(count2) |> list.fold(0, fn(a, b) { a + b })
}
