#!/usr/bin/env bash
#
# Build Astro packages:
#   - Ubuntu Touch .click (arm64)
#   - Fedora .rpm (native x86_64)
#   - Ubuntu .deb (native x86_64, Ubuntu 24.04 container)
#
# Usage:
#   ./BuildAll.sh
#   ./BuildAll.sh --only deb
#   ./BuildAll.sh --only rpm
#   ./BuildAll.sh --only click
#   ./BuildAll.sh --exclude click
#   ./BuildAll.sh --exclude click,rpm
#
# Environment:
#   JOBS=8
#   CLANGXX=/usr/bin/clang++-23
#   CONTAINER_ENGINE=podman
#
# This script does not change Git branches, modify tracked source files,
# clean the Git working tree, or touch build-desktop/.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="$ROOT/dist"
BUILD_DIR="$ROOT/build-packages-clang"

CLICK_OUT="$BUILD_DIR/click-output"
RPM_OUT="$BUILD_DIR/rpm-output"
DEB_OUT="$BUILD_DIR/deb-output"

JOBS="${JOBS:-$(nproc)}"
CONTAINER_ENGINE="${CONTAINER_ENGINE:-}"

BUILD_CLICK=1
BUILD_RPM=1
BUILD_DEB=1

log() {
    printf '\n\033[1;34m==> %s\033[0m\n' "$*"
}

die() {
    printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2
    exit 1
}

need() {
    command -v "$1" >/dev/null 2>&1 ||
        die "Required command not found: $1"
}

usage() {
    cat <<'EOF'
Usage:
  ./BuildAll.sh
  ./BuildAll.sh --only click
  ./BuildAll.sh --only rpm
  ./BuildAll.sh --only deb
  ./BuildAll.sh --exclude click
  ./BuildAll.sh --exclude rpm
  ./BuildAll.sh --exclude deb
  ./BuildAll.sh --exclude click,rpm

Build names:
  click    Ubuntu Touch arm64 .click
  rpm      Fedora x86_64 .rpm
  deb      Ubuntu 24.04 x86_64 .deb

Options:
  --only NAME[,NAME...]       Build only the specified packages
  --exclude NAME[,NAME...]    Exclude the specified packages
  -h, --help                  Show this help

Environment:
  JOBS=8
  CLANGXX=/usr/bin/clang++-23
  CONTAINER_ENGINE=podman
EOF
}

set_build() {
    local name="$1"
    local value="$2"

    case "$name" in
        click) BUILD_CLICK="$value" ;;
        rpm)   BUILD_RPM="$value" ;;
        deb)   BUILD_DEB="$value" ;;
        *)
            die "Unknown build '$name'. Valid names: click, rpm, deb."
            ;;
    esac
}

parse_build_list() {
    local mode="$1"
    local list="$2"
    local name
    local -a names

    IFS=',' read -r -a names <<< "$list"

    for name in "${names[@]}"; do
        [[ -n "$name" ]] ||
            die "Empty build name in '$list'."

        if [[ "$mode" == "only" ]]; then
            set_build "$name" 1
        else
            set_build "$name" 0
        fi
    done
}

ONLY_USED=0
EXCLUDE_USED=0

