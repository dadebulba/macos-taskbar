#!/bin/bash
# One-time: creates the code-signing identity in its own password-protected keychain (see README).
set -euo pipefail
KEYCHAIN=~/Library/Keychains/taskbar-signing.keychain-db
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
  -subj "/CN=Taskbar Local Signing" -addext "extendedKeyUsage=codeSigning" \
  -addext "keyUsage=critical,digitalSignature" -addext "basicConstraints=critical,CA:FALSE" 2>/dev/null
PASS=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout "pass:$PASS"

echo "Choose a password for the new Taskbar signing keychain (asked on every build):"
security create-keychain "$KEYCHAIN"
security set-keychain-settings -l -u -t 300 "$KEYCHAIN"
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign
security lock-keychain "$KEYCHAIN"
# codesign only finds the identity's certificate in keychains on the search list.
security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$KEYCHAIN"
