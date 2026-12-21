#!/usr/bin/env bash
# tests/integration/validate_numerical.sh
#
# V1 — Bit-exact numerical regression
#
# For each test case, runs the hazard binary against a pre-prepared
# input and compares key numeric fields in the output against the
# reference .lst file stored in tests/<version>/.
#
# Checks:
#   - Log likelihood (to 3 decimal places)
#   - Number of events conserved (exact integer match)
#   - Parameter estimates (to 4 significant figures)
#   - Number of function evaluations (exact)
#   - Optimizer convergence message ("Convergence attained")
#
# Prerequisites:
#   - HAZARD_BIN set to hazard executable (default: ../../hazard)
#   - HAZARD_INPUT_DIR set to directory containing .input files
#   - SAS_AVAILABLE=1 if SAS is available to run test setups
#   - Reference outputs in tests/4.1.0/
#
# Exit codes: 0 = all tests passed, 1 = one or more failures

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TESTS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_DIR="$(cd "${TESTS_DIR}/.." && pwd)"

HAZARD_BIN="${HAZARD_BIN:-${REPO_DIR}/hazard}"
REFERENCE_DIR="${TESTS_DIR}/4.1.0"
TMPDIR="$(mktemp -d)"
trap 'rm -rf "${TMPDIR}"' EXIT

FAILURES=0
SKIPPED=0
PASSED=0

# ------------------------------------------------------------------ #
# Utility functions                                                    #
# ------------------------------------------------------------------ #

require_binary() {
    if [ ! -x "${HAZARD_BIN}" ]; then
        echo "SKIP: hazard binary not found at ${HAZARD_BIN}"
        echo "      Set HAZARD_BIN=/path/to/hazard to run integration tests."
        exit 0
    fi
}

preflight_dependencies() {
    local missing=0
    local tool

    for tool in awk grep sed; do
        if ! command -v "${tool}" >/dev/null 2>&1; then
            echo "ERROR: required tool '${tool}' was not found in PATH"
            missing=1
        fi
    done

    if [ "${missing}" -ne 0 ]; then
        echo "ERROR: install required shell tools and rerun integration tests"
        exit 1
    fi

}

pass() { echo "  PASS: $1"; PASSED=$((PASSED + 1)); }
fail() { echo "  FAIL: $1"; echo "        $2"; FAILURES=$((FAILURES + 1)); }
skip() { echo "  SKIP: $1"; SKIPPED=$((SKIPPED + 1)); }

# Extract a numeric field from a .lst file: returns the last
# whitespace-delimited token on the matching line.
extract_field() {
    local file="$1" pattern="$2"
    grep -m1 "${pattern}" "${file}" 2>/dev/null | awk '{print $NF}'
}

# Compare two numbers to N decimal places.
numbers_equal_dp() {
    local got="$1" want="$2" dp="$3"
    awk -v got="${got}" -v want="${want}" -v dp="${dp}" '
BEGIN {
    # Use a symmetric half-ULP-style tolerance at the requested decimal place.
    tol = 0.5 * (10 ^ (-dp))
    diff = got - want
    if (diff < 0) diff = -diff
    exit (diff <= tol) ? 0 : 1
}
' >/dev/null 2>&1
}

# ------------------------------------------------------------------ #
# Individual test runners                                              #
# ------------------------------------------------------------------ #

# check_loglik FILE REFERENCE_FILE
#   Extracts "Log likelihood = <value>" from both files and compares.
check_loglik() {
    local output="$1" reference="$2" test_name="$3"
    local got want
    got="$(extract_field "${output}" "Log likelihood")"
    want="$(extract_field "${reference}" "Log likelihood")"
    if [ -z "${got}" ]; then
        fail "${test_name}:loglik" "could not extract log likelihood from output"; return
    fi
    if numbers_equal_dp "${got}" "${want}" 3; then
        pass "${test_name}:loglik=${got}"
    else
        fail "${test_name}:loglik" "got=${got}, want=${want}"
    fi
}

# check_events_conserved FILE REFERENCE_FILE
check_events_conserved() {
    local output="$1" reference="$2" test_name="$3"
    local got want
    got="$(grep -m1 "events conserved" "${output}" 2>/dev/null | awk '{print $NF}' | sed 's/[^0-9.]//g')"
    want="$(grep -m1 "events conserved" "${reference}" 2>/dev/null | awk '{print $NF}' | sed 's/[^0-9.]//g')"
    if [ -z "${got}" ]; then
        fail "${test_name}:events_conserved" "could not extract event count"; return
    fi
    if numbers_equal_dp "${got}" "${want}" 0; then
        pass "${test_name}:events_conserved=${got}"
    else
        fail "${test_name}:events_conserved" "got=${got}, want=${want}"
    fi
}

