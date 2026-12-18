#!/usr/bin/env bash
# 5-Phase CI Quality Gate for the Payment Ledger

failures=0

pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1" >&2; (( failures++ )); }

# Phase 1 — Structure
check_structure() {
  echo "=== Phase 1: Structure ==="
  local dir
  for dir in batches scripts tests/sample_batches; do
    if [[ -d "$dir" ]]; then
      pass "Directory '$dir' exists"
    else
      fail "Directory '$dir' is missing"
    fi
  done
  if [[ -f tests/expected_output.txt ]]; then
    pass "File 'tests/expected_output.txt' exists"
  else
    fail "File 'tests/expected_output.txt' is missing"
  fi
}

# Phase 2 — Script Hygiene & Syntax
check_scripts() {
  echo "=== Phase 2: Script Hygiene & Syntax ==="
  local script first_line
  for script in scripts/*.sh; do
    [[ -e "$script" ]] || { fail "No scripts found in scripts/"; return; }

    first_line=$(head -n 1 "$script")
    if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
      pass "$script has a valid shebang"
    else
      fail "$script has an invalid shebang: '$first_line'"
    fi

    if [[ -x "$script" ]]; then
      pass "$script is executable"
    else
      fail "$script is not executable"
    fi

    if bash -n "$script" 2>/dev/null; then
      pass "$script passes syntax check"
    else
      fail "$script has syntax errors"
    fi
  done
}

# Phase 3 — Secret Scan
check_secrets() {
  echo "=== Phase 3: Secret Scan ==="
  local matches
  matches=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ 2>/dev/null)
  if [[ -n "$matches" ]]; then
    fail "Possible secrets found:"
    echo "$matches" >&2
  else
    pass "No secrets found in batches/ or scripts/"
  fi
}

# Phase 4 — CSV Schema Validation
check_batches() {
  echo "=== Phase 4: CSV Schema Validation ==="
  local file line_no tx_id category status amount extra file_ok
  for file in batches/*.csv; do
    [[ -e "$file" ]] || { fail "No CSV files found in batches/"; return; }

    if [[ ! -s "$file" ]]; then
      fail "$file is empty"
      continue
    fi

    file_ok=1
    line_no=0
    while IFS=, read -r tx_id category status amount extra; do
      (( line_no++ ))
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        fail "$file line $line_no: must have exactly 4 columns"
        file_ok=0
      fi
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        fail "$file line $line_no: invalid status '$status'"
        file_ok=0
      fi
      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        fail "$file line $line_no: invalid amount '$amount'"
        file_ok=0
      fi
    done < "$file"

    (( file_ok )) && pass "$file schema is valid"
  done
}

# Phase 5 — Automated Functional Test
check_functional_test() {
  echo "=== Phase 5: Functional Test ==="
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    pass "Report output matches tests/expected_output.txt"
  else
    fail "Report output does not match tests/expected_output.txt"
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

echo "=================================="
if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
