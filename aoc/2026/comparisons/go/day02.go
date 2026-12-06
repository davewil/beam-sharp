package main

// Advent of Code 2026, Day 2 — Go comparison implementation.

import (
	"os"
	"slices"
	"strings"
)

func day02Colours(program string) []int {
	out := make([]int, len(program))
	for i := 0; i < len(program); i++ {
		switch program[i] {
		case 'r':
			out[i] = 0
		case 'o':
			out[i] = 1
		case 'y':
			out[i] = 2
		case 'g':
			out[i] = 3
		case 'b':
			out[i] = 4
		case 'v':
			out[i] = 5
		default:
			panic("not_a_colour")
		}
	}
	return out
}

func day02Walk(colours []int) int {
	at := 0
	total := 0
	for _, to := range colours {
		total += (to-at+5)%6 + 1
		at = to
	}
	return total
}

func day02BestOrder(colours []int) []int {
	out := slices.Clone(colours)
	slices.SortFunc(out, func(a, b int) int {
		return (6-a)%6 - (6-b)%6
	})
	return out
}

func day02Lines(path string) []string {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if line != "" {
			lines = append(lines, line)
		}
	}
	return lines
}

func day02PartOne(path string) int {
	sum := 0
	for _, line := range day02Lines(path) {
		sum += day02Walk(day02Colours(line))
	}
	return sum
}

func day02PartTwo(path string) int {
	sum := 0
	for _, line := range day02Lines(path) {
		sum += day02Walk(day02BestOrder(day02Colours(line)))
	}
	return sum
}
