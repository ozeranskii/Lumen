#!/usr/bin/env bash
# Fetches the production Product Attestation Authority (PAA) roots that LumenKit trusts
# from the CSA Distributed Compliance Ledger (DCL), the source of truth for them.
#
# It follows the Matter SDK's credentials/fetch_paa_certs_from_dcl.py: every approved
# root certificate on the production ledger except the CSA root that signs
# Certification Declarations, which isn't a PAA.
#
# Usage: scripts/update-paa-roots.sh            fetches the roots; prints how many it wrote
#        scripts/update-paa-roots.sh --print-dir  prints the roots' directory, relative to
#                                                 the repository root
# Needs curl, jq and openssl.
set -euo pipefail

ledger="https://on.dcl.csa-iot.org"
# Matter Certification and Testing CA (vid 0xC5A0), which signs Certification Declarations.
cd_signing_root="97:E4:69:D0:C5:04:14:C2:6F:C7:01:F7:7E:94:77:39:09:8D:F6:A5"
relative_dir="Packages/LumenKit/Sources/LumenKit/Resources/PAA"
if [ "${1:-}" = "--print-dir" ]; then
    echo "$relative_dir"
    exit 0
fi
target_dir="$(cd "$(dirname "$0")/.." && pwd)/$relative_dir"

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT

fetch() {
    curl --fail --silent --show-error --retry 3 --max-time 30 --proto '=https' "$ledger$1"
}

# Accepts only a self-signed certificate authority certificate with the subject key
# identifier the ledger lists, the shape the Matter specification gives a PAA. Expiry
# isn't checked: attestation checks validity itself.
check_root() {
    local pem="$1" key_id="$2"
    openssl x509 -in "$pem" -noout 2>/dev/null ||
        { echo "$key_id isn't a certificate." >&2; return 1; }
    grep -q "CA:TRUE" <<<"$(openssl x509 -in "$pem" -noout -ext basicConstraints 2>/dev/null)" ||
        { echo "$key_id isn't a certificate authority." >&2; return 1; }
    openssl verify -no_check_time -check_ss_sig -CAfile "$pem" "$pem" >/dev/null 2>&1 ||
        { echo "$key_id isn't self-signed." >&2; return 1; }
    grep -qi "${key_id}" <<<"$(openssl x509 -in "$pem" -noout -ext subjectKeyIdentifier 2>/dev/null)" ||
        { echo "$key_id doesn't match the certificate's subject key identifier." >&2; return 1; }
}

fetch /dcl/pki/root-certificates |
    jq -r '.approvedRootCertificates.certs[] | [.subject, .subjectKeyId] | @tsv' >"$staging/roots.tsv"

found=0
while IFS=$'\t' read -r subject key_id; do
    [ "$key_id" = "$cd_signing_root" ] && continue
    path="$(jq -rn --arg subject "$subject" --arg key_id "$key_id" '"\($subject | @uri)/\($key_id | @uri)"')"
    fetch "/dcl/pki/certificates/$path" | jq -r '.approvedCertificates.certs[0].pemCert' >"$staging/root.pem"
    check_root "$staging/root.pem" "$key_id"
    # Named by subject key identifier, which is unique and stable across updates.
    openssl x509 -in "$staging/root.pem" -outform DER -out "$staging/${key_id//:/}.der"
    found=$((found + 1))
done <"$staging/roots.tsv"

# A sudden drop to fewer than half the bundled roots points to a problem with the ledger.
bundled="$(find "$target_dir" -name '*.der' | wc -l | tr -d ' ')"
if [ "$found" -eq 0 ] || [ $((found * 2)) -lt "$bundled" ]; then
    echo "Found $found roots, $bundled bundled; refusing to replace the bundled roots." >&2
    exit 1
fi

rm -f "$target_dir"/*.der
cp "$staging"/*.der "$target_dir"/
echo "$found"
