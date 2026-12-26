#! /bin/bash

################################################################################
# Prepare
################################################################################

# Set up shell
if [ "$(echo ${VERBOSE} | tr '[:upper:]' '[:lower:]')" = 'yes' ]; then
    set -x                      # Output commands
fi
set -e                          # Abort on errors

# SRCDIR = KadathThorn/src
SRCDIR="$(cd "$(dirname $0)"; pwd -P)"
echo "KadathThorn - BUILD srcdir: ${SRCDIR}"
NAME=fuka
THORN=KadathThorn

# Link items for cmake from Cactus variables: -L<dir> for every library directory, then every library, bare names
# as -l<name>; full paths and linker flags (e.g. -Wl,--start-group) are kept as they are.
# usage: link_items "<library directories>" "<libraries>"
link_items() {
    local items="" dir lib
    for dir in $1; do
        items="${items};-L${dir}"
    done
    for lib in $2; do
        case "${lib}" in
            -*|/*) items="${items};${lib}" ;;
            *)     items="${items};-l${lib}" ;;
        esac
    done
    echo "${items#;}"
}

# Setup temporary build and final installation directories
BUILD_DIR=${SCRATCH_BUILD}/build/${THORN}
if [ -z "${KADATH_INSTALL_DIR}" ]; then
    INSTALL_DIR=${SCRATCH_BUILD}/external/${THORN}
else
    echo "Installing FUKA into ${KADATH_INSTALL_DIR}"
    INSTALL_DIR=${KADATH_INSTALL_DIR}
fi
echo "KadathThorn: Working in ${INSTALL_DIR}"

DONE_FILE=${SCRATCH_BUILD}/done/${THORN}

KADATH_DIR=${INSTALL_DIR}
if [ -e "${KADATH_DIR}/lib/libkadath.a" ]; then
    echo "KadathThorn: FUKA has already been built."
    echo "KadathThorn: If you want to force rebuilding it, delete ${KADATH_DIR}/lib/libkadath.a"
else

# Start from clean build and install directories
echo "KadathThorn: Preparing directory structure..."
cd ${SCRATCH_BUILD}
mkdir build external done 2> /dev/null || true
rm -rf ${BUILD_DIR} ${INSTALL_DIR}
mkdir ${BUILD_DIR} ${INSTALL_DIR}

echo "KadathThorn: Copying Frankfurt University/KADATH to ${BUILD_DIR} ..."
# Change to build directory while retaining the current directory under bash `dirs` list
pushd ${BUILD_DIR}

# Make a copy of the FUKA repo to the build location
cp -LR ${SRCDIR}/${NAME} ./

export HOME_KADATH=${BUILD_DIR}/${NAME}

echo "KadathThorn: Configuring..."
# KADATH is built using cmake. Local settings are read from $HOME_KADATH/Cmake/CMakeLocal.cmake; the copy gets one
# with the libraries found by the ETK builder. Only the exporters are needed to import initial data, so the library
# is built with KADATH_EXPORTER_ONLY: no Newton solver and so no MPI, ScaLAPACK or MUMPS; it needs LAPACK/BLAS,
# FFTW3, GSL and the Boost headers. The library and every code built against it get DEFAULT_KAD_MEM (plain new/delete
# instead of Kadath's memory pools), which the multi-threaded readers of KadathImporter need.
{
    echo "set (GSL_LIBRARIES \"$(link_items "${GSL_LIB_DIRS}" "${GSL_LIBS}")\")"
    echo "set (FFTW_LIBRARIES \"$(link_items "${FFTW3_LIB_DIRS}" "${FFTW3_LIBS}")\")"
    echo "set (LAPACK_LIBRARIES \"$(link_items "${LAPACK_LIB_DIRS} ${BLAS_LIB_DIRS}" "${LAPACK_LIBS} ${BLAS_LIBS}")\")"
    # include directories only when Cactus has them (else cmake searches next to the libraries)
    [ -n "${GSL_INC_DIRS}" ] && echo "set (GSL_INCLUDE_DIR \"${GSL_INC_DIRS%% *}\")"
    [ -n "${FFTW3_INC_DIRS}" ] && echo "set (FFTW_INCLUDES \"$(echo ${FFTW3_INC_DIRS} | tr ' ' ';')\")"
    [ -n "${BOOST_DIR}" ] && echo "set (BOOST_ROOT \"${BOOST_DIR}\")"
    [ -n "${BOOST_INC_DIRS}" ] && echo "set (Boost_INCLUDE_DIR \"${BOOST_INC_DIRS%% *}\")"
    # every include directory Cactus resolved for the libraries this thorn REQUIRES, so a Boost/GSL/FFTW3 under a
    # non-system prefix (a site tree, or one built by the ExternalLibraries thorns) is found by the nested build too
    for dirs in "${BOOST_INC_DIRS}" "${GSL_INC_DIRS}" "${FFTW3_INC_DIRS}" "${LAPACK_INC_DIRS}" "${BLAS_INC_DIRS}"; do
        [ -n "${dirs}" ] && echo "include_directories(${dirs})"
    done
    true
} > ${HOME_KADATH}/Cmake/CMakeLocal.cmake

# Maybe this should only be for verbose/debug?
echo "KadathThorn: CMakeLocal.cmake is"
cat ${HOME_KADATH}/Cmake/CMakeLocal.cmake

# Move to build directory holding CMakeLists.txt
cd ${HOME_KADATH}/build_release
# Make build directory to store build files from CMake and make
mkdir -p build
cd build

# Generate Makefile based on CMakeLocal.cmake settings, with the compilers of Cactus
cmake ${CC:+-DCMAKE_C_COMPILER="${CC}"} ${CXX:+-DCMAKE_CXX_COMPILER="${CXX}"} -DCMAKE_BUILD_TYPE=Release \
      -DKADATH_EXPORTER_ONLY=ON ..

echo "KadathThorn: Building Frankfurt University/KADATH library..."
# Compile and build library $HOME_KADATH/lib/libkadath.a
${MAKE}

# detect.sh has given DEFAULT_KAD_MEM to the thorns requiring Kadath: the library must have it too. A FUKA release
# without the exporter-only build (before 3.0) ignores the option and builds a library with memory pools.
if ! grep -q "KADATH_BUILT_KADATH_EXPORTER_ONLY ON" ${HOME_KADATH}/lib/cmake/Kadath/KadathBuild-release.cmake \
        2> /dev/null; then
    echo "KadathThorn: ERROR: ${SRCDIR}/${NAME} did not build an exporter-only library (DEFAULT_KAD_MEM)."
    echo "KadathThorn: FUKA 3.0 or later is needed to build it with the thorn; or build FUKA yourself and set KADATH_DIR."
    echo "KadathThorn: With FUKA 2.x: build it yourself with cmake -DCMAKE_CXX_FLAGS=-DDEFAULT_KAD_MEM and set KADATH_DIR to it."
    exit 1
fi

echo "KadathThorn: Installing Frankfurt University/KADATH library..."
mv ${BUILD_DIR}/${NAME}/lib ${INSTALL_DIR}
cp ${BUILD_DIR}/${NAME}/include/FUKA_Solvers/utilities/fuka_version.hpp \
    ${SRCDIR}/${NAME}/include/FUKA_Solvers/utilities/fuka_version.hpp
ln -s ${SRCDIR}/${NAME}/eos ${INSTALL_DIR}/
ln -s ${SRCDIR}/${NAME}/include ${INSTALL_DIR}/

echo "KadathThorn: Set environment variable HOME_KADATH to ${INSTALL_DIR} in job submissions"
echo "KadathThorn: To use FUKA's built-in equations of state"

popd
echo "KadathThorn: Cleaning up..."
rm -rf ${BUILD_DIR}
fi

date > ${DONE_FILE}
echo "KadathThorn: Done."
