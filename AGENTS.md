# AGENTS.md — rules for assistants working in this folder

## 1. Never run GUI tests on the user's own files

The user is often working on the same desktop at the same time. Launching
Okular, moving the mouse pointer or opening windows **interrupts the user's
work and causes interface problems** (focus stealing, wrong window
activated, accidental clicks in the user's applications).

Therefore:

* **Do not launch Okular (or any GUI application) and do not drive the mouse
  or the keyboard on the user's desktop** unless the user explicitly asks for
  it in the current conversation.
* **The user does the functional testing manually.** Compile, build, package
  and inspect the code — but let the user verify the behaviour in the GUI.
* Never modify, save or overwrite the user's documents. If a document is
  needed for a build-only check, work on a **copy** under `/tmp`.


## 3. Deliverables

* Every change belongs to a numbered patch in `patches/`, applied on top of
  the pristine sources; the patches must stay independently applicable and
  revertible (`patch -p1 -R`).
* `build.sh` downloads the pristine sources when they are missing, applies
  every patch in lexical order (idempotent) and builds the Debian packages
  into `build/`.
* **The sources are not kept in this folder.** After a build, run
  `./build.sh --clean` to remove the downloaded sources and the build tree
  (it keeps the `.deb` packages). The next build downloads them again.
* `Info.txt` documents every patch — keep it in sync with the code.
* `build/` is kept down to the two packages listed in `keep.txt`
  (`okular` and `libokular5core9`); remove the extra `.ddeb`/`.buildinfo`/
  `.changes` artifacts after a build.
