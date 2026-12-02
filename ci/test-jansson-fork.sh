#!/bin/bash
# Shape checks for the jansson fork recipe: a static library (lib/libjansson.a, include/, lib/pkgconfig/jansson.pc only),
# static against the pinned musl, MIT with its text. Built without src/dtoa.c, the one file under
# another licence (LICENSE, "Exceptions"). Every rule ci/test-fork-workflows.sh applies to the other
# recipes applies here.
# Offline: no network, no build.
#
# usage: ci/test-jansson-fork.sh

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DISTRO=$(cd "$here/.." && pwd)
fails=0
ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

# Measured on 2026-12-02 from github.com/akheron/jansson at its tag v2.15.1 (an annotated tag;
# the pin is the commit it points at).
VERSION=2.15.1
UPSTREAM=github.com/akheron/jansson@dbb5fb3636e155fccfce4cd215de752779bd6971

# --- the same criterion as ci/test-fork-workflows.sh, through its own check() ---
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
check jansson jansson "$VERSION" "$UPSTREAM"

yml=$here/forks/zlib-sond.yml
yml=$here/forks/jansson-sond.yml
field() { # <key> of the build step's with: block
	[ -f "$yml" ] || return 0
	python3 - "$yml" "$1" <<'PY'
import sys
lines = open(sys.argv[1]).read().split("\n")
try:
    i = next(n for n, l in enumerate(lines) if l.strip() == "- id: build")
    i = next(n for n in range(i, len(lines)) if lines[n].strip() == "with:")
except StopIteration:
    sys.exit(0)
indent = len(lines[i + 1]) - len(lines[i + 1].lstrip())
for n in range(i + 1, len(lines)):
    stripped = lines[n].strip()
    if not stripped:
        continue
    ind = len(lines[n]) - len(lines[n].lstrip())
    if ind < indent:
        break
    if ind == indent and stripped.startswith(sys.argv[2] + ":"):
        sys.stdout.write(stripped.split(": ", 1)[1].strip())
        break
PY
}

if [ -f "$yml" ]; then
	l=$(field license)
	[ "$l" = "MIT" ] && ok "license MIT" || bad "license MIT (found: $l)"
	for opt in -DJANSSON_BUILD_SHARED_LIBS=OFF -DUSE_DTOA=OFF -DJANSSON_BUILD_DOCS=OFF -DJANSSON_EXAMPLES=OFF -DJANSSON_WITHOUT_TESTS=ON; do
		grep -qF -- "$opt" "$yml" && ok "cmake $opt" || bad "cmake $opt"
	done
	for f in lib/libjansson.a include/jansson.h include/jansson_config.h lib/pkgconfig/jansson.pc; do
		grep -qE "install -D -m 0644 \S+ \"\\\$SOND_PAYLOAD/$f\"" "$yml" && ok "ships $f" || bad "ships $f"
	done
	n=$(grep -c 'SOND_PAYLOAD' "$yml" || true)
	[ "$n" = 4 ] && ok "ships nothing else (no shared object, no cmake files)" || bad "ships nothing else ($n payload writes)"
	grep -qxE "\s+LICENSE" "$yml" && ok "ships the upstream LICENSE" || bad "ships the upstream LICENSE in license-files"
	! grep -qE '\b(curl|wget)\b' "$yml" && ok "the build downloads nothing" || bad "the build downloads nothing"
	missing=$(python3 - "$DISTRO" "$yml" "$l" <<'PY2'
import sys
sys.path.insert(0, sys.argv[1])
from sondpkg import rules
yml, licence = sys.argv[2:]
dests, inside = set(), False
for line in open(yml).read().split("\n"):
    s = line.strip()
    if s == "license-files: |":
        inside = True
        continue
    if inside:
        if not s or (s.endswith(":") or ": " in s) and "=" not in s:
            break
        src, _, dest = s.partition("=")
        dests.add(dest or "share/licenses/jansson/%s" % src.rsplit("/", 1)[-1])
need = [r for r, _ in rules.required_licence_files("jansson", "static", licence)]
print(" ".join(r for r in need if r not in dests))
PY2
)
	[ -z "$missing" ] && ok "ships every licence text sondpkg requires for $l" \
		|| bad "ships every licence text sondpkg requires (missing: $missing)"
else
	bad "jansson-sond.yml: present"
fi

if [ "$fails" -eq 0 ]; then
	printf 'test-jansson-fork: OK\n'
else
	printf 'test-jansson-fork: FAIL (%d)\n' "$fails"
	exit 1
fi
