# Xraymobile Native Core (AAR)

This directory hosts the compiled Android Archive (`xraymobile.aar`), which contains the in-process Xray-core Go mobile bindings for Strong VPN.

## Source & Build Instructions

1. Obtain Xray-core stable release (pinned `v26.3.27`).
2. Build the Go wrapper using Go (1.22+) and `gomobile`:
   ```bash
   go install golang.org/x/mobile/cmd/gomobile@latest
   gomobile init
   gomobile bind -target=android/arm,android/arm64,android/386,android/amd64 -ldflags="-s -w" -o xraymobile.aar ./xraymobile
   ```
3. Place `xraymobile.aar` into this directory:
   `android/app/libs/xraymobile.aar`
