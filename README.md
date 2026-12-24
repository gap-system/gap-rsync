

     gapsync repository
     ==================
 
This repository contains files and a HOWTO for providing a binary
distribution of [GAP](https://www.gap-system.org) for Linux (x86_64)
systems.

Initial installation and updates use `rsync` for the transmission of files.

The GAP installation comes with all packages installed, it can be downloaded
to any directory of the system (even without root permissions, depending on
the directory).

The main idea is to use [patchelf](https://github.com/NixOS/patchelf.git) to
set a relative rpath in all executables and to include all but the most
basic libraries in the distribution.


Building the distribution in a container
----------------------------------------

With docker or podman installed, and a GAP release archive (the one including
all packages):

    ./build.sh gap-4.16.1.tar.gz

This writes `gap-4.16.1-linux-x86_64.tar.gz` to `out/`. The archive can be
unpacked and used in any directory. It needs

- an x86_64 CPU and glibc 2.28 or newer (RHEL 8, Debian 10, Ubuntu 20.04),
- `libstdc++`, which a few packages use and minimal systems may lack.

To test an unpacked archive on the current system:

    scripts/test-dist.sh gap-4.16.1-linux-x86_64

To compile kernel extensions against an unpacked GAP, first run
`deps/set-gap-root.sh` in it, and again whenever it is moved.

| File | Purpose |
| --- | --- |
| `container/` | build environment, with pinned versions of all libraries |
| `scripts/build-dist.sh` | compiles GAP and all packages in the container |
| `scripts/relocate-tree.sh` | bundles libraries, makes library paths relative |
| `scripts/audit.sh` | checks glibc symbols, library paths, AVX instructions |
| `known-failures.txt` | packages which are allowed to fail to compile |

`HOWTO` and `InstallForRsync` describe the older manual procedure, which also
covers the rsync server.
