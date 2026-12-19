#!/bin/bash
#
# build.sh - Build okular with the okular-21.12.3-fixes patches applied.
#
# This script:
#   1. Downloads the pristine okular 21.12.3 sources (only if they are not
#      already present in the source directory).
#   2. Applies every patch from patches/ (idempotent: already-applied patches
#      are skipped, and each patch can be reverted independently with
#      `patch -p1 -R < patchfile` without affecting the others).
#   3. Builds okular from the patched source using dpkg-buildpackage.
#   4. Places all generated artifacts in the build/ subdirectory.
#
# The generated binary packages keep the exact same names and versions as the
# original Kubuntu 22.04 packages (okular 4:21.12.3-0ubuntu1), so they can be
# swapped in/out without problems.
#
# The sources are only needed while building, they can be removed again at
# any time with "./build.sh --clean" - they are downloaded again on the next
# build.
#
# Prerequisites (run once, needs root/network):
#   sudo apt-get update
#   sudo apt-get build-dep okular        # build dependencies
#   sudo apt-get install dpkg-dev debhelper fakeroot
#   # the deb-src entries are needed to download the sources:
#   sudo apt-get install apt-src
#
# Usage:
#   cd okular-21.12.3-fixes
#   ./build.sh            # download (if needed), patch and build
#   ./build.sh --clean    # remove the downloaded sources and the build tree
#                         # (the .deb packages in build/ are kept)
#   ./build.sh --help     # more options
#
# The resulting .deb files appear in the build/ subfolder.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="${SCRIPT_DIR}/okular-21.12.3"
PATCH_DIR="${SCRIPT_DIR}/patches"
BUILD_DIR="${SCRIPT_DIR}/build"
UPSTREAM_PACKAGE="okular"

# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------
DO_CLEAN=0
for arg in "$@"; do
    case "${arg}" in
        --clean)
            DO_CLEAN=1
            ;;
        -h | --help)
            awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } /^[[:space:]]*$/ { next } { exit }' "${BASH_SOURCE[0]}"
            exit 0
            ;;
        *)
            echo "ERROR: unknown option '${arg}' (try --help)"
            exit 1
            ;;
    esac
done

echo "== okular-21.12.3-fixes build script =="
echo "Source dir : ${SOURCE_DIR}"
echo "Patch dir  : ${PATCH_DIR}"
echo "Build dir  : ${BUILD_DIR}"