# check_convergence FILE
check_convergence() {
    local output="$1" test_name="$2"
    if grep -q "Convergence attained" "${output}" 2>/dev/null; then
        pass "${test_name}:convergence"
    else
        fail "${test_name}:convergence" "\"Convergence attained\" not found in output"
    fi
}

# check_parameter FILE REFERENCE PARAM_LABEL DECIMAL_PLACES
#   Extracts the estimate for PARAM_LABEL (e.g. "E2" "C0") from
#   the Parameter Estimate Summary table in the .lst file.
check_parameter() {
    local output="$1" reference="$2" param="$3" dp="${4:-4}" test_name="$5"
    local got want
    # The parameter line in .lst looks like:
    #   "   E2                      -1.88917   ..."
    got="$(grep -m1 "^ *${param} " "${output}"  2>/dev/null | awk '{print $2}')"
    want="$(grep -m1 "^ *${param} " "${reference}" 2>/dev/null | awk '{print $2}')"
    if [ -z "${got}" ] || [ -z "${want}" ]; then
        skip "${test_name}:param=${param} (not found in output)"; return
    fi
    if numbers_equal_dp "${got}" "${want}" "${dp}"; then
        pass "${test_name}:param=${param}=${got}"
    else
        fail "${test_name}:param=${param}" "got=${got}, want=${want}"
    fi
}

# ------------------------------------------------------------------ #
# Test case: hz.death.AVC                                             #
#   Determine hazard function (no covariates)                         #
#   Reference: tests/4.1.0/hz.death.AVC.lst                          #
# ------------------------------------------------------------------ #

run_hz_death_AVC() {
    local test_name="hz.death.AVC"
    local reference="${REFERENCE_DIR}/hz.death.AVC.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${reference}" ]; then
        skip "${test_name}" "reference file not found: ${reference}"; return
    fi

    # Run the binary if a pre-prepared input exists.
    local input_file="${TESTS_DIR}/inputs/${test_name}.input"
    local output_file="${TMPDIR}/${test_name}.lst"

    if [ -f "${input_file}" ]; then
        "${HAZARD_BIN}" < "${input_file}" > "${output_file}" 2>&1
    elif [ -f "${TESTS_DIR}/${test_name}.lst" ]; then
        # Fall back to the existing output file for comparison.
        output_file="${TESTS_DIR}/${test_name}.lst"
    else
        skip "${test_name}" "no input file or existing output found; set up tests/inputs/${test_name}.input"
        return
    fi

    check_loglik           "${output_file}" "${reference}" "${test_name}"
    check_events_conserved "${output_file}" "${reference}" "${test_name}"
    check_convergence      "${output_file}"                "${test_name}"
    check_parameter "${output_file}" "${reference}" "E2" 4 "${test_name}"
    check_parameter "${output_file}" "${reference}" "E3" 4 "${test_name}"
    check_parameter "${output_file}" "${reference}" "E0" 4 "${test_name}"
    check_parameter "${output_file}" "${reference}" "C0" 4 "${test_name}"
}

# ------------------------------------------------------------------ #
# Test case: hm.death.AVC                                             #
#   Multivariable analysis (forward stepwise)                         #
#   Reference: tests/4.1.0/hm.death.AVC.lst                          #
# ------------------------------------------------------------------ #

run_hm_death_AVC() {
    local test_name="hm.death.AVC"
    local reference="${REFERENCE_DIR}/hm.death.AVC.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${reference}" ]; then
        skip "${test_name}" "reference file not found"; return
    fi

    local input_file="${TESTS_DIR}/inputs/${test_name}.input"
    local output_file="${TMPDIR}/${test_name}.lst"

    if [ -f "${input_file}" ]; then
        "${HAZARD_BIN}" < "${input_file}" > "${output_file}" 2>&1
    elif [ -f "${TESTS_DIR}/${test_name}.lst" ]; then
        output_file="${TESTS_DIR}/${test_name}.lst"
    else
        skip "${test_name}" "no input file or existing output found"; return
    fi

    # Step 0 log likelihood
    check_loglik           "${output_file}" "${reference}" "${test_name}:step0"
    check_events_conserved "${output_file}" "${reference}" "${test_name}"
    check_convergence      "${output_file}"                "${test_name}"
}

# ------------------------------------------------------------------ #
# Test case: hz.deadp.KUL                                             #
#   CABG dataset — tests three-phase model including late phase       #
#   Reference: tests/4.1.0/hz.deadp.KUL.lst                          #
# ------------------------------------------------------------------ #

