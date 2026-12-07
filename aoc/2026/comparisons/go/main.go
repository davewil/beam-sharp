package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"time"
)

type benchEntry struct {
	Day    int     `json:"day"`
	Part   int     `json:"part"`
	Answer string  `json:"answer"`
	MinMs  float64 `json:"min_ms"`
	MedMs  float64 `json:"med_ms"`
}

type benchOutput struct {
	Lang    string       `json:"lang"`
	Results []benchEntry `json:"results"`
}

type task struct {
	day  int
	part int
	fn   func(string) string
}

func wrapInt(fn func(string) int) func(string) string {
	return func(p string) string { return strconv.Itoa(fn(p)) }
}

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintf(os.Stderr, "usage: %s INPUT_DIR RUNS\n", os.Args[0])
		os.Exit(2)
	}
	inputDir := os.Args[1]
	runs, err := strconv.Atoi(os.Args[2])
	if err != nil || runs < 1 {
		panic("invalid runs")
	}

	tasks := []task{
		{1, 1, wrapInt(day01PartOne)},
		{1, 2, wrapInt(day01PartTwo)},
		{2, 1, wrapInt(day02PartOne)},
		{2, 2, wrapInt(day02PartTwo)},
		{3, 1, wrapInt(day03PartOne)},
		{3, 2, wrapInt(day03PartTwo)},
		{4, 1, wrapInt(day04PartOne)},
		{4, 2, wrapInt(day04PartTwo)},
		{5, 1, wrapInt(day05PartOne)},
		{5, 2, wrapInt(day05PartTwo)},
		{6, 1, wrapInt(day06PartOne)},
		{6, 2, day06PartTwo},
		{7, 1, day07PartOne},
		{7, 2, day07PartTwo},
	}

	results := make([]benchEntry, 0, len(tasks))
	for _, t := range tasks {
		p := filepath.Join(inputDir, fmt.Sprintf("Day%02d", t.day), "input.txt")
		ans := t.fn(p)
		_ = t.fn(p) // second warmup

		times := make([]float64, runs)
		for i := 0; i < runs; i++ {
			t0 := time.Now()
			_ = t.fn(p)
			times[i] = float64(time.Since(t0).Nanoseconds()) / 1e6
		}
		slices.Sort(times)
		results = append(results, benchEntry{
			Day:    t.day,
			Part:   t.part,
			Answer: ans,
			MinMs:  times[0],
			MedMs:  times[runs/2],
		})
	}

	out := benchOutput{Lang: "Go", Results: results}
	enc, err := json.Marshal(out)
	if err != nil {
		panic(err)
	}
	fmt.Println(string(enc))
}
