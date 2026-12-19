#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p work
cp "Design/Watchie Signal Outline.svg" work/
swiftc -swift-version 6 Sources/{Metrics,Collector,Hardware}.swift Tests/Checks.swift -o work/checks
work/checks
swiftc -swift-version 6 Sources/{Metrics,Collector,Hardware,Controls,Watchie,Panel}.swift Tests/Render.swift -o work/render
work/render