while (($#)); do
    case "$1" in
        --only)
            (($# >= 2)) || die "--only requires a build name."
            ONLY_USED=1

            if (( EXCLUDE_USED )); then
                die "Do not combine --only and --exclude."
            fi

            BUILD_CLICK=0
            BUILD_RPM=0
            BUILD_DEB=0

            parse_build_list only "$2"
            shift 2
            ;;
        --exclude)
            (($# >= 2)) || die "--exclude requires a build name."
            EXCLUDE_USED=1

            if (( ONLY_USED )); then
                die "Do not combine --only and --exclude."
            fi

            parse_build_list exclude "$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: $1. Use --help for usage."
            ;;
    esac
done

if (( ! BUILD_CLICK && ! BUILD_RPM && ! BUILD_DEB )); then
    die "No builds selected."
fi

if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
    die "JOBS must be a positive integer."
fi

# ---------------------------------------------------------------------------
# Project version
# ---------------------------------------------------------------------------

[[ -f "$ROOT/CMakeLists.txt" ]] ||
    die "CMakeLists.txt was not found."

VERSION="$(
    sed -nE \
        's/^[[:space:]]*project\(astro VERSION ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' \
        "$ROOT/CMakeLists.txt" |
        head -n1
)"

[[ -n "$VERSION" ]] ||
    die "Could not determine Astro version from CMakeLists.txt."

# ---------------------------------------------------------------------------
# Selected build summary
# ---------------------------------------------------------------------------

log "Astro version: $VERSION"
log "Build jobs: $JOBS"

printf '\nSelected builds:\n'
(( BUILD_CLICK )) && printf '  [x] Ubuntu Touch Click\n' ||
    printf '  [ ] Ubuntu Touch Click\n'
(( BUILD_RPM )) && printf '  [x] Fedora RPM\n' ||
    printf '  [ ] Fedora RPM\n'
(( BUILD_DEB )) && printf '  [x] Ubuntu DEB\n' ||
    printf '  [ ] Ubuntu DEB\n'

# ---------------------------------------------------------------------------
# Common directories
# ---------------------------------------------------------------------------

mkdir -p "$DIST_DIR" "$BUILD_DIR"

# ---------------------------------------------------------------------------
# Clang selection
#
# The RPM build uses Clang 21+ because webrtc-sys uses Chromium's
# hermetic libc++. The Ubuntu container installs its own Clang 23.
# ---------------------------------------------------------------------------

if (( BUILD_RPM )); then
    need cmake
    need cpack
    need rpmbuild
    need pkg-config
    need cargo

    CLANGXX="${CLANGXX:-}"

    if [[ -z "$CLANGXX" ]]; then
        for candidate in clang++-23 clang++-22 clang++-21; do
            if command -v "$candidate" >/dev/null 2>&1; then
                CLANGXX="$(command -v "$candidate")"
                break
            fi
        done
    fi

    [[ -n "$CLANGXX" ]] ||
        die "Clang 21 or newer is required. Set CLANGXX if necessary."

    [[ -x "$CLANGXX" ]] ||
        die "C++ compiler is not executable: $CLANGXX"

    CLANG_VERSION="$(
        "$CLANGXX" --version |
            sed -nE 's/.*clang version ([0-9]+).*/\1/p' |
            head -n1
    )"

    [[ "${CLANG_VERSION:-0}" =~ ^[0-9]+$ ]] ||
        die "Could not determine Clang version from $CLANGXX."

    (( CLANG_VERSION >= 21 )) ||
        die "Clang $CLANG_VERSION is too old. WebRTC requires Clang 21+."

    CLANG="$(dirname "$CLANGXX")/clang-${CLANG_VERSION}"

    if [[ ! -x "$CLANG" ]]; then
        CLANG="$(command -v "clang-${CLANG_VERSION}" || true)"
    fi

    [[ -n "$CLANG" && -x "$CLANG" ]] ||
        die "Could not find matching Clang C compiler."

    log "RPM C++ compiler: $CLANGXX"
    log "RPM C compiler:   $CLANG"
fi

# ---------------------------------------------------------------------------
# Container engine (only required for the DEB build)
# ---------------------------------------------------------------------------

if (( BUILD_DEB )); then
    need cmake
    need cpack

    if [[ -z "$CONTAINER_ENGINE" ]]; then
        if command -v podman >/dev/null 2>&1; then
            CONTAINER_ENGINE=podman
        elif command -v docker >/dev/null 2>&1; then
            CONTAINER_ENGINE=docker
        else
            die "Install Podman or Docker to build the Ubuntu DEB."
        fi
    fi

    need "$CONTAINER_ENGINE"
fi

# ---------------------------------------------------------------------------
# 1. Ubuntu Touch Click package
# ---------------------------------------------------------------------------

if (( BUILD_CLICK )); then
    log "Building Ubuntu Touch Click package (arm64)"

    need clickable

    mkdir -p "$CLICK_OUT"
    find "$CLICK_OUT" -maxdepth 1 -type f -name '*.click' -delete

    (
        cd "$ROOT"
        clickable build \
            --arch arm64 \
            --output "$CLICK_OUT"
    )

    CLICK_BUILT="$(
        find "$CLICK_OUT" -type f -name '*.click' -print -quit
    )"

    [[ -n "$CLICK_BUILT" && -f "$CLICK_BUILT" ]] ||
        die "Clickable did not produce a .click file."

    CLICK_FILE="$DIST_DIR/astro-${VERSION}-arm64.click"
    cp -f "$CLICK_BUILT" "$CLICK_FILE"

    log "Click package created: $CLICK_FILE"
fi

# ---------------------------------------------------------------------------
# 2. Fedora RPM package
# ---------------------------------------------------------------------------

if (( BUILD_RPM )); then
    log "Building native Fedora RPM package"

    RPM_OUT="$BUILD_DIR/rpm-output"
    RPM_BUILD="$BUILD_DIR/rpm-build"

    mkdir -p "$RPM_OUT"
    find "$RPM_OUT" -maxdepth 1 -type f -name '*.rpm' -delete

    if [[ -f "$RPM_BUILD/CMakeCache.txt" ]]; then
        CACHED_CXX="$(
            sed -nE \
                's/^CMAKE_CXX_COMPILER:FILEPATH=(.*)$/\1/p' \
                "$RPM_BUILD/CMakeCache.txt" |
                head -n1
        )"

        if [[ -n "$CACHED_CXX" && "$CACHED_CXX" != "$CLANGXX" ]]; then
            die "RPM build directory uses another compiler:
  Cached:  $CACHED_CXX
  Current: $CLANGXX

