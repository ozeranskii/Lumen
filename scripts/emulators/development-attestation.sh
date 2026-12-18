# shellcheck shell=bash
# Exports the Matter SDK's test attestation certificates for a debug build of Lumen, which
# reads them through DevelopmentAttestation: LUMEN_DEVELOPMENT_PAA_ROOTS and
# LUMEN_DEVELOPMENT_CD_SIGNERS, each a property list array of base64 DER.
#
# Usage: source scripts/emulators/development-attestation.sh <SDK directory>

# Base64 has characters that only a quoted string may hold. A PEM body is the DER in base64.
der() { printf '"%s"' "$(base64 -i "$1" | tr -d '\n')"; }
pem() { printf '"%s"' "$(sed '/-----/d' "$1" | tr -d '\n')"; }
certificates="${1:?usage: source development-attestation.sh <SDK directory>}/credentials"
LUMEN_DEVELOPMENT_PAA_ROOTS="($(der "$certificates/development/paa-root-certs/Chip-Test-PAA-FFF1-Cert.der"),$(der "$certificates/development/paa-root-certs/Chip-Test-PAA-NoVID-Cert.der"))"
LUMEN_DEVELOPMENT_CD_SIGNERS="($(pem "$certificates/test/certification-declaration/Chip-Test-CD-Signing-Cert.pem"))"
export LUMEN_DEVELOPMENT_PAA_ROOTS LUMEN_DEVELOPMENT_CD_SIGNERS
