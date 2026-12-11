RTL8821AU / macOS Monterey source experiments

Upstream: https://github.com/chris1111/macOS-RTL-WIFI
Pinned commit: d7503dff0118deae7499279972c52292bdb7951e (release 1.1.3).
Source license and third-party/firmware notices are retained under Source/.
This repository contains public driver source, isolated patches and build tools.
It contains no personal EFI, SMBIOS, Wi-Fi credentials or diagnostic captures.

Run the manual RTL8821AU isolated experiment workflow, default E02.
E00: numeric telemetry baseline; E01: AU RX32K; E02: consistent AU HT20;
E03: TX BA inactivity timer refresh; E04: combination.
These are experimental changes, not a claim of hardware-tested operation.
Build logs, source identity, licenses and binary checksums accompany artifacts.
No releases, installers, EFI changes or security-setting changes are automated.

The optional iperf3 source is the official ESnet 3.22.1 source distribution.
Its SHA256 is verified before build. No network test runs on the cloud runner.