Move or remove only this directory:
  $RPM_BUILD"
        fi
    fi

    log "Configuring RPM build"

    cmake \
        -S "$ROOT" \
        -B "$RPM_BUILD" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_C_COMPILER="$CLANG" \
        -DCMAKE_CXX_COMPILER="$CLANGXX"

    log "Compiling RPM build"

    cmake --build "$RPM_BUILD" --parallel "$JOBS"

    log "Creating RPM package"

    cpack \
        --config "$RPM_BUILD/CPackConfig.cmake" \
        -G RPM \
        -B "$RPM_OUT"

    RPM_BUILT="$(
        find "$RPM_OUT" -maxdepth 1 -type f -name '*.rpm' -print -quit
    )"

    [[ -n "$RPM_BUILT" && -f "$RPM_BUILT" ]] ||
        die "CPack did not produce an RPM package."

    RPM_FILE="$DIST_DIR/astro-${VERSION}-x86_64.rpm"
    cp -f "$RPM_BUILT" "$RPM_FILE"

    log "RPM package created: $RPM_FILE"
fi

# ---------------------------------------------------------------------------
# 3. Ubuntu 24.04 DEB package
#
# The source tree is read-only inside the container.
# Build output and Cargo downloads go into build-packages-clang/.
# ---------------------------------------------------------------------------

