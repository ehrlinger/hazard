#!/usr/bin/env bash
#
# test-no-site-identifiers.sh: check that check-no-site-identifiers.sh fails
# on an internal hostname in any letter case, and passes on allowed text.
#
# Each case runs a copy of the scan over a temporary tree holding one line.
# The domains are put together at run time, because the scan also reads this
# file.
#
# Usage: tests/test-no-site-identifiers.sh
# Exit:  0 = every case behaved, 1 = at least one did not, 2 = setup failure

set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)" || exit 2
work="$(mktemp -d)" || exit 2
trap 'rm -rf "${work}"' EXIT
mkdir "${work}/tests" || exit 2
cp "${here}/check-no-site-identifiers.sh" "${work}/tests/" || exit 2

dot="."
net="cchs${dot}net"
org="lerner${dot}ccf${dot}org"
upper() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]'; }

failed=0
expect() {  # $1 = expected exit status, $2 = label, $3 = line to scan
    printf '%s\n' "$3" > "${work}/sample.txt"
    out="$(bash "${work}/tests/check-no-site-identifiers.sh" 2>&1)"
    rc=$?
    if [ "${rc}" -eq "$1" ]; then
        echo "ok: $2"
    else
        echo "FAIL: $2 (exit ${rc}, expected $1)"
        printf '%s\n' "${out}" | sed 's/^/    /'
        failed=1
    fi
}

expect 1 "lowercase host"            "ran on myhost.${net}"
expect 1 "uppercase host"            "ran on $(upper "myhost.${net}")"
expect 1 "mixed-case host"           "ran on MyHost.${org}"
expect 1 "uppercase domain only"     "ran on myhost.$(upper "${org}")"
expect 1 "host beside public URL"    "www.${org} and $(upper "myhost.${org}")"
expect 0 "public URL"                "see http://www.${org}/"
expect 0 "public URL in uppercase"   "see $(upper "www.${org}")"
expect 0 "mail address"              "write to someone@${org}"
expect 0 "ordinary text"             "no hosts here"

exit "${failed}"
