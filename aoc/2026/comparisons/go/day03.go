package main

// Advent of Code 2026, Day 3 — Go comparison implementation.

import (
	"os"
	"strings"
)

type point struct {
	r int
	c int
}

func day03Groups(path string) [][]string {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var groups [][]string
	for _, block := range strings.Split(string(data), "\n\n") {
		var rows []string
		for _, line := range strings.Split(block, "\n") {
			if line != "" {
				rows = append(rows, line)
			}
		}
		if len(rows) > 0 {
			groups = append(groups, rows)
		}
	}
	return groups
}

func day03Cols(row string) []int {
	var cols []int
	for c := 0; c < len(row); c++ {
		switch row[c] {
		case '#':
			cols = append(cols, c)
		case '.':
		default:
			panic("not_a_map_row")
		}
	}
	return cols
}

func day03Squares(rows []string) int {
	trees := make(map[point]struct{})
	rowCols := make([][]int, len(rows))
	for r, row := range rows {
		cs := day03Cols(row)
		rowCols[r] = cs
		for _, c := range cs {
			trees[point{r, c}] = struct{}{}
		}
	}
	count := 0
	for r, cs := range rowCols {
		for i := 0; i < len(cs); i++ {
			a := cs[i]
			for j := i + 1; j < len(cs); j++ {
				b := cs[j]
				nr := r + b - a
				if _, ok1 := trees[point{nr, a}]; ok1 {
					if _, ok2 := trees[point{nr, b}]; ok2 {
						count++
					}
				}
			}
		}
	}
	return count
}

func day03SquaresTurned(rows []string) int {
	var spots []point
	trees := make(map[point]struct{})
	for r, row := range rows {
		for _, c := range day03Cols(row) {
			p := point{r, c}
			spots = append(spots, p)
			trees[p] = struct{}{}
		}
	}
	count := 0
	for _, p1 := range spots {
		for _, p2 := range spots {
			if p2.c > p1.c && p2.r >= p1.r {
				down := p2.r - p1.r
				across := p2.c - p1.c
				if _, ok1 := trees[point{p1.r + across, p1.c - down}]; ok1 {
					if _, ok2 := trees[point{p1.r + down + across, p1.c + across - down}]; ok2 {
						count++
					}
				}
			}
		}
	}
	return count
}

func day03PartOne(path string) int {
	sum := 0
	for _, rows := range day03Groups(path) {
		sum += day03Squares(rows)
	}
	return sum
}

func day03PartTwo(path string) int {
	sum := 0
	for _, rows := range day03Groups(path) {
		sum += day03SquaresTurned(rows)
	}
	return sum
}
