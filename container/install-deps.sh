#!/bin/bash
#
# Install the libraries GAP and its packages need into $PREFIX.
#
# The distribution's own ncurses, OpenSSL and curl are unusable for us: they
# have Red Hat's terminfo and CA certificate paths compiled in, which do not
# exist on Debian and others.
#
# Checksums were cross-checked against Homebrew's formulae, except for make,
# where Homebrew uses a different archive.
set -euo pipefail

PREFIX=/opt/gapdeps
JOBS=${JOBS:-$(nproc)}
TERMINFO_DIRS=/etc/terminfo:/lib/terminfo:/usr/lib/terminfo:/usr/share/terminfo

# X11 is only needed by xgap, cpio to unpack source packages. EPEL has nothing
# we need, and its mirrors fail at times.
dnf install -y --disablerepo='epel*' --setopt=install_weak_deps=False libX11-devel libXaw-devel libXt-devel cpio \
    perl-IPC-Cmd perl-Digest-SHA perl-Data-Dumper perl-Time-Piece

# Sources of the distribution's libraries which end up in our archive, for their
# licence texts and because the GPL requires offering them.
mkdir -p "$PREFIX/sources"
rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux*
(cd "$PREFIX/sources" &&
    dnf download --disablerepo='epel*' --source $(rpm -q libgomp zlib libuuid libICE libSM \
        libX11 libXau libXaw libXext libXmu libXpm libXt libxcb | sed 's/\.x86_64$//') &&
    rpm --checksig ./*.src.rpm)

export CPPFLAGS="-I$PREFIX/include"
export CFLAGS="-O2 -g0"
export CXXFLAGS="-O2 -g0"
export LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$PREFIX/lib"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export SOURCE_DATE_EPOCH=1767225600     # OpenSSL embeds its build date

# fetch SHA256 URL: unpack into a fresh directory and enter it
fetch() {
    local file="$PREFIX/sources/${2##*/}"
    curl -sSfL --retry 5 -o "$file" "$2"
    echo "$1  $file" | sha256sum --check --strict
    rm -rf /tmp/build && mkdir /tmp/build && cd /tmp/build
    tar xf "$file" --strip-components=1 --no-same-owner
}

# autotools CONFIGURE_ARGS...
autotools() {
    ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --disable-static --enable-shared "$@"
    make -j"$JOBS"
    make install
}

# The make 4.2 of AlmaLinux 8 confuses files which Rosetta keeps open in every
# process with its job server, and then fails when building on a Mac.
fetch dd16fb1d67bfab79a72f5e8390735c49e3e8e70b4945a15ab1f81ddb78658fb3 https://ftpmirror.gnu.org/make/make-4.4.1.tar.gz
./configure --prefix="$PREFIX" && sh build.sh && ./make install
ln -s make "$PREFIX/bin/gmake"
rm "$PREFIX"/sources/make-*         # not part of the distribution
export PATH="$PREFIX/bin:$PATH"

# --enable-fat selects CPU specific code at runtime instead of build time
fetch a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898 https://ftpmirror.gnu.org/gmp/gmp-6.3.0.tar.xz
CFLAGS="$CFLAGS -std=gnu17" autotools --enable-cxx --enable-fat

fetch b67ba0383ef7e8a8563734e2e889ef5ec3c3b898a01d00fa0a6869ad81c6ce01 https://ftpmirror.gnu.org/mpfr/mpfr-4.2.2.tar.xz
autotools --with-gmp="$PREFIX"

fetch 91204cd32f164bd3b7c992d4a6a8ce6519511aadab30f78b6982d0bf8d73e931 https://ftpmirror.gnu.org/mpc/mpc-1.4.1.tar.xz
autotools --with-gmp="$PREFIX" --with-mpfr="$PREFIX"

fetch 4c5d0c43759ee3e2bd8e4ffce078e85e928925b8bea97206cdf1620b2225b463 https://gitlab.inria.fr/mpfi/mpfi/-/archive/1.5.5/mpfi-1.5.5.tar.bz2
[ -x configure ] || { [ -f configure.ac ] || cd mpfi; autoreconf -fi; }
autotools --with-gmp="$PREFIX" --with-mpfr="$PREFIX"

fetch b87ee07ba2c1d0ab92a3e4eccacdf568f981a095a392e3b9efd7e7e4a9e125b1 https://github.com/cddlib/cddlib/releases/download/0.94n/cddlib-0.94n.tar.gz
autotools

fetch 355b4cbbed880b0381a04c46617b7656e362585d52e9cf84a67e2009b749ff11 https://invisible-mirror.net/archives/ncurses/ncurses-6.6.tar.gz
./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --with-shared --without-normal --without-debug \
    --without-ada --without-cxx-binding --without-progs --without-tests --without-manpages \
    --with-termlib --enable-widec --disable-stripping --disable-db-install \
    --with-default-terminfo-dir=/usr/share/terminfo --with-terminfo-dirs="$TERMINFO_DIRS"
make -j"$JOBS" && make install
for lib in ncurses panel tinfo; do     # packages look for the non-wide names
    ln -sf lib${lib}w.so "$PREFIX/lib/lib$lib.so"
done
cp -s "$PREFIX"/include/ncursesw/*.h "$PREFIX/include/"

fetch fe5383204467828cd495ee8d1d3c037a7eba1389c22bc6a041f627976f9061cc https://ftpmirror.gnu.org/readline/readline-8.3.tar.gz
bash_cv_termcap_lib=libtinfo ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --disable-static --with-curses
make -j"$JOBS" SHLIB_LIBS=-ltinfow && make install

# /etc/ssl exists on Debian, SUSE, Arch, and Fedora based systems
fetch 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03 https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz
./Configure --prefix="$PREFIX" --libdir=lib --openssldir=/etc/ssl shared no-tests no-docs no-apps no-engine no-module
make -j"$JOBS" && make install_sw

# no CA path of its own: use the default of OpenSSL, which honours SSL_CERT_FILE
fetch ceb3210eb2fb7b7fe7f461fb128da4eb7e71214717d7418ecfd01149041e7822 https://curl.se/download/curl-8.24.0.tar.bz2
autotools --with-openssl="$PREFIX" --without-ca-bundle --without-ca-path --with-ca-fallback \
    --without-libpsl --without-libidn2 --without-brotli --without-zstd --without-nghttp2 \
    --without-libssh2 --disable-ldap --disable-manual --disable-docs

fetch 6653ef5910f17954861fe72332e68b03ca6e4d9c7160eb3a8de5a5a913bfab43 https://github.com/zeromq/libzmq/releases/download/v4.3.5/zeromq-4.3.5.tar.gz
CXXFLAGS="$CXXFLAGS -Wno-error" autotools --without-libsodium --without-docs --disable-Werror --disable-curve

rm -rf /tmp/build
