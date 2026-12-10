#! /bin/bash

################################################################################
# Prepare
################################################################################

# Set up shell
if [ "$(echo ${VERBOSE} | tr '[:upper:]' '[:lower:]')" = 'yes' ]; then
    set -x                      # Output commands
fi
set -e                          # Abort on errors

################################################################################
# Search
################################################################################

if [ -z "${KADATH_DIR}" ]; then
    echo "BEGIN MESSAGE"
    echo "KADATH selected, but KADATH_DIR not set."
    
    # Check for a previously built FUKA library
    if [ -n "${HOME_KADATH}" ] && [ -e "${HOME_KADATH}/lib/libkadath.a" ]; then
        echo "Installation of Kadath found at ${HOME_KADATH}"
        echo "Setting KADATH_DIR = $HOME_KADATH"
        echo "To force compiling the FUKA library, set KADATH_DIR = BUILD"
        KADATH_DIR=${HOME_KADATH}
    fi
    echo "END MESSAGE"
else
    echo "BEGIN MESSAGE"
    echo "Using KADATH in ${KADATH_DIR}"
    echo "END MESSAGE"
fi

THORN=KadathThorn

################################################################################
# Build
################################################################################

if [ -z "${KADATH_DIR}"                                                 \
     -o "$(echo "${KADATH_DIR}" | tr '[a-z]' '[A-Z]')" = 'BUILD' ]
then
    echo "BEGIN MESSAGE"
    echo "Building Frankfurt University/KADATH from git repo..."

    # Set locations
    SRCDIR="$(dirname $0)"
    BUILD_DIR=${SCRATCH_BUILD}/build/${THORN}
    if [ -z "${KADATH_INSTALL_DIR}" ]; then
        INSTALL_DIR=${SCRATCH_BUILD}/external/${THORN}
    else
        INSTALL_DIR=${KADATH_INSTALL_DIR}
    fi
    echo "Installing Frankfurt University/KADATH into ${INSTALL_DIR}"
    echo "END MESSAGE"
    KADATH_BUILD=1
    KADATH_DIR=${INSTALL_DIR}
else
    KADATH_BUILD=
    DONE_FILE=${SCRATCH_BUILD}/done/${THORN}
    if [ ! -e ${DONE_FILE} ]; then
        mkdir ${SCRATCH_BUILD}/done 2> /dev/null || true
        date > ${DONE_FILE}
    fi
fi

################################################################################
# Allocator
################################################################################

# DEFAULT_KAD_MEM (FUKA include/memory.hpp) selects plain new/delete instead of Kadath's memory pools, so that
# KadathImporter can interpolate on several threads. It changes inline code of the Kadath headers, so the library and
# every thorn that includes them must agree; it is passed to those thorns as a compile definition when the library
# has it:
#  - a library built by this thorn is always exporter-only (build.sh: cmake -DKADATH_EXPORTER_ONLY=ON, which gives
#    the library DEFAULT_KAD_MEM; build.sh stops if the FUKA source cannot build it);
#  - an existing library is probed: if its exporters reference export_utils::throw_no_multithreaded_support_error
#    (their copy constructors without DEFAULT_KAD_MEM), it was built with the memory pools and cannot be used.
#    A memory.hpp that defines the macro itself (older FUKA, edited by hand) needs no definition.
KADATH_DEFINES=
if [ -n "${KADATH_BUILD}" ]; then
    KADATH_DEFINES=DEFAULT_KAD_MEM
elif grep -Eq '^[[:space:]]*#[[:space:]]*define[[:space:]]+DEFAULT_KAD_MEM' "${KADATH_DIR}/include/memory.hpp" 2> /dev/null; then
    KADATH_DEFINES=
