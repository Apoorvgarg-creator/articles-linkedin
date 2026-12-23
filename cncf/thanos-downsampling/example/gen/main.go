// Command gen writes one Prometheus TSDB block with a steady CPU gauge and one 45s spike.
// Output is deterministic: fixed start time, fixed random seed.
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"log/slog"
	"math"
	"math/rand"
	"os"
	"path/filepath"
	"time"

	"github.com/prometheus/prometheus/model/labels"
	"github.com/prometheus/prometheus/tsdb"
)

func main() {
	out := flag.String("out", "blocks", "directory to write the block into")
	days := flag.Int("days", 12, "how many days of data")
	flag.Parse()

	start := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	end := start.Add(time.Duration(*days) * 24 * time.Hour)
	step := 15 * time.Second

	// The spike: 3 scrapes at 96% (14:27:00, 14:27:15, 14:27:30 UTC on Dec 6), about 45 seconds.
	spikeStart := time.Date(2026, 12, 6, 14, 27, 0, 0, time.UTC)
	spikeEnd := spikeStart.Add(45 * time.Second)

	if err := os.MkdirAll(*out, 0o755); err != nil {
		log.Fatal(err)
	}
	logger := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelWarn}))
	// One block for the whole range (block range > data range).
	w, err := tsdb.NewBlockWriter(logger, *out, int64(*days+1)*24*3600*1000)
	if err != nil {
		log.Fatal(err)
	}
	defer w.Close()

	rng := rand.New(rand.NewSource(42))
	gauge := labels.FromStrings("__name__", "worker_cpu_percent", "job", "checkout-worker")
	counter := labels.FromStrings("__name__", "worker_jobs_total", "job", "checkout-worker")

	ctx := context.Background()
	app := w.Appender(ctx)
	var jobs float64
	n := 0
	for t := start; t.Before(end); t = t.Add(step) {
		v := 22 + 3*(rng.Float64()-0.5) // steady 20.5..23.5
		rate := 10.0                      // jobs per second, steady
		if !t.Before(spikeStart) && t.Before(spikeEnd) {
			v = 96
			rate = 50
		}
		v = math.Round(v*10) / 10
		jobs += rate * step.Seconds()
		ms := t.UnixMilli()
		if _, err := app.Append(0, gauge, ms, v); err != nil {
			log.Fatal(err)
		}
		if _, err := app.Append(0, counter, ms, jobs); err != nil {
			log.Fatal(err)
		}
		n++
		if n%10000 == 0 {
			if err := app.Commit(); err != nil {
				log.Fatal(err)
			}
			app = w.Appender(ctx)
		}
	}
	if err := app.Commit(); err != nil {
		log.Fatal(err)
	}
	id, err := w.Flush(ctx)
	if err != nil {
		log.Fatal(err)
	}

	// Add the Thanos section to meta.json, like a sidecar upload would.
	metaPath := filepath.Join(*out, id.String(), "meta.json")
	b, err := os.ReadFile(metaPath)
	if err != nil {
		log.Fatal(err)
	}
	var meta map[string]any
	if err := json.Unmarshal(b, &meta); err != nil {
		log.Fatal(err)
	}
	meta["thanos"] = map[string]any{
		"labels":     map[string]string{"cluster": "demo"},
		"downsample": map[string]int{"resolution": 0},
		"source":     "sidecar",
	}
	b, _ = json.MarshalIndent(meta, "", "\t")
	if err := os.WriteFile(metaPath, b, 0o644); err != nil {
		log.Fatal(err)
	}
	fmt.Printf("block %s: %d scrapes per series, %s -> %s, spike %s -> %s at 96\n",
		id, n, start.Format(time.RFC3339), end.Format(time.RFC3339),
		spikeStart.Format("2006-01-02T15:04:05Z"), spikeEnd.Add(-step).Format("15:04:05Z"))
}