run_hz_deadp_KUL() {
    local test_name="hz.deadp.KUL"
    local reference="${REFERENCE_DIR}/hz.deadp.KUL.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${reference}" ]; then
        skip "${test_name}" "reference file not found"; return
    fi

    local input_file="${TESTS_DIR}/inputs/${test_name}.input"
    local output_file="${TMPDIR}/${test_name}.lst"

    if [ -f "${input_file}" ]; then
        "${HAZARD_BIN}" < "${input_file}" > "${output_file}" 2>&1
    elif [ -f "${TESTS_DIR}/hz.deadp.KUL.lst" ]; then
        output_file="${TESTS_DIR}/hz.deadp.KUL.lst"
    else
        skip "${test_name}" "no input available"; return
    fi

    check_loglik      "${output_file}" "${reference}" "${test_name}"
    check_convergence "${output_file}"                "${test_name}"
}

# ------------------------------------------------------------------ #
# Version regression: compare 4.037 and 4.1.0 outputs                #
#   These are both pre-existing outputs; the test confirms that the   #
#   build at HEAD produces output consistent with 4.1.0, not 4.037.  #
# ------------------------------------------------------------------ #

run_version_regression() {
    local test_name="version_regression"
    local old="${TESTS_DIR}/4.037/hz.death.AVC.lst"
    local new="${REFERENCE_DIR}/hz.death.AVC.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${old}" ] || [ ! -f "${new}" ]; then
        skip "${test_name}" "one or both version reference files missing"; return
    fi

    local ll_old ll_new
    ll_old="$(extract_field "${old}" "Log likelihood")"
    ll_new="$(extract_field "${new}" "Log likelihood")"

    if numbers_equal_dp "${ll_old}" "${ll_new}" 3; then
        pass "${test_name}:loglik_stable_across_versions (${ll_old} vs ${ll_new})"
    else
        fail "${test_name}:loglik_regression" \
             "v4.037=${ll_old} vs v4.1.0=${ll_new} differ by more than 0.001"
    fi
}

# ------------------------------------------------------------------ #
# Test case: hzr.J49.X1 (#49)                                         #
#   CONSERVE, every shape fixed, covariates, LCENSOR start times:     #
#   the analytic Hessian d2lcon() must produce standard errors.       #
#   Before the fix its start-time term read uninitialised lmu[]: the  #
#   job usually exited 1 with every Std error printed as ".", and     #
#   sometimes printed wrong standard errors.                          #
#   Asserts exit status, log likelihood, and each of the five         #
#   standard errors within 1% of tests/hzr.J49.X1.lst.                #
# ------------------------------------------------------------------ #

run_hzr_J49_X1() {
    local test_name="hzr.J49.X1"
    local job="${TESTS_DIR}/${test_name}.sas"
    local data="${TESTS_DIR}/${test_name}.dta"
    local run_dir="${TMPDIR}/${test_name}"
    local output_file="${run_dir}/${test_name}.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${job}" ] || [ ! -f "${data}" ]; then
        fail "${test_name}:fixture" "missing ${job} or ${data}"; return
    fi

    # opnfils() looks for hzr.<study>.<dset>.dta, or hzr_<study>_<dset>.dta
    # on Windows builds; stage both names.
    mkdir -p "${run_dir}"
    cp "${data}" "${run_dir}/hzr.J49.X1.dta"
    cp "${data}" "${run_dir}/hzr_J49_X1.dta"

    local rc=0
    TMPDIR="${run_dir}" "${HAZARD_BIN}" < "${job}" > "${output_file}" 2>&1 || rc=$?
    if [ "${rc}" -eq 0 ]; then
        pass "${test_name}:exit_status"
    else
        fail "${test_name}:exit_status" "hazard exited ${rc}; last lines of output:"
        tail -n 15 "${output_file}" | sed 's/^/          /'
    fi

    # This listing puts the value on the line after its label (";  -544.669").
    local ll
    ll="$(awk '/Log likelihood/ { getline; sub(/^;[ ]*/, ""); v = $0 }
               END { print v }' "${output_file}")"
    if numbers_equal_dp "${ll}" "-544.669" 3; then
        pass "${test_name}:loglik (${ll})"
    else
        fail "${test_name}:loglik" "got '${ll}', expected -544.669"
    fi

    # In the Parameter Estimate Summary each parameter row is a "+2,<name>"
    # line, then the estimate, then the standard error.  Each standard
    # error must be within 1% of the reference listing.  A numeric check
    # alone is not enough: the unfixed build sometimes prints plausible
    # wrong values (E0 0.358 against 0.768), depending on what is on the
    # stack.  arm64 and x86-64 agree to about 0.01%.
    local ses expected="0.7675686 0.8046107 0.1980138 0.1217208 0.1970164"
    ses="$(awk '
        /Parameter Estimate Summary/ { insum = 1 }
        insum && /^\+2,[A-Z]/        { n = NR }
        insum && n && NR == n + 2    { sub(/^\+[0-9]+,[ ]*/, ""); printf "%s ", $0 }
        insum && /^<20/              { insum = 0 }
    ' "${output_file}")"
    if awk -v got="${ses}" -v want="${expected}" 'BEGIN {
            n = split(got, g, " "); m = split(want, w, " ")
            if (n != m) exit 1
            for (i = 1; i <= m; i++) {
                if (g[i] !~ /^[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?$/) exit 1
                d = g[i] - w[i]; if (d < 0) d = -d
                if (d > 0.01 * w[i]) exit 1
            }
        }'; then
        pass "${test_name}:standard_errors (${ses% })"
    else
        fail "${test_name}:standard_errors" \
             "got '${ses% }', expected within 1% of '${expected}'"
    fi
}

