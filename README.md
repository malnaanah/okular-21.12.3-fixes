# Okular 21.12.3 with fixes

Patches and build scripts for a locally improved build of
[Okular](https://okular.kde.org/) 21.12.3, the document viewer shipped with
Kubuntu 22.04 (Jammy).

The patches are kept separately from the original source code: the
pristine Ubuntu 22.04 sources are included in `okular-21.12.3/`, and every
change lives in `patches/` as an independent, revertible unified diff.

## Fixes and features

| Patch | Name | What it does |
| ----- | ---- | ------------ |
| 0001 | about-fixes | Adds the suffix " With fixes" to the version shown in the About dialog. |
| 0002 | arabic-search | Reverses the search query so that Arabic/RTL text stored in visual order is found. |
| 0003 | arabic-copy-paste | Restores the logical reading order of copied Arabic/RTL text. |
| 0004 | search-bar | Modern icon-only find bar with toggle buttons for the search options. |
| 0005 | pageview-context-menu | Highlight/underline/squiggle/strike-out tools and the annotation tools in the page context menu; annotation actions for annotated text. |
| 0006 | clear-search-query | Clears the find bar's query when the bar is closed. |
| 0007 | middle-mouse-zoom-pan | New "Middle mouse button" option: zoom (default) or pan the page. |
| 0008 | long-right-click-zoom-pan | New "Long right click" option: disabled (default), zoom or pan. A short right click still opens the context menu. |
| 0009 | ui-defaults | Default user interface (toolbars, hidden sidebar, single-column view, text selection tool, title bar, search scope) matching the author's local settings. |
| 0010 | print-dialog | Print dialog with a page preview, printer margins shown on top as a prominent red dashed rectangle in all scale modes (on by default, toggleable) and page navigation buttons on the left, all options without tabs on the right, and "Fit to full page" as the default Scale mode. |
| 0011 | all-annotation-appearances | Generates PDF appearance streams (/AP) for saved annotations (text notes, lines, shapes, highlights, underline, squiggle, strikeout, ink and caret) so viewers that rely on stored appearances display them. |

`Info.txt` documents every patch in detail.

## Repository layout

```
patches/        the patches, applied in lexical order
okular-21.12.3/ the pristine Ubuntu 22.04 source tree (included)
build.sh        applies the patches and builds the .deb packages
appimage.sh     packs the patched build into a self-contained AppImage
reinstall.sh    installs the two .deb packages from build/
Info.txt        description of every patch
```

The pristine sources are included in the repository. If the
`okular-21.12.3/` directory is missing, `build.sh` downloads it from the
Ubuntu archive instead. Build artifacts (`build/`) and the build products
created inside the source tree are not tracked by git.

## Releases

Prebuilt `.deb` packages and the AppImage are attached to the
[GitHub releases](https://github.com/malnaanah/okular-21.12.3-fixes/releases).

## Requirements

Ubuntu 22.04 / Kubuntu 22.04 (the packages are built against those
libraries), with the build dependencies installed:

```sh
sudo apt-get update
sudo apt-get build-dep okular
sudo apt-get install dpkg-dev debhelper fakeroot
```

The `deb-src` entries of the Ubuntu archive must be enabled if the
`okular-21.12.3/` directory is missing, because `build.sh` then fetches the
pristine sources with `apt-get source okular`.

## Build the .deb packages

```sh
./build.sh
```

This uses the included pristine Okular 21.12.3 sources (downloading them
if the source directory is missing), applies all patches and runs
`dpkg-buildpackage`. The resulting packages are put into `build/`:

* `okular_21.12.3-0ubuntu1_amd64.deb`
* `libokular5core9_21.12.3-0ubuntu1_amd64.deb`

They keep the same names and versions as the official Kubuntu packages, so
they can replace the installed ones. Install them with:

```sh
./reinstall.sh
```

`./build.sh --clean` removes the source tree and the build products while
keeping the packages.

## Build the AppImage

```sh
./appimage.sh
```

The script unpacks the two packages from `build/`, bundles the Qt5/KF5
libraries and plugins they need, and writes:

```
build/Okular-21.12.3-x86_64.AppImage
```

Run it directly (make it executable first if needed):

```sh
chmod +x build/Okular-21.12.3-x86_64.AppImage
./build/Okular-21.12.3-x86_64.AppImage
```

`./appimage.sh --clean` removes the temporary AppDir and the downloaded
`appimagetool`; the AppImage itself is kept.

## Applying or reverting a single patch

```sh
cd okular-21.12.3
patch -p1 < ../patches/0009-ui-defaults.patch
patch -p1 -R < ../patches/0009-ui-defaults.patch
```

## License

Okular is licensed under the GNU General Public License, version 2 or
later (GPL-2.0-or-later). The patches and build scripts in this repository
are distributed under the same terms.
