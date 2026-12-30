#!/usr/bin/env bash
set -Eeuo pipefail

# Resolve and download upstream Linux kernel sources from kernel.org.
#
# Usage:
#   scripts/fetch-kernel.sh resolve <lts-6.18|mainline> [requested_tag]
#   scripts/fetch-kernel.sh download <target_tag> <tarball_url> <dest_dir>

die() { echo "ERROR: $*" >&2; exit 1; }

resolve_version() {
  local track="${1:-}"
  local requested="${2:-}"
  [ -n "$track" ] || die "usage: $0 resolve <lts-6.18|mainline> [requested_tag]"

  python3 - "$track" "$requested" <<'PY'
import json
import re
import subprocess
import sys
import urllib.request

track = sys.argv[1]
requested = sys.argv[2].strip()

RELEASES_URL = "https://www.kernel.org/releases.json"
STABLE_GIT = "https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git"


def parse_ver(v: str):
    parts = [int(p) for p in v.split(".")]
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts[:3])


def default_tarball_url(ver: str) -> str:
    major = ver.split(".")[0]
    return f"https://cdn.kernel.org/pub/linux/kernel/v{major}.x/linux-{ver}.tar.xz"


def fetch_releases():
    req = urllib.request.Request(
        RELEASES_URL, headers={"User-Agent": "linux-ufi-ci/1.0"}
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8")).get("releases", [])


def fallback_git_tags(pattern_args, regex):
    cmd = ["git", "ls-remote", "--tags", STABLE_GIT, *pattern_args]
    out = subprocess.check_output(cmd, text=True, timeout=60)
    versions = []
    for line in out.splitlines():
        if line.endswith("^{}"):
            continue
        ref = line.split("\t", 1)[-1]
        if not ref.startswith("refs/tags/v"):
            continue
        ver = ref[len("refs/tags/v"):]
        if re.fullmatch(regex, ver):
            versions.append(ver)
    return versions


if track not in ("lts-6.18", "mainline"):
    sys.exit(f"ERROR: unsupported track: {track} (expected lts-6.18 or mainline)")

releases = []
try:
    releases = fetch_releases()
except Exception as exc:
    print(f"WARN: failed to fetch {RELEASES_URL}: {exc}", file=sys.stderr)

source_by_ver = {
    r.get("version"): r.get("source")
    for r in releases
    if isinstance(r, dict) and r.get("version") and r.get("source")
}

if requested:
    ver = requested[1:] if requested.startswith("v") else requested
    if track == "lts-6.18":
        if not re.fullmatch(r"6\.18(\.[0-9]+)?", ver):
            sys.exit(f"ERROR: requested tag '{requested}' is not a valid 6.18.y release")
    else:
        if not re.fullmatch(r"[0-9]+\.[0-9]+(\.[0-9]+)?", ver):
            sys.exit(
                f"ERROR: requested tag '{requested}' is not a valid final release (RC tags are excluded)"
            )
    chosen = ver
else:
    candidates = []
    if track == "lts-6.18":
        for r in releases:
            v = r.get("version", "")
            if re.fullmatch(r"6\.18(\.[0-9]+)?", v):
                candidates.append(v)
        if not candidates:
            candidates = fallback_git_tags(
                ["refs/tags/v6.18", "refs/tags/v6.18.*"], r"6\.18(\.[0-9]+)?"
            )
    else:
        # Track the newest final upstream release (excluding -rc):
        # covers mainline final (e.g. 7.4) as well as newest stable point release
        # (e.g. 7.4.1 once mainline advances to 7.5-rc1).
        for r in releases:
            moniker = r.get("moniker", "")
            v = r.get("version", "")
            if moniker in ("mainline", "stable") and re.fullmatch(
                r"[0-9]+\.[0-9]+(\.[0-9]+)?", v
            ):
                candidates.append(v)
        if not candidates:
            candidates = fallback_git_tags(
                ["refs/tags/v6.*", "refs/tags/v7.*", "refs/tags/v8.*"],
                r"[0-9]+\.[0-9]+(\.[0-9]+)?",
            )

    if not candidates:
        sys.exit(f"ERROR: could not resolve any upstream version for track '{track}'")

    chosen = max(set(candidates), key=parse_ver)

ver_parts = chosen.split(".")
ver_name = f"{chosen}.0" if len(ver_parts) == 2 else chosen
target_tag = f"v{chosen}"
tarball_url = source_by_ver.get(chosen) or default_tarball_url(chosen)

print(f"target_tag={target_tag}")
print(f"upstream_version={chosen}")
print(f"ver_name={ver_name}")
print(f"tarball_url={tarball_url}")
PY
}

download_source() {
  local target_tag="${1:-}"
  local tarball_url="${2:-}"
  local dest_dir="${3:-}"
  [ -n "$target_tag" ] && [ -n "$tarball_url" ] && [ -n "$dest_dir" ] ||
    die "usage: $0 download <target_tag> <tarball_url> <dest_dir>"

  rm -rf "$dest_dir"
  mkdir -p "$dest_dir"

  local tmp_tar
  tmp_tar="$(mktemp /tmp/linux-src-XXXXXX.tar.xz)"
  trap 'rm -f "${tmp_tar:-}"' RETURN

  echo ">>> Downloading kernel source $target_tag from $tarball_url"
  if curl -fsSL --retry 3 --retry-delay 5 -o "$tmp_tar" "$tarball_url"; then
    echo ">>> Extracting tarball into $dest_dir"
    tar -xJf "$tmp_tar" --strip-components=1 -C "$dest_dir"
  else
    echo "WARN: tarball download failed, falling back to shallow git clone of $target_tag" >&2
    rm -rf "$dest_dir"
    git clone --depth 1 --branch "$target_tag" \
      https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$dest_dir"
  fi

  [ -f "$dest_dir/Makefile" ] || die "downloaded kernel source missing Makefile in $dest_dir"
  echo ">>> Kernel source ready in $dest_dir"
}

cmd="${1:-}"
shift || true

case "$cmd" in
  resolve)
    resolve_version "$@"
    ;;
  download)
    download_source "$@"
    ;;
  *)
    die "unknown command: '$cmd' (expected 'resolve' or 'download')"
    ;;
esac