# ---------------------------------------------------------------------------
# --clean: remove the downloaded sources and the auxiliary build artifacts
# ---------------------------------------------------------------------------
if [ "${DO_CLEAN}" -eq 1 ]; then
    echo "Removing the downloaded sources (including the build tree)..."
    rm -rf "${SOURCE_DIR}"
    echo "Removing the auxiliary build artifacts (keeping the .deb packages)..."
    rm -f "${BUILD_DIR}"/*.ddeb "${BUILD_DIR}"/*.buildinfo "${BUILD_DIR}"/*.changes
    echo "Done. The sources will be downloaded again on the next build."
    echo "The packages in ${BUILD_DIR} have been kept:"
    ls -1 "${BUILD_DIR}"/*.deb 2>/dev/null || true
    exit 0
fi

# ---------------------------------------------------------------------------
# 1. Get the sources
# ---------------------------------------------------------------------------
download_source() {
    if ! grep -rqs "^deb-src " /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
        echo "ERROR: no 'deb-src' entries found in the apt configuration."
        echo "       Install them (e.g. 'sudo apt-get install apt-src') and try again."
        exit 1
    fi

    echo "Downloading the ${UPSTREAM_PACKAGE} sources..."
    local tmpdir
    tmpdir="$(mktemp -d)"
    ( cd "${tmpdir}" && apt-get source "${UPSTREAM_PACKAGE}" )
    rm -rf "${SOURCE_DIR}"
    mv "${tmpdir}/${UPSTREAM_PACKAGE}-"* "${SOURCE_DIR}"
    rm -rf "${tmpdir}"
    echo "Sources unpacked in ${SOURCE_DIR}"
}

if [ ! -d "${SOURCE_DIR}" ]; then
    download_source
else
    echo "Sources already present in ${SOURCE_DIR}."
fi

# ---------------------------------------------------------------------------
# Prepare output directory
# ---------------------------------------------------------------------------
mkdir -p "${BUILD_DIR}"

# ---------------------------------------------------------------------------
# 2. Apply patches (each patch independently applicable / revertible)
# ---------------------------------------------------------------------------
# A patch cannot always be checked on its own against the fully patched tree:
# a later patch may add lines right next to it. Determine which patches are
# already applied by reverting them in reverse order on a temporary copy of
# the files they touch. This keeps the script idempotent even for such
# overlapping patches.
mapfile -t PATCH_FILES < <(find "${PATCH_DIR}" -maxdepth 1 -name '*.patch' -type f | sort)
declare -A APPLIED_PATCHES=()
if [ ${#PATCH_FILES[@]} -gt 0 ]; then
    CHECK_DIR="$(mktemp -d)"
    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        if [ -f "${SOURCE_DIR}/${file}" ]; then
            mkdir -p "${CHECK_DIR}/$(dirname "${file}")"
            cp -p "${SOURCE_DIR}/${file}" "${CHECK_DIR}/${file}"
        fi
    done < <(sed -n 's|^+++ b/||p' "${PATCH_FILES[@]}" | sort -u)

    for ((index = ${#PATCH_FILES[@]} - 1; index >= 0; index--)); do
        patchfile="${PATCH_FILES[index]}"
        if patch -p1 --reverse --dry-run --directory="${CHECK_DIR}" < "${patchfile}" >/dev/null 2>&1; then
            patch -p1 --reverse --directory="${CHECK_DIR}" < "${patchfile}" >/dev/null 2>&1 || true
            APPLIED_PATCHES["$(basename "${patchfile}")"]=1
        fi
    done
    rm -rf "${CHECK_DIR}"
fi

apply_patch() {
    local patchfile="$1"
    local name
    name="$(basename "${patchfile}")"

    if [ "${APPLIED_PATCHES[$name]:-0}" = 1 ]; then
        echo "[skip] ${name} (already applied)"
        return 0
    fi

    echo "[apply] ${name}"
    # Forward dry-run to confirm it applies cleanly before really applying.
    patch -p1 --dry-run --directory="${SOURCE_DIR}" < "${patchfile}" >/dev/null 2>&1
    patch -p1 --directory="${SOURCE_DIR}" < "${patchfile}"
}

for patchfile in "${PATCH_FILES[@]}"; do
    apply_patch "${patchfile}"
done

echo "All patches applied."

# ---------------------------------------------------------------------------
# 3. Build
# ---------------------------------------------------------------------------
# Use the system cmake (/usr/bin/cmake). A broken ~/.local/bin/cmake shim can
# shadow it, so make sure /usr/bin takes priority.
export PATH="/usr/bin:/usr/sbin:$PATH"

cd "${SOURCE_DIR}"

echo "Building binary packages (this may take a while)..."
dpkg-buildpackage -b -us -uc

# ---------------------------------------------------------------------------
# 4. Move generated artifacts into build/
# ---------------------------------------------------------------------------
echo "Moving build artifacts to ${BUILD_DIR}..."
# dpkg-buildpackage writes *.deb, *.ddeb, *.buildinfo and *.changes into the
# parent directory of the source tree (i.e. ${SCRIPT_DIR}). Collect them.
shopt -s nullglob
moved=0
for artifact in "${SCRIPT_DIR}"/*.deb "${SCRIPT_DIR}"/*.ddeb "${SCRIPT_DIR}"/*.buildinfo "${SCRIPT_DIR}"/*.changes; do
    [ -e "${artifact}" ] || continue
    mv -f "${artifact}" "${BUILD_DIR}/"
    moved=$((moved + 1))
done
shopt -u nullglob

echo "Done. ${moved} artifact(s) moved to the build folder (${BUILD_DIR}):"
ls -1 "${BUILD_DIR}"/*.deb 2>/dev/null || true
echo
echo "Note: './build.sh --clean' removes the downloaded sources and the"
echo "      build artifacts; the sources are downloaded again when needed."
