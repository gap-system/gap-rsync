gap-rsync
=========

This repository provides a binary distribution of
[GAP](https://www.gap-system.org) for Linux (x86_64) systems.

The GAP installation comes with all packages installed, it can be downloaded
to any directory of the system (even without root permissions, depending on
the directory).

The main idea is to use [patchelf](https://github.com/NixOS/patchelf.git) to
set a relative rpath in all executables and to include all but the most
basic libraries in the distribution.


Origin and credits
------------------

This is based on [gapsync](https://github.com/frankluebeck/gapsync) by Frank
Lübeck, who devised this approach and has long built, hosted and maintained the
rsync distribution of GAP. His commits are part of this repository's history.

Changes made here:

- The build runs in a container, with most libraries pinned, instead of on a
  dedicated machine with an old Linux.
- Every build is checked for missing libraries and for dependencies on newer
  systems or CPUs, and tested on several Linux distributions.
- A GitHub workflow publishes the results as archives, with an install script,
  checksums and the sources of the bundled libraries.

Frank's scripts for the rsync distribution are still included, unchanged, see
[below](#the-rsync-distribution). Please report problems with the releases of
this repository here, not to him.


Installing a release
--------------------

    curl -fsSL https://github.com/gap-system/gap-rsync/releases/latest/download/install.sh | sh

installs the latest GAP in `~/.local/lib/gap-X.Y.Z`, with a link
`~/.local/bin/gap`. `install.sh` lists its options. The archives of the
[releases](https://github.com/gap-system/gap-rsync/releases) can also be
unpacked in any directory.


Building the distribution in a container
----------------------------------------

With docker or podman installed, and a GAP release archive (the one including
all packages):

    ./build.sh gap-4.16.1.tar.gz

This writes `gap-4.16.1-linux-x86_64.tar.gz` to `out/`, and the sources of the
bundled libraries to `gap-4.16.1-linux-x86_64-sources.tar`. The archive can be
unpacked and used in any directory. It needs

- an x86_64 CPU and glibc 2.28 or newer (RHEL 8, Debian 10, Ubuntu 20.04),
- `libstdc++`, which a few packages use and minimal systems may lack.

To test an unpacked archive on the current system:

    scripts/test-dist.sh gap-4.16.1-linux-x86_64

To compile kernel extensions against an unpacked GAP, first run
`deps/set-gap-root.sh` in it, and again whenever it is moved.

| File | Purpose |
| --- | --- |
| `container/` | build environment, with pinned versions of most libraries |
| `scripts/build-dist.sh` | compiles GAP and all packages in the container |
| `scripts/relocate-tree.sh` | bundles libraries, makes library paths relative |
| `scripts/audit.sh` | checks glibc symbols, library paths, CPU requirements |
| `scripts/test-in-container.sh` | installs and tests the result on another distribution |
| `known-failures.txt` | packages which are allowed to fail to compile |


Releases
--------

The [Release](.github/workflows/release.yml) workflow builds, tests and
publishes the latest stable GAP release, unless that was done already. Set its
inputs

- for a beta: give its `version`,
- to release a GAP version again, say with a security fix in a bundled library:
  set `revision` to 2, 3, ..., which gives the tag `v4.16.1-2`,
- for a trial run: disable `publish`.

A package which fails to compile, or a failing test on any of the tested
distributions, prevents the release.


The rsync distribution
----------------------

`HOWTO` and `InstallForRsync` are Frank Lübeck's original manual procedure,
which also covers the rsync server. Its clients install and update GAP with
`rsync`, using the scripts in `gapsync/`.
