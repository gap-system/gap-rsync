# Build environment for the relocatable GAP distribution.
#
# manylinux_2_28 is AlmaLinux 8 (glibc 2.28) with a current GCC whose newer
# libstdc++ parts are linked statically, so the results run on any
# distribution with glibc >= 2.28.
FROM quay.io/pypa/manylinux_2_28_x86_64@sha256:70ef1f19865cfe172f19bc340a8937d119f29a00822803ae3f1880a6e5ae4de7

COPY install-deps.sh /tmp/
RUN /tmp/install-deps.sh && rm /tmp/install-deps.sh