if (( BUILD_DEB )); then
    log "Building Ubuntu 24.04 DEB package using $CONTAINER_ENGINE"

    mkdir -p "$DEB_OUT"
    find "$DEB_OUT" -maxdepth 1 -type f -name '*.deb' -delete

    "$CONTAINER_ENGINE" run --rm \
        --volume "$ROOT:/src:ro,z" \
        --volume "$BUILD_DIR:/work:rw,Z" \
        --workdir /work \
        --env "JOBS=$JOBS" \
        ubuntu:24.04 \
        bash -Eeuo pipefail -c '
            export DEBIAN_FRONTEND=noninteractive

            export RUSTUP_HOME=/work/rustup
            export CARGO_HOME=/work/cargo
            export PATH="$CARGO_HOME/bin:$PATH"

            echo
            echo "==> Installing Ubuntu build dependencies"

            apt-get update

            apt-get install -y --no-install-recommends \
                ca-certificates \
                file \
                curl \
                gnupg \
                build-essential \
                cmake \
                pkg-config \
                git \
                perl \
                dpkg-dev \
                libssl-dev \
                qtbase5-dev \
                qtdeclarative5-dev \
                qtquickcontrols2-5-dev \
                qtmultimedia5-dev

            echo
            echo "==> Installing LLVM 23"

            mkdir -p /etc/apt/keyrings

            curl -fsSL \
                https://apt.llvm.org/llvm-snapshot.gpg.key |
                gpg --dearmor -o /etc/apt/keyrings/llvm.gpg

            echo \
                "deb [signed-by=/etc/apt/keyrings/llvm.gpg] https://apt.llvm.org/noble/ llvm-toolchain-noble-23 main" \
                > /etc/apt/sources.list.d/llvm.list

            apt-get update

            apt-get install -y --no-install-recommends \
                clang-23 \
                lld-23

            echo
            echo "==> Installing Rust 1.96.0"

            if [[ ! -x "$CARGO_HOME/bin/cargo" ]]; then
                curl --proto "=https" --tlsv1.2 -sSf \
                    https://sh.rustup.rs |
                    sh -s -- -y --profile minimal --default-toolchain none
            fi

            rustup toolchain install 1.96.0 --profile minimal
            rustup default 1.96.0

            echo
            echo "==> Checking compiler"

            clang++-23 --version
            cargo --version
            cmake --version
            file --version

            echo
            echo "==> Configuring DEB build"

            cmake \
                -S /src \
                -B /work/deb-build \
                -DCMAKE_BUILD_TYPE=Release \
                -DCMAKE_INSTALL_PREFIX=/usr \
                -DCMAKE_C_COMPILER=/usr/bin/clang-23 \
                -DCMAKE_CXX_COMPILER=/usr/bin/clang++-23

            echo
            echo "==> Compiling DEB build"

            cmake --build /work/deb-build --parallel "$JOBS"

            echo
            echo "==> Creating DEB package"

            cpack \
                --config /work/deb-build/CPackConfig.cmake \
                -G DEB \
                -B /work/deb-output
        '

    DEB_BUILT="$(
        find "$DEB_OUT" -maxdepth 1 -type f -name '*.deb' -print -quit
    )"

    [[ -n "$DEB_BUILT" && -f "$DEB_BUILT" ]] ||
        die "Ubuntu container did not produce a DEB package."

    DEB_FILE="$DIST_DIR/astro-${VERSION}-amd64.deb"
    cp -f "$DEB_BUILT" "$DEB_FILE"

    log "DEB package created: $DEB_FILE"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

log "Selected package builds completed"

printf '\nAstro %s packages:\n\n' "$VERSION"

if (( BUILD_CLICK )); then
    printf '  Click: %s\n' "$CLICK_FILE"
fi

if (( BUILD_RPM )); then
    printf '  RPM:   %s\n' "$RPM_FILE"
fi

if (( BUILD_DEB )); then
    printf '  DEB:   %s\n' "$DEB_FILE"
fi

printf '\nPackage sizes:\n'

if (( BUILD_CLICK )); then
    du -h "$CLICK_FILE"
fi

if (( BUILD_RPM )); then
    du -h "$RPM_FILE"
fi

if (( BUILD_DEB )); then
    du -h "$DEB_FILE"
fi

printf '\nOutput directory: %s\n' "$DIST_DIR"
