#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="${1:-SidebarLocal Signing}"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$CERT_NAME"; then
  echo "Code signing identity '$CERT_NAME' is already installed and trusted."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cnf" << EOF
[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
prompt             = no
x509_extensions    = v3_codesign

[ req_distinguished_name ]
CN = $CERT_NAME

[ v3_codesign ]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:true, pathlen:0
EOF

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cnf"

openssl pkcs12 -export \
  -out "$TMP_DIR/cert.p12" \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -certpbe PBE-SHA1-3DES \
  -keypbe PBE-SHA1-3DES \
  -macalg SHA1 \
  -passout pass:sidebarlocal

LOGIN_KC="$HOME/Library/Keychains/login.keychain-db"
security import "$TMP_DIR/cert.p12" -k "$LOGIN_KC" -P "sidebarlocal" -T /usr/bin/codesign
security add-trusted-cert -r trustRoot -p codeSign -k "$LOGIN_KC" "$TMP_DIR/cert.pem"

echo "Installed and trusted code signing certificate: $CERT_NAME"
security find-identity -v -p codesigning | grep "$CERT_NAME" || true
