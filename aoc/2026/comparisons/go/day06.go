package main

// Advent of Code 2026, Day 6 — Go comparison implementation.

import (
	"fmt"
	"os"
	"slices"
	"strconv"
	"strings"
)

type coord struct {
	x int
	y int
}

type way struct {
	a, b, c, d  int
	right, down int
}

type pin struct {
	light int
	place coord
}

var day06Turns = [8][4]int{
	{1, 0, 0, 1},
	{1, 0, 0, -1},
	{-1, 0, 0, 1},
	{-1, 0, 0, -1},
	{0, 1, 1, 0},
	{0, 1, -1, 0},
	{0, -1, 1, 0},
	{0, -1, -1, 0},
}

func day06Lines(path string) []string {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var out []string
	for _, line := range strings.Split(string(data), "\n") {
		if line != "" {
			out = append(out, line)
		}
	}
	return out
}

func day06Wired(path string) map[int][]int {
	adjSets := make(map[int]map[int]struct{})
	add := func(u, v int) {
		s := adjSets[u]
		if s == nil {
			s = make(map[int]struct{}, 4)
			adjSets[u] = s
		}
		s[v] = struct{}{}
	}
	for _, line := range day06Lines(path) {
		sides := strings.Split(line, "-")
		if len(sides) != 2 {
			panic("not_a_manual_line")
		}
		a, err := strconv.Atoi(sides[0])
		if err != nil {
			panic(err)
		}
		for _, other := range strings.Split(sides[1], ",") {
			b, err := strconv.Atoi(other)
			if err != nil {
				panic(err)
			}
			add(a, b)
			add(b, a)
		}
	}
	wired := make(map[int][]int, len(adjSets))
	for k, s := range adjSets {
		nbrs := make([]int, 0, len(s))
		for v := range s {
			nbrs = append(nbrs, v)
		}
		wired[k] = nbrs
	}
	return wired
}

func day06PartOne(path string) int {
	wired := day06Wired(path)
	lights := make([]int, 0, len(wired))
	for k := range wired {
		lights = append(lights, k)
	}
	for len(lights) > 1 {
		left := make(map[int]struct{}, len(lights))
		for _, l := range lights {
			left[l] = struct{}{}
		}
		next := make([]int, 0, len(lights))
		for _, l := range lights {
			beside := wired[l]
			if len(beside) != 4 {
				continue
			}
			ok := true
			for _, n := range beside {
				if _, present := left[n]; !present {
					ok = false
					break
				}
			}
			if ok {
				next = append(next, l)
			}
		}
		lights = next
	}
	if len(lights) != 1 {
		panic("no_middle")
	}
	return lights[0]
}

func day06Far(wired map[int][]int, start int) map[int]int {
	dist := make(map[int]int, len(wired))
	dist[start] = 0
	edge := []int{start}
	wires := 1
	for len(edge) > 0 {
		var nextEdge []int
		for _, l := range edge {
			for _, other := range wired[l] {
				if _, seen := dist[other]; !seen {
					dist[other] = wires
					nextEdge = append(nextEdge, other)
				}
			}
		}
		edge = nextEdge
		wires++
	}
	return dist
}

func day06Laid(wired map[int][]int) map[int]coord {
	var corners []int
	for light, beside := range wired {
		if len(beside) == 2 {
			corners = append(corners, light)
		}
	}
	if len(corners) < 2 {
		panic("no_corners")
	}
	first := corners[0]
	others := corners[1:]
	d1 := day06Far(wired, first)
	slices.SortFunc(others, func(a, b int) int {
		return d1[a] - d1[b]
	})
	nearest := others[0]
	d2 := day06Far(wired, nearest)
	side := d1[nearest]

	laid := make(map[int]coord, len(d1))
	for light, s := range d1 {
		o := d2[light]
		laid[light] = coord{(s + o - side) / 2, (s - o + side) / 2}
	}
	return laid
}

func day06Move(w way, at coord) coord {
	return coord{
		w.a*at.x + w.b*at.y + w.right,
		w.c*at.x + w.d*at.y + w.down,
	}
}

func day06PartTwo(path string) string {
	pinnedPath := strings.ReplaceAll(path, "input.txt", "pins.txt")
	var pins []pin
	var asked []int
	for _, line := range day06Lines(pinnedPath) {
		parts := strings.Split(line, "-")
		if len(parts) == 2 {
			light, err := strconv.Atoi(parts[0])
			if err != nil {
				panic(err)
			}
			xy := strings.Split(parts[1], ",")
			x, err1 := strconv.Atoi(xy[0])
			y, err2 := strconv.Atoi(xy[1])
			if err1 != nil || err2 != nil {
				panic("not_a_place")
			}
			pins = append(pins, pin{light: light, place: coord{x, y}})
		} else if len(parts) == 1 {
			light, err := strconv.Atoi(parts[0])
			if err != nil {
				panic(err)
			}
			asked = append(asked, light)
		}
	}
	if len(asked) != 1 || len(pins) == 0 {
		panic("invalid_pins")
	}

	laid := day06Laid(day06Wired(path))
	firstAt := laid[pins[0].light]
	want := pins[0].place

	var ways []way
	for _, t := range day06Turns {
		origin := day06Move(way{t[0], t[1], t[2], t[3], 0, 0}, firstAt)
		w := way{t[0], t[1], t[2], t[3], want.x - origin.x, want.y - origin.y}
		fits := true
		for _, p := range pins {
			if day06Move(w, laid[p.light]) != p.place {
				fits = false
				break
			}
		}
		if fits {
			ways = append(ways, w)
		}
	}
	if len(ways) != 1 {
		panic("not_one_way_round")
	}
	res := day06Move(ways[0], laid[asked[0]])
	return fmt.Sprintf("%d,%d", res.x, res.y)
}
