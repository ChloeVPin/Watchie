# Performance

Watchie 0.1.0 next to Stats 3.1.4 on an M2 MacBook Air with 8 GB, macOS 27.4, on AC power. Panels were closed. Watchie had all ten readings pinned at one second; Stats ran its CPU, RAM, disk, network, battery, GPU and sensors modules at their defaults.

| | Mean CPU | Memory | Idle wakes per second |
| --- | ---: | ---: | ---: |
| Watchie, idle Mac | 0.43% | 19.0 MB | 0.11 |
| Stats, idle Mac | 3.33% | 39.2 MB | 0.30 |
| Watchie, one busy core | 0.12% | 19.0 MB | 0.00 |
| Stats, one busy core | 1.48% | 39.3 MB | 0.00 |

CPU is a share of one core, as `top` reports it. Each number averages three rounds of 30 one-second samples ([data](../Benchmarks/ten-readings.csv)).

This compares two setups on one Mac, not two apps in general. Stats covers more sensors, so it does more work.

## Run it yourself

[Build Watchie](Build.md), install Stats in Applications, and quit both. Then:

```sh
python3 Benchmarks/Benchmark.py --all-readings
python3 Benchmarks/Summary.py
```

`Benchmarks/retention.sh` checks that closing the panel frees its memory, and `Benchmarks/panel.sh` measures Watchie with the panel open.
