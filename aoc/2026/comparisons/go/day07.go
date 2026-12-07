package main

// Advent of Code 2026, Day 7 — Go comparison implementation.
//
// The same method as the B# solution: every line is an equation over the
// places it names, and all of them are solved together by Gauss-Jordan
// elimination in whole numbers. A row is kept for the smallest name left in
// it, which is the name B# keeps it for while a row holds 32 names or fewer
// (BEAM key order); on the real input no row holds more than 9. The largest
// intermediate value there needs 22 bits, so int is wide enough.

import (
	"fmt"
	"os"
	"strconv"
	"strings"
)

type day07Row struct {
	coeffs map[string]int
	x, y   int
}

func day07Lines(path string) []string {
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

func day07Numbers(text string) (int, int) {
	parts := strings.Split(text, ",")
	if len(parts) != 2 {
		panic("not_two_numbers")
	}
	x, err1 := strconv.Atoi(parts[0])
	y, err2 := strconv.Atoi(parts[1])
	if err1 != nil || err2 != nil {
		panic("not_two_numbers")
	}
	return x, y
}

type day07Term struct {
	name string
	c    int
}

func day07Equation(terms []day07Term, x, y int) day07Row {
	c := make(map[string]int, len(terms))
	for _, t := range terms {
		c[t.name] += t.c
	}
	for n, v := range c {
		if v == 0 {
			delete(c, n)
		}
	}
	return day07Row{c, x, y}
}

func day07Read(words []string) day07Row {
	switch {
	case len(words) == 4 && words[1] == "is" && words[2] == "at":
		x, y := day07Numbers(words[3])
		return day07Equation([]day07Term{{words[0], 1}}, x, y)
	case len(words) == 6 && words[1] == "is" && words[2] == "between" && words[4] == "and":
		return day07Equation([]day07Term{{words[0], 2}, {words[3], -1}, {words[5], -1}}, 0, 0)
	case len(words) == 5 && words[1] == "is" && words[3] == "from":
		x, y := day07Numbers(words[2])
		return day07Equation([]day07Term{{words[0], 1}, {words[4], -1}}, x, y)
	}
	panic("not_an_instruction")
}

func day07Gcd(a, b int) int {
	for b != 0 {
		a, b = b, a%b
	}
	if a < 0 {
		return -a
	}
	return a
}

// row with n taken out of it by `by`, in whole numbers: a·row − b·by.
func day07Cancel(row, by day07Row, n string) day07Row {
	a := by.coeffs[n]
	b := row.coeffs[n]
	c := make(map[string]int, len(row.coeffs)+len(by.coeffs))
	for k, v := range row.coeffs {
		c[k] = a * v
	}
	for k, v := range by.coeffs {
		c[k] -= b * v
	}
	x, y := a*row.x-b*by.x, a*row.y-b*by.y
	g := day07Gcd(x, y)
	for k, v := range c {
		if v == 0 {
			delete(c, k)
		} else {
			g = day07Gcd(g, v)
		}
	}
	if g > 1 {
		for k := range c {
			c[k] /= g
		}
		x, y = x/g, y/g
	}
	return day07Row{c, x, y}
}

// The smallest name in coeffs that wanted accepts; ok is false if none is.
func day07Smallest(coeffs map[string]int, wanted func(string) bool) (first string, ok bool) {
	for n := range coeffs {
		if wanted(n) && (!ok || n < first) {
			first, ok = n, true
		}
	}
	return first, ok
}

func day07Solved(rows []day07Row) map[string]day07Row {
	kept := make(map[string]day07Row)
	for _, row := range rows {
		for {
			n, ok := day07Smallest(row.coeffs, func(k string) bool { _, ok := kept[k]; return ok })
			if !ok {
				break
			}
			row = day07Cancel(row, kept[n], n)
		}
		if len(row.coeffs) == 0 {
			if row.x != 0 || row.y != 0 {
				panic(fmt.Sprintf("contradiction %d,%d", row.x, row.y))
			}
			continue
		}
		n, _ := day07Smallest(row.coeffs, func(string) bool { return true })
		for k, r := range kept {
			if _, ok := r.coeffs[n]; ok {
				kept[k] = day07Cancel(r, row, n)
			}
		}
		kept[n] = row
	}
	return kept
}

func day07Whole(k, c int) int {
	if k%c != 0 {
		panic(fmt.Sprintf("not_whole %d/%d", k, c))
	}
	return k / c
}

func day07Find(lines []string, name string) string {
	rows := make([]day07Row, len(lines))
	for i, line := range lines {
		rows[i] = day07Read(strings.Split(line, " "))
	}
	kept := day07Solved(rows)
	row, ok := kept[name]
	if !ok || len(row.coeffs) != 1 {
		panic("cannot_place " + name)
	}
	c := row.coeffs[name]
	return fmt.Sprintf("%d,%d", day07Whole(row.x, c), day07Whole(row.y, c))
}

func day07PartOne(path string) string { return day07Find(day07Lines(path), "SHOVEL") }

func day07PartTwo(path string) string { return day07Find(day07Lines(path), "X") }
