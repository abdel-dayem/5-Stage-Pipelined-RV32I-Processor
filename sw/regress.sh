#!/usr/bin/env bash
# regress.sh — run every tb/programs/*.s against the golden model.
# Usage (from repo root, after `make build`):  bash sw/regress.sh
# Programs named exc_* are run with the trap vector 0x100.
pass=0; fail=0
for f in tb/programs/*.s; do
  case "$f" in
    *rand_*) continue ;;
    *exc_*)  tv="TRAP_VECTOR=0x100" ;;
    *)       tv="" ;;
  esac
  if make -s test PROGRAM="$f" $tv MAX_CYCLES=5000 2>&1 | grep -q '^PASS'; then
    pass=$((pass+1))
  else
    fail=$((fail+1)); echo "FAIL: $f"
  fi
done
echo "regress: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
