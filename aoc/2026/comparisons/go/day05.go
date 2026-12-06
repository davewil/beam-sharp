package main

// Advent of Code 2026, Day 5 — Go comparison implementation.

import (
	"os"
	"strconv"
	"strings"
)

type buttonKind int

const (
	btnAppend buttonKind = iota
	btnTimes
	btnOver
	btnSwap
	btnOct
	btnBksp
)

type button struct {
	kind   buttonKind
	digits string
	by     int
	old    string
	next   string
}

func day05Octal(n int) int {
	if n < 8 {
		return n
	}
	return day05Octal(n/8)*10 + n%8
}

func day05Press(shown int, b button) int {
	switch b.kind {
	case btnAppend:
		if shown == 0 {
			v, err := strconv.Atoi(b.digits)
			if err != nil {
				panic(err)
			}
			return v
		}
		v, err := strconv.Atoi(strconv.Itoa(shown) + b.digits)
		if err != nil {
			panic(err)
		}
		return v
	case btnTimes:
		return shown * b.by
	case btnOver:
		return shown / b.by
	case btnSwap:
		v, err := strconv.Atoi(strings.ReplaceAll(strconv.Itoa(shown), b.old, b.next))
		if err != nil {
			panic(err)
		}
		return v
	case btnOct:
		return day05Octal(shown)
	case btnBksp:
		return shown / 10
	default:
		panic("unreachable")
	}
}

func day05ParseButton(written string) button {
	name := strings.ReplaceAll(strings.ReplaceAll(written, "[", ""), "]", "")
	switch {
	case name == "oct":
		return button{kind: btnOct}
	case name == "bksp":
		return button{kind: btnBksp}
	case strings.HasPrefix(name, "*"):
		by, err := strconv.Atoi(name[1:])
		if err != nil {
			panic(err)
		}
		return button{kind: btnTimes, by: by}
	case strings.HasPrefix(name, "/"):
		by, err := strconv.Atoi(name[1:])
		if err != nil {
			panic(err)
		}
		return button{kind: btnOver, by: by}
	default:
		parts := strings.Split(name, "->")
		switch len(parts) {
		case 2:
			return button{kind: btnSwap, old: parts[0], next: parts[1]}
		case 1:
			return button{kind: btnAppend, digits: parts[0]}
		default:
			panic("not_a_button")
		}
	}
}

func day05Buttons(path string) []button {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var out []button
	for _, line := range strings.Split(string(data), "\n") {
		if line == "" {
			continue
		}
		for _, w := range strings.Split(line, " ") {
			out = append(out, day05ParseButton(w))
		}
	}
	return out
}

func day05PartOne(path string) int {
	btns := day05Buttons(path)
	reached := map[int]struct{}{0: {}}
	frontier := []int{0}
	for round := 0; round < 3; round++ {
		nextSet := make(map[int]struct{})
		for _, n := range frontier {
			for _, b := range btns {
				v := day05Press(n, b)
				nextSet[v] = struct{}{}
				reached[v] = struct{}{}
			}
		}
		frontier = make([]int, 0, len(nextSet))
		for v := range nextSet {
			frontier = append(frontier, v)
		}
	}
	sum := 0
	for v := range reached {
		sum += v
	}
	return sum
}

func day05PartTwo(path string) int {
	btns := day05Buttons(path)
	seen := map[int]struct{}{0: {}}
	fresh := []int{0}
	for len(fresh) > 0 {
		var nextFresh []int
		for _, n := range fresh {
			for _, b := range btns {
				p := day05Press(n, b)
				v := p
				if p > 9999 {
					v = n
				}
				if _, ok := seen[v]; !ok {
					seen[v] = struct{}{}
					nextFresh = append(nextFresh, v)
				}
			}
		}
		fresh = nextFresh
	}
	sum := 0
	for v := range seen {
		sum += v
	}
	return sum
}
