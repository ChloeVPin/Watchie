#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p work
cp "Design/Watchie Signal Outline.svg" work/
swiftc -swift-version 6 -O Sources/{Metrics,Collector,Hardware,Controls,Watchie,Panel}.swift Benchmarks/PanelLoad.swift -o work/panelLoad
work/panelLoad -rate 1 >work/panel.log &
pid=$!
sleep 11
top -l 16 -s 1 -pid "$pid" -stats pid,command,cpu,mem,idlew,power > work/panel-top.log
wait "$pid"
cat work/panel.log
grep panelLoad work/panel-top.log
