#!/bin/bash
set -e

CERT_NAME="PorscheBar Development"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

# Check if certificate already exists
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
    echo "Certificate '$CERT_NAME' already exists."
    exit 0
fi

echo "Creating self-signed code signing certificate: '$CERT_NAME'"
echo "You may be prompted for your login keychain password."
echo ""

# Create certificate specification plist
CERTSPEC=$(mktemp /tmp/porschebar-cert.XXXXXX)
cat > "$CERTSPEC" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>certType</key>          <string>custom</string>
    <key>hashFunction</key>      <string>sha256</string>
    <key>serialNumber</key>      <integer>1</integer>
    <key>validityPeriod</key>    <integer>3650</integer>
</dict>
</plist>
EOF

# Create self-signed identity using the Security framework
security create-identity-preference -s "com.peerb.PorscheBar" "$KEYCHAIN" 2>/dev/null || true

# Alternative: use certtool
certtool c k="$KEYCHAIN" c p="$CERT_NAME" o=/tmp/porschebar-cert.pem 2>/dev/null || {
    echo ""
    echo "Automatic creation failed. Please create manually:"
    echo ""
    echo "1. Open Keychain Access.app"
    echo "2. Menu: Keychain Access > Certificate Assistant > Create a Certificate..."
    echo "3. Name: $CERT_NAME"
    echo "4. Identity Type: Self Signed Root"
    echo "5. Certificate Type: Code Signing"
    echo "6. Click Create"
    echo ""
    echo "Then run ./build.sh again."
    rm -f "$CERTSPEC"
    exit 1
}

rm -f "$CERTSPEC" /tmp/porschebar-cert.pem

echo ""
echo "Done! Certificate '$CERT_NAME' created."
echo "Run ./build.sh to build with the new certificate."
