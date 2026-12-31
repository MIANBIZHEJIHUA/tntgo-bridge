#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-only
# Creates a local self-signed code-signing certificate once. A stable signature
# lets macOS keep Input Monitoring / Accessibility grants across rebuilds.
set -euo pipefail

IDENTITY="TNT Go Driver Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "Signing identity already present: $IDENTITY"
    exit 0
fi

DIR="$HOME/Library/Application Support/TNTGoDriver/Signing"
mkdir -p "$DIR"
chmod 700 "$DIR"
CONFIG="$DIR/codesign.cnf"
KEY="$DIR/private-key.pem"
CERT="$DIR/certificate.pem"
P12="$DIR/identity.p12"

cat > "$CONFIG" <<'EOF'
[req]
prompt = no
distinguished_name = dn
x509_extensions = extensions

[dn]
CN = TNT Go Driver Local Signing
O = TNT Go Driver Local

[extensions]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
EOF

if [[ ! -f "$KEY" || ! -f "$CERT" ]]; then
    openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes -utf8 \
        -keyout "$KEY" -out "$CERT" -config "$CONFIG" >/dev/null 2>&1
fi

PASSWORD="$(openssl rand -hex 24)"
openssl pkcs12 -export -out "$P12" -inkey "$KEY" -in "$CERT" \
    -passout "pass:$PASSWORD" >/dev/null 2>&1
security import "$P12" -k "$KEYCHAIN" -P "$PASSWORD" \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null
rm -f "$P12"
chmod 600 "$KEY" "$CERT" "$CONFIG"

if security find-identity "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "Created signing identity: $IDENTITY"
else
    echo "Could not create the signing identity." >&2
    exit 1
fi
