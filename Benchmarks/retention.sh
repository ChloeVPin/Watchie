#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p work
cp "Design/Watchie Signal Outline.svg" work/
swiftc -swift-version 6 -O -j 5 Sources/{Metrics,Collector,Hardware,Controls,Watchie,Panel}.swift Benchmarks/Retention.swift -o work/retention
work/retention -rate 1 -hidden '' -menuMetrics 'CPU,Memory,Storage,Network,Battery,GPU,Thermal,Temperature,Fans,Disk I/O'
