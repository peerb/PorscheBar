#!/bin/bash
set -e
cd "$(dirname "$0")"

BINARY="PorscheBar.app/Contents/MacOS/PorscheBar"
BUNDLE="PorscheBar.app"

echo "Building PorscheBar..."
swiftc -swift-version 5 \
    -D DEBUG \
    -target arm64-apple-macosx13.0 \
    Sources/Models.swift \
    Sources/KeychainHelper.swift \
    Sources/KeychainTokenStore.swift \
    Sources/BatteryIcon.swift \
    ../SwiftPorscheConnect/Sources/SwiftPorscheConnect/PorscheConstants.swift \
    ../SwiftPorscheConnect/Sources/SwiftPorscheConnect/PorscheModels.swift \
    ../SwiftPorscheConnect/Sources/SwiftPorscheConnect/PorscheAuth.swift \
    ../SwiftPorscheConnect/Sources/SwiftPorscheConnect/PorscheAPI.swift \
    ../SwiftPorscheConnect/Sources/SwiftPorscheConnect/PorscheRemoteServices.swift \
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

# Copy resources into bundle
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns" 2>/dev/null || true

# Code signing — uses self-signed cert if available, falls back to ad-hoc
# Run ./setup-signing.sh once to create a persistent signing identity
IDENTITY="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "PorscheBar Development"; then
    IDENTITY="PorscheBar Development"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "Developer ID"; then
    IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID" | head -1 | awk -F'"' '{print $2}')
fi
if [ "$IDENTITY" != "-" ]; then
    echo "Signing with: $IDENTITY"
fi
codesign --force --sign "$IDENTITY" --options runtime "$BUNDLE"

echo "Done: $BINARY"
