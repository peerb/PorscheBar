#!/bin/bash
set -e
cd "$(dirname "$0")"

BINARY="PorscheBar.app/Contents/MacOS/PorscheBar"
BUNDLE="PorscheBar.app"
SPC="../SwiftPorscheConnect/Sources/SwiftPorscheConnect"

# ── Preflight checks ─────────────────────────────────────────────────────────

if ! command -v swiftc &>/dev/null; then
    echo "Error: swiftc not found. Install Xcode Command Line Tools:"
    echo "  xcode-select --install"
    exit 1
fi

if [ ! -d "$SPC" ]; then
    echo "Error: SwiftPorscheConnect not found at $SPC"
    echo "Clone it as a sibling directory:"
    echo "  git clone https://github.com/peerb/SwiftPorscheConnect.git ../SwiftPorscheConnect"
    exit 1
fi

# Auto-detect architecture
ARCH=$(uname -m)
if [ "$ARCH" = "x86_64" ]; then
    TARGET="x86_64-apple-macosx13.0"
else
    TARGET="arm64-apple-macosx13.0"
fi

# ── Build ─────────────────────────────────────────────────────────────────────

echo "Building PorscheBar ($ARCH)..."
swiftc -swift-version 5 \
    -D DEBUG \
    -target "$TARGET" \
    Sources/Models.swift \
    Sources/KeychainHelper.swift \
    Sources/KeychainTokenStore.swift \
    Sources/BatteryIcon.swift \
    "$SPC"/PorscheConstants.swift \
    "$SPC"/PorscheModels.swift \
    "$SPC"/PorscheAuth.swift \
    "$SPC"/PorscheAPI.swift \
    "$SPC"/PorscheRemoteServices.swift \
    Sources/PorscheAPIClient.swift \
    Sources/RefreshController.swift \
    Sources/VehicleIcons.swift \
    Sources/VehicleCardView.swift \
    Sources/main.swift \
    -framework AppKit \
    -framework LocalAuthentication \
    -framework Security \
    -framework Vision \
    -o "$BINARY"

# ── Resources ─────────────────────────────────────────────────────────────────

cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns" 2>/dev/null || true

# ── Code signing ──────────────────────────────────────────────────────────────
# Uses self-signed cert if available, falls back to ad-hoc.
# Run ./setup-signing.sh once to create a persistent signing identity.

IDENTITY="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "PorscheBar Development"; then
    IDENTITY="PorscheBar Development"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID"; then
    IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID" | head -1 | awk -F'"' '{print $2}')
fi

if [ "$IDENTITY" = "-" ]; then
    echo "Warning: No signing certificate found — using ad-hoc signing."
    echo "  Keychain will prompt for access on each launch."
    echo "  Run ./setup-signing.sh to fix this (one-time setup)."
else
    echo "Signing with: $IDENTITY"
fi
codesign --force --sign "$IDENTITY" --options runtime "$BUNDLE"

echo "Done: $BINARY"
