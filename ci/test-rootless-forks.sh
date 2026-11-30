#!/bin/bash
# Shape checks for the rootlesskit and shadow fork recipes: what a rootless container daemon needs
# besides itself. Offline: no network, no build.
#
# usage: ci/test-rootless-forks.sh

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DISTRO=$(cd "$here/.." && pwd)
fails=0
ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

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
check rootlesskit rootlesskit 3.3.0 github.com/rootless-containers/rootlesskit@888c3189e9cdf34dcdb19011e1c7c34eb94b5393
check shadow shadow 4.20.4 github.com/shadow-maint/shadow@759bb9668de015c6e18a51e0bb7c775ef2546e1d
rk=$here/forks/rootlesskit-sond.yml
if [ -f "$rk" ]; then
	grep -qF 'license: Apache-2.0' "$rk" && ok "rootlesskit: Apache-2.0" || bad "rootlesskit: Apache-2.0"
	grep -qE '^ +LICENSE=share/licenses/rootlesskit/COPYING$' "$rk" && ok "rootlesskit: the Apache text ships as COPYING" || bad "rootlesskit: the Apache text ships as COPYING"
	grep -qF 'CGO_ENABLED=0' "$rk" && ok "rootlesskit: no cgo" || bad "rootlesskit: no cgo"
	grep -qE 'go-version: 1\.26\.9$' "$rk" && ok "rootlesskit: the Go it is built with is pinned" || bad "rootlesskit: the Go it is built with is pinned"
	[ "$(grep -c 'go build' "$rk")" = 1 ] && ok "rootlesskit: one binary" || bad "rootlesskit: one binary"
fi
sh=$here/forks/shadow-sond.yml
if [ -f "$sh" ]; then
	grep -qF 'license: BSD-3-Clause' "$sh" && ok "shadow: BSD-3-Clause" || bad "shadow: BSD-3-Clause"
	[ "$(grep -oE 'SOND_PAYLOAD/bin/[a-z]+' "$sh" | sort -u | tr '\n' ' ')" = "SOND_PAYLOAD/bin/newgidmap SOND_PAYLOAD/bin/newuidmap " ] \
		&& ok "shadow: only newuidmap and newgidmap ship" || bad "shadow: only newuidmap and newgidmap ship"
	! grep -qE '[0-7]*[4-7]755|setcap' "$sh" && ok "shadow: no setuid bit in the payload" || bad "shadow: no setuid bit in the payload"
	grep -E 'apt-get install' "$sh" | grep -qw libltdl-dev && ok "shadow: the ltdl macros its configure.ac uses" || bad "shadow: the ltdl macros its configure.ac uses"
	grep -qF -- '-all-static' "$sh" && ok "shadow: fully static" || bad "shadow: fully static"
fi
if [ "$fails" -eq 0 ]; then
	printf 'test-nftables-fork: OK\n'
else
	printf 'test-nftables-fork: FAIL (%d)\n' "$fails"
	exit 1
fi
