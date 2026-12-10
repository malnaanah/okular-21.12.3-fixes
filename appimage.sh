#!/bin/bash
#
# appimage.sh - Build a self-contained AppImage from the patched okular
#               packages produced by build.sh.
#
# The script takes the .deb packages from build/, unpacks them into an
# AppDir, copies every shared library the binaries need (Qt5, KF5, poppler,
# ...) from the system, adds the Qt/KF5 plugins and the KIO protocol data,
# and finally packs the result with appimagetool.
#
# The AppImage is written to build/Okular-21.12.3-x86_64.AppImage.
#
# Prerequisites:
#   - build/okular_21.12.3-0ubuntu1_amd64.deb and
#     build/libokular5core9_21.12.3-0ubuntu1_amd64.deb (run ./build.sh first)
#   - network access the first time (appimagetool is downloaded once)
#   - dpkg-deb, file, ldd, curl (all part of a normal Ubuntu installation)
#
# Usage:
#   ./appimage.sh            # build the AppImage
#   ./appimage.sh --clean    # remove the AppDir and the downloaded tool
#
# The AppImage is built from the same source and patches as the .deb
# packages, so it contains all the okular-21.12.3-fixes changes.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/build"
TOOLS_DIR="${BUILD_DIR}/tools"
APPDIR="${BUILD_DIR}/Okular.AppDir"
APPIMAGETOOL="${TOOLS_DIR}/appimagetool-x86_64.AppImage"
OUTPUT="${BUILD_DIR}/Okular-21.12.3-x86_64.AppImage"

OKULAR_DEB="${BUILD_DIR}/okular_21.12.3-0ubuntu1_amd64.deb"
CORE_DEB="${BUILD_DIR}/libokular5core9_21.12.3-0ubuntu1_amd64.deb"

for arg in "$@"; do
    case "${arg}" in
        --clean)
            echo "Removing the AppDir and the downloaded appimagetool..."
            rm -rf "${APPDIR}"
            rm -f "${APPIMAGETOOL}"
            echo "Done. The AppImage in ${BUILD_DIR} has been kept."
            exit 0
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

echo "== okular-21.12.3-fixes AppImage builder =="
echo "AppDir : ${APPDIR}"
echo "Output : ${OUTPUT}"

# ---------------------------------------------------------------------------
# 0. Checks
# ---------------------------------------------------------------------------
if [ ! -f "${OKULAR_DEB}" ] || [ ! -f "${CORE_DEB}" ]; then
    echo "ERROR: the okular packages were not found in ${BUILD_DIR}."
    echo "       Run ./build.sh first (it produces the .deb packages)."
    exit 1
fi

mkdir -p "${TOOLS_DIR}"

# ---------------------------------------------------------------------------
# 1. Download appimagetool (once)
# ---------------------------------------------------------------------------
if [ ! -x "${APPIMAGETOOL}" ]; then
    echo "Downloading appimagetool..."
    curl -L --fail --retry 3 -o "${APPIMAGETOOL}.part" \
        "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
    mv -f "${APPIMAGETOOL}.part" "${APPIMAGETOOL}"
    chmod +x "${APPIMAGETOOL}"
fi

# ---------------------------------------------------------------------------
# 2. Unpack the packages into the AppDir
# ---------------------------------------------------------------------------
echo "Unpacking the packages..."
rm -rf "${APPDIR}"
mkdir -p "${APPDIR}"
dpkg-deb -x "${OKULAR_DEB}" "${APPDIR}"
dpkg-deb -x "${CORE_DEB}" "${APPDIR}"

# ---------------------------------------------------------------------------
# 3. Copy the Qt5 / KF5 plugins that okular uses at runtime
# ---------------------------------------------------------------------------
QT_PLUGIN_SRC="/usr/lib/x86_64-linux-gnu/qt5/plugins"
QT_PLUGIN_DST="${APPDIR}/usr/lib/qt5/plugins"

echo "Copying Qt/KF5 plugins..."
mkdir -p "${QT_PLUGIN_DST}"
for plugin_dir in \
    platforms platforminputcontexts platformthemes xcbglintegrations \
    imageformats iconengines styles accessibility generic printsupport \
    sqldrivers egldeviceintegrations; do
    if [ -d "${QT_PLUGIN_SRC}/${plugin_dir}" ]; then
        cp -a "${QT_PLUGIN_SRC}/${plugin_dir}" "${QT_PLUGIN_DST}/"
    fi
done
# KIO workers (used by the KDE file dialog) and the KParts plugin loader.
for plugin_dir in kf5 kio; do
    if [ -d "${QT_PLUGIN_SRC}/${plugin_dir}" ]; then
        cp -a "${QT_PLUGIN_SRC}/${plugin_dir}" "${QT_PLUGIN_DST}/"
    fi
done

# KIO protocol descriptions and service definitions.
for data_dir in kservices5 kxmlgui5/kio kxmlgui5/kioexec; do
    if [ -d "/usr/share/${data_dir}" ]; then
        mkdir -p "${APPDIR}/usr/share/$(dirname "${data_dir}")"
        cp -a "/usr/share/${data_dir}" "${APPDIR}/usr/share/$(dirname "${data_dir}")/"
    fi
done

