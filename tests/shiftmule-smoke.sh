#!/usr/bin/env bash
# tests/shiftmule-smoke.sh — smoke test for the ShiftMule playbooks in this repo.
#
# The runner itself (https://github.com/jimmershere/shiftmule) has its own test
# suite. What poplab owns, and this checks:
#   1. every playbook in shiftmule/playbooks/ lints;
#   2. a run without --apply is a dry run that never executes ssh or rsync.
# Runs offline. Skipped (not failed) on a machine where ShiftMule is not installed.
set -uo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
FAIL=0
export NO_COLOR=1

pass() { printf '  ok   %s\n' "$1"; return 0; }
fail() { printf '  FAIL %s\n' "$1"; FAIL=$((FAIL+1)); return 0; }

MULE="$(command -v shiftmule || true)"
if [[ -z "$MULE" && -x "$HOME/.local/bin/shiftmule" ]]; then MULE="$HOME/.local/bin/shiftmule"; fi
if [[ -z "$MULE" ]]; then
  printf '  skip playbook checks: ShiftMule is not installed here\n'
  echo "shiftmule-smoke: ok"; exit 0
fi

TMP="$(mktemp -d -t shiftmule-smoke.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

# -- 1. every playbook lints ---------------------------------------------------
for playbook in shiftmule/playbooks/*.yml; do
  if "$MULE" lint "$playbook" >/dev/null 2>&1; then pass "lint $playbook"; else fail "lint $playbook"; fi
done

# -- 2. dry run is the default, and it opens no socket -------------------------
mkdir -p "$TMP/bin"
for tool in ssh rsync; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >> "%s/calls"\n' "$tool" "$TMP" > "$TMP/bin/$tool"
  chmod +x "$TMP/bin/$tool"
done
dry_out="$(PATH="$TMP/bin:$PATH" "$MULE" run shiftmule/playbooks/fleet-sync.yml \
            --var QUASI_HOST=target.invalid --var QUASI_USER=nobody 2>&1)"; dry_rc=$?
if [[ "$dry_rc" -eq 0 && "$dry_out" == *"DRY RUN"* ]]; then pass "run without --apply is a dry run"; else fail "run without --apply is a dry run (rc=$dry_rc)"; fi
if [[ ! -e "$TMP/calls" ]]; then pass "dry run executed neither ssh nor rsync"; else fail "dry run executed neither ssh nor rsync"; fi
if [[ "$dry_out" == *"--delete"* ]]; then pass "dry run shows the --delete it would use"; else fail "dry run shows the --delete it would use"; fi

if [[ "$FAIL" -eq 0 ]]; then echo "shiftmule-smoke: ok"; exit 0; fi
echo "shiftmule-smoke: $FAIL failure(s)"; exit 1
