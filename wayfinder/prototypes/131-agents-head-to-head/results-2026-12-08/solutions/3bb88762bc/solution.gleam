import gleam/int
import gleam/list
import gleam/set.{type Set}
import gleam/string
import simplifile

/// Multiplier used to pack a coordinate into one integer key. It is far larger
/// than any map width, so off-map positions never collide with real trees.
const stride = 1_000_000

type Tree {
  Tree(x: Int, y: Int)
}

pub fn part1(path: String) {
  solve(path, count_aligned)
}

pub fn part2(path: String) {
  solve(path, count_rotated)
}

/// Maps separated by blank lines (as in the example files) are counted
/// independently and summed. A single map is just one such block.
fn solve(path: String, count: fn(List(Tree), Set(Int)) -> Int) -> Int {
  let assert Ok(text) = simplifile.read(path)

  text
  |> string.replace("\r", "")
  |> string.split("\n\n")
  |> list.fold(0, fn(total, block) {
    let trees = parse(block)
    let occupied =
      list.fold(trees, set.new(), fn(acc, t) {
        set.insert(acc, key(t.x, t.y))
      })
    total + count(trees, occupied)
  })
}

fn parse(block: String) -> List(Tree) {
  block
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
  |> list.index_fold([], fn(acc, line, y) {
    line
    |> string.to_graphemes
    |> list.index_fold(acc, fn(acc, char, x) {
      case char {
        "#" -> [Tree(x, y), ..acc]
        _ -> acc
      }
    })
  })
}

fn key(x: Int, y: Int) -> Int {
  y * stride + x
}

fn has(occupied: Set(Int), x: Int, y: Int) -> Bool {
  set.contains(occupied, key(x, y))
}

/// Each aligned square is found exactly once, from its top edge.
fn count_aligned(trees: List(Tree), occupied: Set(Int)) -> Int {
  count_pairs(trees, fn(a, b) {
    let side = int.absolute_value(b.x - a.x)
    let left = int.min(a.x, b.x)
    a.y == b.y
    && has(occupied, left, a.y + side)
    && has(occupied, left + side, a.y + side)
  })
}

/// Of a square's four edges, taken in rotational order, exactly one has a
/// direction with dx > 0 and dy >= 0, so each square is counted once.
fn count_rotated(trees: List(Tree), occupied: Set(Int)) -> Int {
  count_pairs(trees, fn(a, b) {
    // Orient the pair so that it can match the canonical direction.
    let #(p, q) = case a.x < b.x {
      True -> #(a, b)
      False -> #(b, a)
    }
    let dx = q.x - p.x
    let dy = q.y - p.y
    case dx > 0 && dy >= 0 {
      True ->
        has(occupied, p.x - dy, p.y + dx) && has(occupied, q.x - dy, q.y + dx)
      // Pairs going up and to the right, or vertical, are other edges.
      False -> False
    }
  })
}

/// Counts the unordered pairs of distinct trees satisfying the predicate.
fn count_pairs(trees: List(Tree), matches: fn(Tree, Tree) -> Bool) -> Int {
  case trees {
    [] -> 0
    [first, ..rest] -> {
      let here =
        list.fold(rest, 0, fn(n, other) {
          case matches(first, other) {
            True -> n + 1
            False -> n
          }
        })
      here + count_pairs(rest, matches)
    }
  }
}