# KIO slave helper (fallback when in-process slaves are not used).
if [ -d /usr/lib/x86_64-linux-gnu/libexec/kf5 ]; then
    mkdir -p "${APPDIR}/usr/lib/x86_64-linux-gnu/libexec/kf5"
    for helper in kioslave5 kiod5 kioexec; do
        if [ -x "/usr/lib/x86_64-linux-gnu/libexec/kf5/${helper}" ]; then
            cp -a "/usr/lib/x86_64-linux-gnu/libexec/kf5/${helper}" \
                "${APPDIR}/usr/lib/x86_64-linux-gnu/libexec/kf5/"
        fi
    done
fi

# ---------------------------------------------------------------------------
# 4. Bundle the shared libraries (recursively)
# ---------------------------------------------------------------------------
# Libraries that must always come from the host system: the C library, the
# graphics drivers, X11/Wayland, audio and other low-level system services.
# Bundling them would break the AppImage on other machines.
is_excluded_lib() {
    case "$1" in
        libc.so*|libm.so*|libmvec.so*|libdl.so*|libpthread.so*|librt.so*| \
        libresolv.so*|libutil.so*|libanl.so*|libnsl.so*|libthread_db.so*| \
        libBrokenLocale.so*|ld-linux*|libgcc_s.so*|libstdc++.so*| \
        libGL.so*|libGLX.so*|libGLdispatch.so*|libOpenGL.so*|libEGL.so*|libGLESv2.so*| \
        libdrm.so*|libgbm.so*| \
        libX11.so*|libXext.so*|libXau.so*|libXdmcp.so*|libXrender.so*| \
        libXfixes.so*|libXrandr.so*|libXcursor.so*|libXi.so*|libXinerama.so*| \
        libXcomposite.so*|libXdamage.so*|libXtst.so*| \
        libxcb.so*|libxcb-*.so*|libwayland-*.so*| \
        libasound.so*|libpulse.so*|libpulse-simple.so*| \
        libsystemd.so*|libudev.so*|libselinux.so*|libmount.so*|libblkid.so*| \
        libnss_*.so*|libnspr4.so*|libdbus-1.so*)
            return 0
            ;;
    esac
    return 1
}

copy_libs_once() {
    local copied=0
    local elf lib base
    while IFS= read -r -d '' elf; do
        file -b "${elf}" 2>/dev/null | grep -q "ELF" || continue
        while IFS= read -r lib; do
            [ -n "${lib}" ] || continue
            base="$(basename "${lib}")"
            is_excluded_lib "${base}" && continue
            # Libraries shipped by the okular packages themselves stay where
            # the packages put them (they are the patched versions).
            [ -e "${APPDIR}/usr/lib/x86_64-linux-gnu/${base}" ] && continue
            if [ ! -e "${APPDIR}/usr/lib/${base}" ]; then
                cp -L "${lib}" "${APPDIR}/usr/lib/${base}"
                copied=$((copied + 1))
            fi
        done < <(ldd "${elf}" 2>/dev/null | awk '/=> \// { print $3 } /^[[:space:]]*\// { print $1 }')
    done < <(find "${APPDIR}" -type f \( -name "*.so" -o -name "*.so.*" -o -perm -u+x \) -print0)
    echo "${copied}"
}

echo "Bundling shared libraries..."
mkdir -p "${APPDIR}/usr/lib"
pass=0
while :; do
    pass=$((pass + 1))
    copied="$(copy_libs_once)"
    echo "  pass ${pass}: ${copied} libraries copied"
    [ "${copied}" -eq 0 ] && break
    [ "${pass}" -ge 10 ] && break
done

# ---------------------------------------------------------------------------
# 5. AppDir metadata (desktop file, icon, AppRun)
# ---------------------------------------------------------------------------
echo "Writing AppDir metadata..."

cp -a "${APPDIR}/usr/share/applications/org.kde.okular.desktop" \
    "${APPDIR}/okular.desktop"

if [ -f "${APPDIR}/usr/share/icons/hicolor/256x256/apps/okular.png" ]; then
    cp -a "${APPDIR}/usr/share/icons/hicolor/256x256/apps/okular.png" "${APPDIR}/okular.png"
elif [ -f "${APPDIR}/usr/share/icons/hicolor/128x128/apps/okular.png" ]; then
    cp -a "${APPDIR}/usr/share/icons/hicolor/128x128/apps/okular.png" "${APPDIR}/okular.png"
else
    cp "$(find "${APPDIR}/usr/share/icons" -name okular.png | sort -V | tail -1)" "${APPDIR}/okular.png"
fi
ln -sf okular.png "${APPDIR}/.DirIcon"

cat > "${APPDIR}/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"

# Use the libraries and plugins bundled inside the AppImage.
export LD_LIBRARY_PATH="$HERE/usr/lib/x86_64-linux-gnu:$HERE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$HERE/usr/lib/qt5/plugins:$HERE/usr/lib/x86_64-linux-gnu/qt5/plugins"
export XDG_DATA_DIRS="$HERE/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export PATH="$HERE/usr/bin:$PATH"

# Let KIO run its workers inside the application, so the external
# kioslave5 helper is not required.
export KDE_FORK_SLAVES=1

exec "$HERE/usr/bin/okular" "$@"
APPRUN
chmod +x "${APPDIR}/AppRun"

# ---------------------------------------------------------------------------
# 6. Pack the AppImage
# ---------------------------------------------------------------------------
echo "Packing the AppImage..."
rm -f "${OUTPUT}"
ARCH=x86_64 VERSION="21.12.3" \
    "${APPIMAGETOOL}" --appimage-extract-and-run --no-appstream \
    "${APPDIR}" "${OUTPUT}"

echo
echo "Done: ${OUTPUT}"
ls -lh "${OUTPUT}"
