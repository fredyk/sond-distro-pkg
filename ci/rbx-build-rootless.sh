#!/bin/sh
# Real compile proof of the rootlesskit and shadow recipes: each one's own build: block, with the environment the builder sets. POSIX: the Roubaix
# gate runs it with sh.
# usage: sh ./ci/rbx-build-rootless.sh
set -e
cd "$(dirname "$0")/.."
DISTRO=$(pwd)
apt-get update -qq
apt-get install -y -qq musl-tools gcc make file binutils git ca-certificates python3 \
	autoconf automake libtool pkg-config bison flex m4 autopoint gettext curl >/dev/null
# The GitHub runner has no musl loader: a program linked dynamically must fail here as it does there.
rm -f /lib/ld-musl-x86_64.so.1
work=$(mktemp -d)
sys="$work/sysroot"
python3 "$DISTRO/sondpkg/bin/sondpkg" fetch linux-headers 6.12.77 \
	--url https://dist.sond.dev \
	--log-key 072f2d42e0c81e0d075a50585e63bfbe74f2f8d65a0d6db2c1185f432d5a44e8 \
	--into "$sys"
export SOND_CC=musl-gcc SOND_CFLAGS="-Os -pipe -isystem $sys/include" SOND_LDFLAGS="-L$sys/lib"
export PKG_CONFIG_LIBDIR="$sys/lib/pkgconfig" PKG_CONFIG_SYSROOT_DIR="$sys"
cat >"$work/block.py" <<'PY'
import sys
lines = open(sys.argv[1]).read().split("\n")
i = next(n for n, l in enumerate(lines) if l.strip() == "- id: build")
i = next(n for n in range(i, len(lines)) if lines[n].strip() == "with:")
indent = len(lines[i + 1]) - len(lines[i + 1].lstrip())
n = i + 1
out, mode = [], None
while n < len(lines):
    s = lines[n].strip()
    ind = len(lines[n]) - len(lines[n].lstrip())
    if not s:
        if mode == "block":
            out.append("")
        n += 1
        continue
    if ind < indent:
        break
    if mode is None:
        if s == "build: |":
            mode, out = "block", []
    else:
        out.append(lines[n][indent + 2:])
    n += 1
if mode != "block":
    sys.exit("build: | not found")
open(sys.argv[2], "w").write("\n".join(out).rstrip("\n") + "\n")
PY
build() { # <name>
	python3 "$work/block.py" "$DISTRO/ci/forks/$1-sond.yml" "$work/$1.sh"
	pin=$(sed -n "s/^ *upstream: .*@//p" "$DISTRO/ci/forks/$1-sond.yml")
	git init -q "$work/$1"
	git -C "$work/$1" fetch -q --depth 1 "https://github.com/fredyk/$1-sond" "$pin"
	git -C "$work/$1" checkout -q FETCH_HEAD
	export SOND_PAYLOAD="$work/payload-$1"
	mkdir -p "$SOND_PAYLOAD"
	(cd "$work/$1" && bash -euo pipefail "$work/$1.sh") || { echo "FAIL $1: build"; exit 1; }
	(cd "$SOND_PAYLOAD" && find . -type f | sort)
}
curl -fsSL https://go.dev/dl/go1.26.9.linux-amd64.tar.gz | tar -xz -C /usr/local
export PATH="/usr/local/go/bin:$PATH"
build rootlesskit
"$SOND_PAYLOAD/bin/rootlesskit" --version | grep -qF 3.3.0 || { echo "FAIL rootlesskit does not run"; exit 1; }
build shadow
for b in newuidmap newgidmap; do
	file "$SOND_PAYLOAD/bin/$b" | grep -q 'statically linked' || { echo "FAIL $b is not static"; exit 1; }
done
# What they are for: an unprivileged user maps its subordinate range into its user namespace.
# The run's own docker: this container may not create user namespaces.
tar -C "$SOND_PAYLOAD/bin" -cf - newuidmap newgidmap | docker run --rm -i --privileged debian:trixie sh -c '
tar -C /tmp -xf - && install -m 4755 /tmp/newuidmap /tmp/newgidmap /usr/local/bin/
useradd -u 1001 -m mapper
echo mapper:10000:20000 | tee /etc/subuid >/etc/subgid
as() { setpriv --reuid 1001 --regid 1001 --clear-groups "$@"; }
as unshare -U sleep 30 & sleep 2
pid=$(pgrep -x sleep -u 1001 || ls -d /proc/[0-9]* | while read -r p; do [ "$(cat $p/comm 2>/dev/null)" = sleep ] && [ "$(stat -c %u $p)" != 0 ] && echo ${p#/proc/}; done | head -1)
[ -n "$pid" ] || { echo "FAIL no user namespace"; exit 1; }
as newuidmap $pid 0 0 1 2>/dev/null && { echo "FAIL newuidmap maps root"; exit 1; }
as newuidmap $pid 0 1001 1 1 10000 20000 || { echo "FAIL newuidmap"; exit 1; }
as newgidmap $pid 0 1001 1 1 10000 20000 || { echo "FAIL newgidmap"; exit 1; }
cat /proc/$pid/uid_map
[ "$(wc -l </proc/$pid/uid_map)" = 2 ] || { echo "FAIL the range is not mapped"; exit 1; }
' || { echo "FAIL the mapping proof"; exit 1; }
echo "rbx-build-rootless: OK"
