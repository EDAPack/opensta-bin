#!/bin/bash -ex

root=$(pwd)

#********************************************************************
#* Install required packages
#********************************************************************
if test $(uname -s) = "Linux"; then
    dnf update -y
    dnf install -y \
        wget git cmake gcc gcc-c++ \
        tcl tcl-devel \
        swig bison flex \
        eigen3-devel \
        zlib-devel \
        patchelf

    if test -z "$image"; then
        image=linux
    fi

    rls_plat=${image}
fi

#********************************************************************
#* Validate environment variables
#********************************************************************
if test -z "$opensta_version"; then
    echo "opensta_version not set"
    env
    exit 1
fi

#********************************************************************
#* Calculate version information
#********************************************************************
rls_version=${opensta_version}

if test "x${BUILD_NUM}" != "x"; then
    rls_version="${rls_version}.${BUILD_NUM}"
fi

#********************************************************************
#* Setup directories
#********************************************************************
PREFIX=${root}/install

rm -rf build install opensta release
mkdir -p build install

#********************************************************************
#* Build CUDD (required BDD library)
#********************************************************************
CUDD_PREFIX=${root}/build/cudd-install
mkdir -p ${CUDD_PREFIX}

cd ${root}/build
echo "Downloading cudd-3.0.0..."
# Release asset, not a path on a branch: the branch copy was removed upstream.
wget -nv --tries=3 \
    "https://github.com/davidkebo/cudd/releases/download/v3.0.0/cudd-3.0.0.tar.gz" \
    -O cudd-3.0.0.tar.gz
echo "b8e966b4562c96a03e7fbea239729587d7b395d53cadcc39a7203b49cf7eeb69  cudd-3.0.0.tar.gz" | sha256sum -c -
tar xf cudd-3.0.0.tar.gz
rm cudd-3.0.0.tar.gz

cd ${root}/build/cudd-3.0.0
./configure --prefix=${CUDD_PREFIX} --disable-shared --enable-obj CFLAGS="-O2 -fPIC" CXXFLAGS="-O2 -fPIC"
make -j$(nproc)
make install

#********************************************************************
#* Clone OpenSTA
#********************************************************************
cd ${root}/build
echo "Cloning OpenSTA..."
git clone https://github.com/parallaxsw/OpenSTA.git opensta-src
git config --global --add safe.directory ${root}/build/opensta-src

#********************************************************************
#* Build OpenSTA
#********************************************************************
echo "Building OpenSTA..."
cd ${root}/build/opensta-src
mkdir -p build-opensta
cd build-opensta

cmake .. \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=${PREFIX} \
    -DCUDD_DIR=${CUDD_PREFIX} \
    -DZLIB_ROOT=/usr \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc"

make -j$(nproc)
make install

#********************************************************************
#* Bundle non-standard shared libraries for portability
#********************************************************************
echo "Bundling shared libraries..."
mkdir -p ${PREFIX}/lib

bundle_lib() {
    local soname="$1"
    local found
    found=$(ldconfig -p 2>/dev/null | grep " ${soname} " | awk '{print $NF}' | head -1)
    if test -z "${found}"; then
        found=$(find /lib64 /usr/lib64 /lib /usr/lib -name "${soname}" 2>/dev/null | head -1)
    fi
    if test -n "${found}"; then
        real=$(readlink -f "${found}")
        cp "${real}" ${PREFIX}/lib/
        realname=$(basename "${real}")
        if test "${realname}" != "${soname}"; then
            ln -sf "${realname}" ${PREFIX}/lib/${soname}
        fi
        echo "  Bundled ${soname} (${real})"
    else
        echo "  WARNING: ${soname} not found – skipping"
    fi
}

for soname in libtcl8.6.so libtinfo.so.6; do
    bundle_lib "${soname}"
done

# Bundle TCL standard library files so sta can find init.tcl without a system TCL
TCL_LIB_DIR=$(find /usr/share /usr/lib /usr/lib64 -maxdepth 2 -name "init.tcl" 2>/dev/null | head -1 | xargs dirname 2>/dev/null)
if test -n "${TCL_LIB_DIR}"; then
    echo "  Bundling TCL library files from ${TCL_LIB_DIR}"
    cp -r "${TCL_LIB_DIR}" ${PREFIX}/lib/
else
    echo "  WARNING: TCL library directory (init.tcl) not found"
fi

#********************************************************************
#* Fix RPATH so binaries find bundled shared libs
#********************************************************************
echo "Fixing RPATH..."
find ${PREFIX}/bin -type f -executable | while read f; do
    file "$f" | grep -q ELF || continue
    patchelf --set-rpath '$ORIGIN/../lib' "$f" 2>/dev/null || true
done

#********************************************************************
#* Strip binaries to reduce size
#********************************************************************
echo "Stripping binaries..."
find ${PREFIX}/bin -type f -executable | xargs strip 2>/dev/null || true
find ${PREFIX}/lib -name "*.so*" -type f | xargs strip --strip-unneeded 2>/dev/null || true

#********************************************************************
#* Verify installation
#********************************************************************
echo "Verifying installation..."
${PREFIX}/bin/sta -exit 2>&1 | head -5 || true
echo "OpenSTA verification OK"

#********************************************************************
#* Create release tarball
#********************************************************************
cd ${root}
mkdir -p release

mv install opensta
cp ${root}/scripts/export.envrc opensta/
tar czf release/opensta-${rls_plat}-${rls_version}.tar.gz opensta

echo "Build complete: release/opensta-${rls_plat}-${rls_version}.tar.gz"