else
    KADATH_MARKER=$(nm "${KADATH_DIR}/lib/libkadath.a" 2> /dev/null | grep throw_no_multithreaded_support_error || true)
    if ! echo "${KADATH_MARKER}" | grep -q ' T '; then
        echo "BEGIN ERROR"
        echo "KadathThorn: cannot tell whether ${KADATH_DIR}/lib/libkadath.a was built with DEFAULT_KAD_MEM"
        echo "(no export_utils::throw_no_multithreaded_support_error in it: library missing, nm missing, or FUKA < 2.3)."
        echo "Build FUKA with cmake -DKADATH_EXPORTER_ONLY=ON, or set KADATH_DIR = BUILD."
        echo "With FUKA 2.x: build it yourself with cmake -DCMAKE_CXX_FLAGS=-DDEFAULT_KAD_MEM and set KADATH_DIR to it."
        echo "END ERROR"
        exit 1
    elif echo "${KADATH_MARKER}" | grep -q ' U '; then
        echo "BEGIN ERROR"
        echo "KadathThorn: ${KADATH_DIR}/lib/libkadath.a was built with Kadath's memory pools (no DEFAULT_KAD_MEM);"
        echo "the multi-threaded KadathImporter readers cannot use it. Build a separate FUKA library for the toolkit"
        echo "with cmake -DKADATH_EXPORTER_ONLY=ON (see FUKA installation.md), or set KADATH_DIR = BUILD."
        echo "With FUKA 2.x: build it yourself with cmake -DCMAKE_CXX_FLAGS=-DDEFAULT_KAD_MEM and set KADATH_DIR to it."
        echo "END ERROR"
        exit 1
    fi
    KADATH_DEFINES=DEFAULT_KAD_MEM
fi

################################################################################
# Configure Cactus
################################################################################

# Pass configuration options to build script
echo "BEGIN MAKE_DEFINITION"
echo "KADATH_BUILD          = ${KADATH_BUILD}"
echo "KADATH_INSTALL_DIR    = ${KADATH_INSTALL_DIR}"
echo "END MAKE_DEFINITION"

# Set options
KADATH_INC_DIRS="${KADATH_DIR}/include ${KADATH_DIR}/include/Kadath_point_h"
KADATH_LIB_DIRS="${KADATH_DIR}/lib"
KADATH_LIBS="kadath"

echo "BEGIN MESSAGE"
echo "KadathThorn: Detect settings - KADATH_DIR : ${KADATH_DIR}"
echo "KadathThorn: Detect settings - KADATH_INC_DIRS : ${KADATH_INC_DIRS}"
echo "KadathThorn: Detect settings - KADATH_LIB_DIRS : ${KADATH_LIB_DIRS} ${GSL_LIB_DIRS} ${FFTW3_LIB_DIRS} ${BLAS_LIB_DIRS} ${LAPACK_LIB_DIRS} ${BOOST_LIB_DIRS}"
echo "KadathThorn: Detect settings - KADATH_LIBS : ${KADATH_LIBS} ${GSL_LIBS} ${FFTW3_LIBS} ${BLAS_LIBS} ${LAPACK_LIBS} ${BOOST_LIBS}"
echo "KadathThorn: Detect settings - KADATH_DEFINES : ${KADATH_DEFINES}"
echo "END MESSAGE"

# Pass options to Cactus
echo "BEGIN MAKE_DEFINITION"
echo "KADATH_DIR      = ${KADATH_DIR}"
echo "KADATH_INC_DIRS = ${KADATH_INC_DIRS}"
echo "KADATH_LIB_DIRS = ${KADATH_LIB_DIRS} ${GSL_LIB_DIRS} ${FFTW3_LIB_DIRS} ${BLAS_LIB_DIRS} ${LAPACK_LIB_DIRS} ${BOOST_LIB_DIRS}"
echo "KADATH_LIBS     = ${KADATH_LIBS} ${GSL_LIBS} ${FFTW3_LIBS} ${BLAS_LIBS} ${LAPACK_LIBS} ${BOOST_LIBS}"
# compile definitions (-D) for the source files of every thorn requiring Kadath (Cactus EXTRA_DEFINES)
echo "KADATH_DEFINES  = ${KADATH_DEFINES}"
echo "EXTRA_DEFINES  += \$(KADATH_DEFINES)"
echo "END MAKE_DEFINITION"

echo 'INCLUDE_DIRECTORY $(KADATH_INC_DIRS)'
echo 'LIBRARY_DIRECTORY $(KADATH_LIB_DIRS)'
echo 'LIBRARY           $(KADATH_LIBS)'
