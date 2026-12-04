#!/bin/bash
# Shape checks for the sond-ntp recipe: an NTP client written in Sond (fredyk/sond-ntp), compiled
# freestanding by the Sond compiler at a pinned commit, its own tests run before the binary is
# installed at bin/sond-ntp. Every rule ci/test-fork-workflows.sh applies to the other recipes
# applies here. Offline: no network, no build.
#
# usage: ci/test-sond-ntp-recipe.sh

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DISTRO=$(cd "$here/.." && pwd)
fails=0
ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

VERSION=0.1.0
UPSTREAM=github.com/fredyk/sond-ntp@5ba2cd9af08332a3c7957666d0fc99e13aab6bc8
SOND_COMMIT=66e9b902ccb23e399d39380d5b30434406518307

base_log=$(mktemp)
exit() {
	[ "${_sourcing:-}" = 1 ] || builtin exit "${1:-0}"
}
_sourcing=1
# shellcheck source=/dev/null
source "$here/test-fork-workflows.sh" >"$base_log" 2>&1 || true
unset _sourcing
if grep -q '^FAIL' "$base_log"; then
	bad "ci/test-fork-workflows.sh FAILs on the base recipes (see $base_log)"
fi
check sond-ntp sond-ntp "$VERSION" "$UPSTREAM" marked

yml=$here/forks/sond-ntp-sond.yml
if [ -f "$yml" ]; then
	grep -qE '^ +license: Apache-2.0$' "$yml" && ok "license Apache-2.0" || bad "license Apache-2.0"
	grep -qE '^ +linkage: .*no libc' "$yml" && ok "linkage says it links no libc" || bad "linkage says it links no libc"
	missing=$(python3 - "$DISTRO" "$yml" <<'PY2'
import sys
sys.path.insert(0, sys.argv[1])
from sondpkg import rules
dests, inside = set(), False
for line in open(sys.argv[2]).read().split("\n"):
    s = line.strip()
    if s == "license-files: |":
        inside = True
        continue
    if inside:
        if not s or "=" not in s:
            break
        dests.add(s.partition("=")[2])
need = [r for r, _ in rules.required_licence_files("sond-ntp", "static", "Apache-2.0")]
print(" ".join(r for r in need if r not in dests))
PY2
)
	[ -z "$missing" ] && ok "ships every licence text sondpkg requires for Apache-2.0" \
		|| bad "ships every licence text sondpkg requires (missing: $missing)"
	grep -qF "$SOND_COMMIT" "$yml" && ok "builds the compiler at the pinned commit $SOND_COMMIT" \
		|| bad "builds the compiler at the pinned commit $SOND_COMMIT"
	grep -qF "github.com/fredyk/sond" "$yml" && ok "takes the compiler from fredyk/sond" || bad "takes the compiler from fredyk/sond"
	grep -qE 'sond test sond-ntp_test\.snd' "$yml" && ok "runs the package's own tests before installing" \
		|| bad "runs the package's own tests before installing"
	grep -qE 'sondc sond-ntp\.snd --freestanding' "$yml" && ok "compiles freestanding (no libc, static)" \
		|| bad "compiles freestanding (no libc, static)"
	grep -qE 'install (-D )?-m 0755 \S+ "\$SOND_PAYLOAD/bin/sond-ntp"' "$yml" && ok "installs it 0755 at \$SOND_PAYLOAD/bin/sond-ntp" \
		|| bad "installs it 0755 at \$SOND_PAYLOAD/bin/sond-ntp"
	grep -qF "source-bundle:" "$yml" && bad "Apache-2.0 is not copyleft: no source lane" || ok "Apache-2.0 is not copyleft: no source lane"
	rc=0
	python3 "$DISTRO/sondpkg/bin/sondpkg" needs-source Apache-2.0 >/dev/null || rc=$?
	[ "$rc" = 1 ] && ok "sondpkg needs-source Apache-2.0 is 1" || bad "sondpkg needs-source Apache-2.0 is 1 (rc=$rc)"
else
	bad "sond-ntp-sond.yml: present"
fi

if [ "$fails" -eq 0 ]; then
	printf 'test-sond-ntp-recipe: OK\n'
else
	printf 'test-sond-ntp-recipe: FAIL (%d)\n' "$fails"
	exit 1
fi
