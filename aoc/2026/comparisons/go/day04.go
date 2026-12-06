package main

// Advent of Code 2026, Day 4 — Go comparison implementation.

import (
	"os"
	"strings"
)

type barcodeMark struct {
	at     int
	colour int
}

type slotColour struct {
	slot   int
	colour int
}

func day04Readable(barcode string) []barcodeMark {
	var out []barcodeMark
	at := 0
	for i := 0; i < len(barcode); i++ {
		switch barcode[i] {
		case '\n':
			continue
		case '?':
			at++
			continue
		case 'r':
			out = append(out, barcodeMark{at, 0})
		case 'o':
			out = append(out, barcodeMark{at, 1})
		case 'y':
			out = append(out, barcodeMark{at, 2})
		case 'g':
			out = append(out, barcodeMark{at, 3})
		case 'b':
			out = append(out, barcodeMark{at, 4})
		case 'v':
			out = append(out, barcodeMark{at, 5})
		default:
			panic("not_a_barcode")
		}
		at++
	}
	return out
}

func day04Shortest(readable []barcodeMark) int {
	for count := 1; ; count++ {
		asked := make(map[slotColour]struct{}, count)
		used := make(map[int]struct{}, count)
		for _, m := range readable {
			slot := m.at % count
			asked[slotColour{slot, m.colour}] = struct{}{}
			used[slot] = struct{}{}
		}
		if len(asked) == len(used) {
			return count
		}
	}
}

func day04PartOne(path string) int {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	sum := 0
	for _, line := range strings.Split(string(data), "\n") {
		if line == "" {
			continue
		}
		sum += day04Shortest(day04Readable(line))
	}
	return sum
}

func day04PartTwo(path string) int {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	return day04Shortest(day04Readable(string(data)))
}
