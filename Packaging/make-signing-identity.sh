#!/usr/bin/env bash
# Creates the self-signed code-signing identity build-app.sh signs with, so the
# app keeps one signature across rebuilds. Safe to rerun: does nothing when the
# identity already exists. Usage: Packaging/make-signing-identity.sh
set -euo pipefail

NAME="${SHORTY_SIGN_IDENTITY:-Shorty Local Signing}"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

if security find-identity "${KEYCHAIN}" | grep -Fq "\"${NAME}\""; then
  echo "Identity '${NAME}' already exists."
  exit 0
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

cat > "${WORK_DIR}/req.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = ${NAME}
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# The system LibreSSL writes a PKCS#12 that `security import` accepts; newer
# OpenSSL defaults to ciphers the keychain cannot read.
OPENSSL=/usr/bin/openssl
"${OPENSSL}" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -config "${WORK_DIR}/req.cnf" \
  -keyout "${WORK_DIR}/key.pem" -out "${WORK_DIR}/cert.pem" 2>/dev/null
"${OPENSSL}" pkcs12 -export -name "${NAME}" -passout pass:shorty \
  -inkey "${WORK_DIR}/key.pem" -in "${WORK_DIR}/cert.pem" \
  -out "${WORK_DIR}/identity.p12"

# -T lets codesign use the key without a keychain prompt on every build.
security import "${WORK_DIR}/identity.p12" -k "${KEYCHAIN}" -P shorty \
  -T /usr/bin/codesign >/dev/null

echo "Created identity '${NAME}' in ${KEYCHAIN}."
