- Windows arm64 builds
- Properly fix Dart HTTP/2’s 64 KiB connection and stream flow-control windows that limit bulk throughput on high-latency networks. Tune window updates and benchmark throughput, memory and cancellation against HTTP/1.1 before enabling HTTP/2 downloads again.

