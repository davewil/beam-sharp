package main

// Advent of Code 2026, Day 1 — Go comparison implementation.

import (
	"os"
	"slices"
	"strconv"
	"strings"
)

type idCount struct {
	id    int
	count int
}

func day01ByCount(path string) []idCount {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	tally := make(map[int]int)
	for _, line := range strings.Split(string(data), "\n") {
		if line == "" {
			continue
		}
		id, err := strconv.Atoi(line)
		if err != nil {
			panic(err)
		}
		tally[id]++
	}
	ranked := make([]idCount, 0, len(tally))
	for id, count := range tally {
		ranked = append(ranked, idCount{id: id, count: count})
	}
	slices.SortFunc(ranked, func(a, b idCount) int {
		if a.count != b.count {
			return a.count - b.count
		}
		return a.id - b.id
	})
	return ranked
}

func day01ProductOfFirstThree(ranked []idCount) int {
	if len(ranked) < 3 {
		panic("fewer_than_three_ids")
	}
	return ranked[0].id * ranked[1].id * ranked[2].id
}

func day01PartOne(path string) int {
	ranked := day01ByCount(path)
	slices.Reverse(ranked)
	return day01ProductOfFirstThree(ranked)
}

func day01PartTwo(path string) int {
	return day01ProductOfFirstThree(day01ByCount(path))
}