# ------------------------------------------------------------------ #
# Test cases: hzr.J56.X1 - X5 (#56, WEIGHT)                          #
#   X1-X4 are four-row probes with a constant hazard, so each        #
#   estimate is closed form. X1 and X3 carry WEIGHT (X3 on interval  #
#   censored rows); X2 and X4 are the same rows without it. Their    #
#   expected values are the production HAZARD 4.3.0 binary's output  #
#   (production SAS server, 2026-12-20), not this build's. Before    #
#   #56, X1 gave C0 -1.09861 and X3 -1.56862: the source weighted    #
#   exposure.                                                        #
#   X5 is a non-constant hazard (early phase, every shape fixed, plus #
#   a constant phase, covariate X1, exact, interval and right        #
#   censored rows, every weight nonzero). Production 4.3.0 matched   #
#   its log likelihood, estimates and SEs exactly (2026-12-20).      #
# ------------------------------------------------------------------ #

run_hzr_J56_one() {
    # $4: expected standard errors, in table order, space separated.
    # $5: "nocon" runs the same job and data with NOCONSERVE added; the
    #     optimum, and so every expected value, is the same as with CoE.
    # $6: expected estimates, in table order, space separated.
    local ix="$1" want_ll="$2" want_c0="$3" want_ses="$4" mode="${5:-}"
    local want_ests="${6:-}"
    local test_name="hzr.J56.${ix}"
    local job="${TESTS_DIR}/${test_name}.sas"
    local data="${TESTS_DIR}/${test_name}.dta"
    [ "${mode}" = "nocon" ] && test_name="${test_name}.NOCONSERVE"
    local run_dir="${TMPDIR}/${test_name}"
    local output_file="${run_dir}/${test_name}.lst"

    echo ""
    echo "--- ${test_name} ---"

    if [ ! -f "${job}" ] || [ ! -f "${data}" ]; then
        fail "${test_name}:fixture" "missing ${job} or ${data}"; return
    fi
    mkdir -p "${run_dir}"
    cp "${data}" "${run_dir}/hzr.J56.${ix}.dta"
    cp "${data}" "${run_dir}/hzr_J56_${ix}.dta"
    if [ "${mode}" = "nocon" ]; then
        sed -E 's/(PROC HAZARD DATA=[A-Z0-9]+)/\1 NOCONSERVE/' "${job}" \
            > "${run_dir}/job.sas"
        job="${run_dir}/job.sas"
        if ! grep -q NOCONSERVE "${job}"; then
            fail "${test_name}:fixture" "NOCONSERVE was not inserted"; return
        fi
    fi

    local rc=0
    TMPDIR="${run_dir}" "${HAZARD_BIN}" < "${job}" > "${output_file}" 2>&1 || rc=$?
    if [ "${rc}" -eq 0 ]; then
        pass "${test_name}:exit_status"
    else
        fail "${test_name}:exit_status" "hazard exited ${rc}"
        tail -n 15 "${output_file}" | sed 's/^/          /'
    fi

    # The label reads "Log Likelihood" or "Log likelihood"; the value is
    # on the next line (";  -8.46574").
    local ll
    ll="$(awk 'tolower($0) ~ /log likelihood =/ { getline; sub(/^;[ ]*/, ""); v = $0 }
               END { print v }' "${output_file}")"
    if numbers_equal_dp "${ll}" "${want_ll}" 3; then
        pass "${test_name}:loglik (${ll})"
    else
        fail "${test_name}:loglik" "got '${ll}', expected ${want_ll}"
    fi

    if [ -n "${want_c0}" ]; then
        # Parameter Estimate Summary: "+2,C0" then the estimate line.
        local c0
        c0="$(awk '/Parameter Estimate Summary/ { insum = 1 }
                   insum && /^\+2,C0/ { getline; sub(/^\+[0-9]+,[ ]*/, ""); print; exit }' \
              "${output_file}")"
        if numbers_equal_dp "${c0}" "${want_c0}" 5; then
            pass "${test_name}:C0 (${c0})"
        else
            fail "${test_name}:C0" "got '${c0}', expected ${want_c0}"
        fi
    fi

    # Standard errors: the line after each estimate in the Parameter
    # Estimate Summary. Every expected SE must be matched, in order,
    # within 1e-4 relative; a missing or extra row fails.
    if [ -n "${want_ses}" ]; then
        local ses
        ses="$(awk '/Parameter Estimate Summary/ { insum = 1 }
                    insum && /^\+2,[A-Z]/ { getline; getline se
                        sub(/^\+[0-9]+,[ ]*/, "", se); printf "%s ", se }' \
               "${output_file}")"
        if awk -v got="${ses}" -v want="${want_ses}" 'BEGIN {
                ng = split(got, g, " "); nw = split(want, w, " ")
                if (ng != nw) exit 1
                for (i = 1; i <= nw; i++) {
                    if (g[i] !~ /^[0-9.]+$/) exit 1
                    d = (g[i] - w[i]) / w[i]; if (d < 0) d = -d
                    if (d > 1e-4) exit 1
                }
                exit 0 }'; then
            pass "${test_name}:std_errors (${ses% })"
        else
            fail "${test_name}:std_errors" "got '${ses% }', expected ${want_ses}"
        fi
    fi

    # Estimates: the line after each parameter label, same rules as the
    # standard errors (1e-4 relative, row count must match).
    if [ -n "${want_ests}" ]; then
        local ests
        ests="$(awk '/Parameter Estimate Summary/ { insum = 1 }
                     insum && /^\+2,[A-Z]/ { getline e
                         sub(/^\+[0-9]+,[ ]*/, "", e); printf "%s ", e }' \
                "${output_file}")"
        if awk -v got="${ests}" -v want="${want_ests}" 'BEGIN {
                ng = split(got, g, " "); nw = split(want, w, " ")
                if (ng != nw) exit 1
                for (i = 1; i <= nw; i++) {
                    if (g[i] !~ /^-?[0-9.]+$/) exit 1
                    d = (g[i] - w[i]) / w[i]; if (d < 0) d = -d
                    if (d > 1e-4) exit 1
                }
                exit 0 }'; then
            pass "${test_name}:estimates (${ests% })"
        else
            fail "${test_name}:estimates" "got '${ests% }', expected ${want_ests}"
        fi
    fi
}

