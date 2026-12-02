#!/bin/bash
# Shape checks for the nftables fork recipe: the nft command alone, static against the pinned musl
# with libmnl and libnftnl built in-job from pinned tarballs. dockerd 29.10.1 built static runs
# its nftables firewall backend by exec'ing nft from PATH (moby docker-v29.10.1
# daemon/libnetwork/internal/nftables/nft_exec_linux.go:1,23-30, build tag !cgo || static_build),
# so bin/nft is the whole payload. Offline: no network, no build.
#
# usage: ci/test-nftables-fork.sh

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DISTRO=$(cd "$here/.." && pwd)
fails=0
ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

rbx=$here/rbx-nftables.sh
[ -f "$rbx" ] && sh -n "$rbx" 2>/dev/null \
	&& ok "ci/rbx-nftables.sh is a POSIX wrapper the gate can run" \
	|| bad "ci/rbx-nftables.sh is a POSIX wrapper the gate can run"

# Measured on 2026-11-26 from git.netfilter.org (git ls-remote --tags).
# -sond1: the same source rebuilt with JSON output (nft -j); the registry refuses a second object
# under 1.1.7.
VERSION=1.1.7-sond1
UPSTREAM=git.netfilter.org/nftables@8c2f60661c9e8e85869f82db25961b45a8d07554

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
check libmnl libmnl 1.0.5 git.netfilter.org/libmnl@493aacf2ec9cc61a5b30d77cd55ec248f033bc74 copyleft
check libnftnl libnftnl 1.3.2 git.netfilter.org/libnftnl@3d7184970506df2c09868dc6ef3c21aba383db63 copyleft
check nftables nftables "$VERSION" "$UPSTREAM" copyleft

yml=$here/forks/nftables-sond.yml
if [ -f "$yml" ]; then
	grep -qE 'license: GPL-2.0-only AND GPL-2.0-or-later$' "$yml" \
		&& ok "license is nftables' own" || bad "license is nftables' own"
	# The binary links both, so they are packages it depends on: the builder ships their sources and
	# licence texts. A tarball the build downloaded would not be in the source package.
	for dep in 'libmnl 1.0.5' 'libnftnl 1.3.2' 'jansson 2.15.1'; do
		grep -qE "^\s+$dep$" "$yml" && ok "depends on $dep" || bad "depends on $dep"
	done
	! grep -qE '\b(curl|wget)\b' "$yml" && ok "the build downloads nothing" || bad "the build downloads nothing"
	# libmnl/libnftnl and nftables include linux/types.h, linux/netlink.h and the netfilter UAPI
	# headers: the pinned kernel headers, not the runner's.
	grep -qE '^\s+linux-headers 6\.12\.77$' "$yml" && ok "depends on linux-headers 6.12.77" \
		|| bad "depends on linux-headers 6.12.77"
	for opt in --disable-shared --enable-static --with-mini-gmp --without-cli --without-xtables --with-json; do
		grep -qF -- "$opt" "$yml" && ok "configure $opt" || bad "configure $opt"
	done
	grep -qF -- '--without-json' "$yml" && bad "nft is built with JSON output" || ok "nft is built with JSON output"
	grep -qF 'LDFLAGS="$SOND_LDFLAGS -static"' "$yml" && ok "configure links its probes static" \
		|| bad "configure links its probes static"
	grep -qF -- '-all-static' "$yml" && ok "nft is linked fully static" || bad "nft is linked fully static"
	grep -qE 'install -D -m 0755 src/nft "\$SOND_PAYLOAD/bin/nft"' "$yml" && ok "ships bin/nft" || bad "ships bin/nft"
	n=$(grep -c 'SOND_PAYLOAD' "$yml" || true)
	[ "$n" = 1 ] && ok "ships nothing else" || bad "ships nothing else ($n payload writes)"
	grep -qF 'source-bundle:' "$yml" && ok "publishes its corresponding source" || bad "publishes its corresponding source"
	rc=0
	python3 "$DISTRO/sondpkg/bin/sondpkg" needs-source "GPL-2.0-only AND GPL-2.0-or-later" >/dev/null || rc=$?
	[ "$rc" = 0 ] && ok "sondpkg needs-source is 0" || bad "sondpkg needs-source is 0 (rc=$rc)"
else
	bad "nftables-sond.yml: present"
fi

if [ "$fails" -eq 0 ]; then
	printf 'test-nftables-fork: OK\n'
else
	printf 'test-nftables-fork: FAIL (%d)\n' "$fails"
	exit 1
fi
