#!/usr/bin/env bash
# tests/shiftmule-smoke.sh — smoke test for the bin/local81 shim and the playbooks.
#
# The playbook runner itself now lives in ShiftMule and is tested there (hermetic
# stubs plus a real-sshd end-to-end test). What poplab still owns, and this checks:
#   1. bin/local81 is a shim that fails loudly, not silently, without ShiftMule;
#   2. every playbook in shiftmule/playbooks/ lints;
#   3. a run without --apply is a dry run that never executes ssh or rsync.
# Runs offline. Parts 2 and 3 are skipped (not failed) where ShiftMule is absent.
set -uo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
FAIL=0
L81="$ROOT/bin/local81"
export NO_COLOR=1

pass() { printf '  ok   %s\n' "$1"; return 0; }
fail() { printf '  FAIL %s\n' "$1"; FAIL=$((FAIL+1)); return 0; }

TMP="$(mktemp -d -t shiftmule-smoke.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# -- 1. the shim -------------------------------------------------------------
if [[ -x "$L81" ]]; then pass "bin/local81 is executable"; else fail "bin/local81 is executable"; fi

missing_out="$(env -i HOME="$TMP" PATH=/usr/bin:/bin bash "$L81" lint x 2>&1)"; missing_rc=$?
if command -v shiftmule >/dev/null 2>&1 && [[ "$(command -v shiftmule)" == /usr/* ]]; then
  pass "shim without ShiftMule (skipped: installed system-wide)"
elif [[ "$missing_rc" -eq 127 && "$missing_out" == *"not installed"* ]]; then
  pass "shim without ShiftMule exits 127 and says how to install it"
else
  fail "shim without ShiftMule exits 127 and says how to install it (rc=$missing_rc)"
fi

if ! command -v shiftmule >/dev/null 2>&1 && [[ ! -x "$HOME/.local/bin/shiftmule" ]]; then
  printf '  skip playbook checks: ShiftMule is not installed here\n'
  [[ "$FAIL" -eq 0 ]] && { echo "shiftmule-smoke: ok"; exit 0; }
  echo "shiftmule-smoke: $FAIL failure(s)"; exit 1
fi

# -- 2. every playbook lints ---------------------------------------------------
for playbook in shiftmule/playbooks/*.yml; do
  if "$L81" lint "$playbook" >/dev/null 2>&1; then pass "lint $playbook"; else fail "lint $playbook"; fi
done

# -- 3. dry run is the default, and it opens no socket -------------------------
mkdir -p "$TMP/bin"
for tool in ssh rsync; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >> "%s/calls"\n' "$tool" "$TMP" > "$TMP/bin/$tool"
  chmod +x "$TMP/bin/$tool"
done
dry_out="$(PATH="$TMP/bin:$PATH" "$L81" run shiftmule/playbooks/fleet-sync.yml \
            --var QUASI_HOST=target.invalid --var QUASI_USER=nobody 2>&1)"; dry_rc=$?
if [[ "$dry_rc" -eq 0 && "$dry_out" == *"DRY RUN"* ]]; then pass "run without --apply is a dry run"; else fail "run without --apply is a dry run (rc=$dry_rc)"; fi
if [[ ! -e "$TMP/calls" ]]; then pass "dry run executed neither ssh nor rsync"; else fail "dry run executed neither ssh nor rsync"; fi
if [[ "$dry_out" == *"--delete"* ]]; then pass "dry run shows the --delete it would use"; else fail "dry run shows the --delete it would use"; fi

if [[ "$FAIL" -eq 0 ]]; then echo "shiftmule-smoke: ok"; exit 0; fi
echo "shiftmule-smoke: $FAIL failure(s)"; exit 1