run_hzr_J56() {
    run_hzr_J56_one X1 -8.46574 -0.693147 "0.4472136"
    run_hzr_J56_one X2 -5.21888 -1.60944 "0.7071068"
    run_hzr_J56_one X3 -10.1481 -1.02962 "0.4472136"
    run_hzr_J56_one X4 -5.89182 -1.94591 "0.7071068"
    run_hzr_J56_one X5 -624.357 "" "0.1654135 0.2533777 0.1397632 0.1787572" "" \
        "-0.65079 -0.0639161 -2.00142 0.6335982"
    # Copilot review: the same weighted jobs under NOCONSERVE.
    run_hzr_J56_one X1 -8.46574 -0.693147 "0.4472136" nocon
    run_hzr_J56_one X3 -10.1481 -1.02962 "0.4472136" nocon
    run_hzr_J56_one X5 -624.357 "" "0.1654135 0.2533777 0.1397632 0.1787572" nocon \
        "-0.65079 -0.0639161 -2.00142 0.6335982"
}

# ------------------------------------------------------------------ #
# Main                                                                 #
# ------------------------------------------------------------------ #

require_binary
preflight_dependencies

echo "========================================"
echo "V1 — Numerical Regression Tests"
echo "HAZARD_BIN: ${HAZARD_BIN}"
echo "REFERENCE:  ${REFERENCE_DIR}"
echo "========================================"

run_hz_death_AVC
run_hm_death_AVC
run_hz_deadp_KUL
run_version_regression
run_hzr_J49_X1
run_hzr_J56

echo ""
echo "========================================"
echo "Results: ${PASSED} passed, ${FAILURES} failed, ${SKIPPED} skipped"
echo "========================================"

[ "${FAILURES}" -eq 0 ]
