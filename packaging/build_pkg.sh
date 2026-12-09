#!/bin/zsh --no-rcs

set -euo pipefail

SCRIPT_DIR=${0:A:h}
REPO_DIR=${SCRIPT_DIR:h}

VERSION="1.0.0"
ARCH_MODE="universal"
SIGN_APP="-"
SIGN_PKG=""
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
OUTPUT_DIR="$REPO_DIR/dist"

usage() {
    cat <<'EOF'
Usage: ./packaging/build_pkg.sh [OPTIONS]

Options:
  --version <ver>                  Package version (default: 1.0.0)
  --arch <universal|arm64|x86_64>  Target architecture(s) (default: universal)
  --sign-app <identity>            Code signing identity for binary (default: "-" ad-hoc)
  --sign-pkg <identity>            Developer ID Installer identity for .pkg (default: unsigned)
  --notary-profile <profile>       Keychain profile for xcrun notarytool submit & staple
  --output-dir <dir>               Output directory for .pkg (default: ./dist)
  -h, --help                       Show this help message
EOF
}

while (( $# > 0 )); do
    case "$1" in
        --version)
            VERSION=${2:?Missing value for --version}
            shift 2
            ;;
        --arch)
            ARCH_MODE=${2:?Missing value for --arch}
            shift 2
            ;;
        --sign-app)
            SIGN_APP=${2:?Missing value for --sign-app}
            shift 2
            ;;
        --sign-pkg)
            SIGN_PKG=${2:?Missing value for --sign-pkg}
            shift 2
            ;;
        --notary-profile)
            NOTARY_PROFILE=${2:?Missing value for --notary-profile}
            shift 2
            ;;
        --output-dir)
            OUTPUT_DIR=${2:?Missing value for --output-dir}
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

typeset -a ARCH_FLAGS
HOST_ARCHITECTURES=""
case "$ARCH_MODE" in
    universal)
        ARCH_FLAGS=(--arch arm64 --arch x86_64)
        HOST_ARCHITECTURES="arm64,x86_64"
        ;;
    arm64)
        ARCH_FLAGS=(--arch arm64)
        HOST_ARCHITECTURES="arm64"
        ;;
    x86_64)
        ARCH_FLAGS=(--arch x86_64)
        HOST_ARCHITECTURES="x86_64"
        ;;
    *)
        echo "Invalid --arch '$ARCH_MODE' (expected universal, arm64, or x86_64)" >&2
        exit 2
        ;;
esac

typeset -a EXTRA_SWIFTPM_FLAGS
EXTRA_SWIFTPM_FLAGS=()
if [[ -n "${SWIFTPM_EXTRA_FLAGS:-}" ]]; then
    EXTRA_SWIFTPM_FLAGS=(${=SWIFTPM_EXTRA_FLAGS})
fi

STAGING_BASE=$(/usr/bin/mktemp -d /tmp/dockclamshell-pkg.XXXXXX)
cleanup() {
    /bin/rm -rf "$STAGING_BASE"
}
trap cleanup EXIT

export COPYFILE_DISABLE=1

echo "=== Building DockClamshell .pkg v${VERSION} (${ARCH_MODE}) ==="

cd "$REPO_DIR"
echo "--> Compiling release binary..."
swift build -c release "${ARCH_FLAGS[@]}" "${EXTRA_SWIFTPM_FLAGS[@]}"

BIN_DIR=$(swift build -c release "${ARCH_FLAGS[@]}" "${EXTRA_SWIFTPM_FLAGS[@]}" --show-bin-path)
BUILT_BIN="$BIN_DIR/dock-clamshell"
if [[ ! -x "$BUILT_BIN" ]]; then
    echo "Error: built binary not found at $BUILT_BIN" >&2
    exit 1
fi

CORE_ROOT="$STAGING_BASE/root-core"
NO_DELAY_ROOT="$STAGING_BASE/root-no-delay"
NO_ANIM_ROOT="$STAGING_BASE/root-no-animation"
EXT_DISPLAY_ROOT="$STAGING_BASE/root-external-display"
PKGS_DIR="$STAGING_BASE/components"
RESOURCES_DIR="$STAGING_BASE/resources"
DIST_XML="$STAGING_BASE/distribution.xml"

/bin/mkdir -p \
    "$CORE_ROOT/usr/local/bin" \
    "$CORE_ROOT/Library/Application Support/DockClamshell" \
    "$NO_DELAY_ROOT/Library/Application Support/DockClamshell/options" \
    "$NO_ANIM_ROOT/Library/Application Support/DockClamshell/options" \
    "$EXT_DISPLAY_ROOT/Library/Application Support/DockClamshell/options" \
    "$PKGS_DIR" \
    "$RESOURCES_DIR"

/bin/cp "$BUILT_BIN" "$CORE_ROOT/usr/local/bin/dock-clamshell"
/bin/cp "$SCRIPT_DIR/configure-agent.sh" "$CORE_ROOT/Library/Application Support/DockClamshell/configure-agent.sh"
/bin/cp "$REPO_DIR/uninstall.sh" "$CORE_ROOT/Library/Application Support/DockClamshell/uninstall.sh"

/bin/chmod 755 \
    "$CORE_ROOT/usr/local/bin/dock-clamshell" \
    "$CORE_ROOT/Library/Application Support/DockClamshell/configure-agent.sh" \
    "$CORE_ROOT/Library/Application Support/DockClamshell/uninstall.sh"

# Option marker files
: > "$NO_DELAY_ROOT/Library/Application Support/DockClamshell/options/no-delay"
: > "$NO_ANIM_ROOT/Library/Application Support/DockClamshell/options/no-animation"
: > "$EXT_DISPLAY_ROOT/Library/Application Support/DockClamshell/options/external-display"
/bin/chmod 644 \
    "$NO_DELAY_ROOT/Library/Application Support/DockClamshell/options/no-delay" \
    "$NO_ANIM_ROOT/Library/Application Support/DockClamshell/options/no-animation" \
    "$EXT_DISPLAY_ROOT/Library/Application Support/DockClamshell/options/external-display"

# Code-sign binary
echo "--> Code-signing binary (${SIGN_APP})..."
/usr/bin/xattr -cr "$CORE_ROOT/usr/local/bin/dock-clamshell"
if [[ "$SIGN_APP" == "-" ]]; then
    /usr/bin/codesign --force --identifier "dk.envo-it.dock-clamshell" --sign - "$CORE_ROOT/usr/local/bin/dock-clamshell"
else
    /usr/bin/codesign --force --identifier "dk.envo-it.dock-clamshell" --options runtime --timestamp --sign "$SIGN_APP" "$CORE_ROOT/usr/local/bin/dock-clamshell"
fi

# Strip extended attributes and AppleDouble files across all roots
for dir in "$CORE_ROOT" "$NO_DELAY_ROOT" "$NO_ANIM_ROOT" "$EXT_DISPLAY_ROOT"; do
    /usr/bin/xattr -cr "$dir"
    /usr/sbin/dot_clean -m "$dir" 2>/dev/null || true
    /usr/bin/find "$dir" -name "._*" -delete 2>/dev/null || true
done

# Ensure script directories are clean and executable
/bin/chmod 755 "$SCRIPT_DIR/scripts/core/preinstall" "$SCRIPT_DIR/scripts/activate/postinstall"
/bin/cp "$SCRIPT_DIR/resources/Welcome.html" "$RESOURCES_DIR/Welcome.html"
/bin/cp "$SCRIPT_DIR/resources/Conclusion.html" "$RESOURCES_DIR/Conclusion.html"

echo "--> Building component packages..."
/usr/bin/pkgbuild \
    --root "$CORE_ROOT" \
    --scripts "$SCRIPT_DIR/scripts/core" \
    --identifier "dk.envo-it.dock-clamshell.core" \
    --version "$VERSION" \
    --ownership recommended \
    --install-location "/" \
    "$PKGS_DIR/core.pkg"

/usr/bin/pkgbuild \
    --root "$NO_DELAY_ROOT" \
    --identifier "dk.envo-it.dock-clamshell.option.no-delay" \
    --version "$VERSION" \
    --ownership recommended \
    --install-location "/" \
    "$PKGS_DIR/option-no-delay.pkg"

/usr/bin/pkgbuild \
    --root "$NO_ANIM_ROOT" \
    --identifier "dk.envo-it.dock-clamshell.option.no-animation" \
    --version "$VERSION" \
    --ownership recommended \
    --install-location "/" \
    "$PKGS_DIR/option-no-animation.pkg"

/usr/bin/pkgbuild \
    --root "$EXT_DISPLAY_ROOT" \
    --identifier "dk.envo-it.dock-clamshell.option.external-display" \
    --version "$VERSION" \
    --ownership recommended \
    --install-location "/" \
    "$PKGS_DIR/option-external-display.pkg"

/usr/bin/pkgbuild \
    --nopayload \
    --scripts "$SCRIPT_DIR/scripts/activate" \
    --identifier "dk.envo-it.dock-clamshell.activate" \
    --version "$VERSION" \
    --ownership recommended \
    "$PKGS_DIR/activate.pkg"

cat > "$DIST_XML" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>DockClamshell ${VERSION}</title>
    <options customize="allow" require-scripts="false" hostArchitectures="${HOST_ARCHITECTURES}"/>
    <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <volume-check>
        <allowed-os-versions>
            <os-version min="14.0"/>
        </allowed-os-versions>
    </volume-check>
    <welcome file="Welcome.html"/>
    <conclusion file="Conclusion.html"/>
    <choices-outline>
        <line choice="choice-core"/>
        <line choice="choice-no-delay"/>
        <line choice="choice-no-animation"/>
        <line choice="choice-external-display"/>
        <line choice="choice-activate"/>
    </choices-outline>
    <choice id="choice-core" title="DockClamshell CLI &amp; LaunchAgent" description="Installs /usr/local/bin/dock-clamshell and configures the LaunchAgent." enabled="false" selected="true">
        <pkg-ref id="dk.envo-it.dock-clamshell.core"/>
    </choice>
    <choice id="choice-no-delay" title="Disable Dock Autohide Delay (--no-delay)" description="Sets com.apple.dock autohide-delay to 0 so the Dock appears immediately on hover." selected="true">
        <pkg-ref id="dk.envo-it.dock-clamshell.option.no-delay"/>
    </choice>
    <choice id="choice-no-animation" title="Disable Dock Autohide Animation (--no-animation)" description="Sets com.apple.dock autohide-time-modifier to 0 to remove the show/hide slide animation." selected="true">
        <pkg-ref id="dk.envo-it.dock-clamshell.option.no-animation"/>
    </choice>
    <choice id="choice-external-display" title="Show Dock on Any External Display (--mode external-display)" description="Keeps the Dock visible whenever an external display is connected, even with the MacBook lid open." selected="false">
        <pkg-ref id="dk.envo-it.dock-clamshell.option.external-display"/>
    </choice>
    <choice id="choice-activate" visible="false" selected="true">
        <pkg-ref id="dk.envo-it.dock-clamshell.activate"/>
    </choice>
    <pkg-ref id="dk.envo-it.dock-clamshell.core" version="${VERSION}" onConclusion="none">core.pkg</pkg-ref>
    <pkg-ref id="dk.envo-it.dock-clamshell.option.no-delay" version="${VERSION}" onConclusion="none">option-no-delay.pkg</pkg-ref>
    <pkg-ref id="dk.envo-it.dock-clamshell.option.no-animation" version="${VERSION}" onConclusion="none">option-no-animation.pkg</pkg-ref>
    <pkg-ref id="dk.envo-it.dock-clamshell.option.external-display" version="${VERSION}" onConclusion="none">option-external-display.pkg</pkg-ref>
    <pkg-ref id="dk.envo-it.dock-clamshell.activate" version="${VERSION}" onConclusion="none">activate.pkg</pkg-ref>
</installer-gui-script>
EOF

/bin/mkdir -p "$OUTPUT_DIR"
PKG_OUTPUT="$OUTPUT_DIR/DockClamshell-${VERSION}.pkg"

echo "--> Building distribution package..."
typeset -a PRODUCTBUILD_SIGN_ARGS
PRODUCTBUILD_SIGN_ARGS=()
if [[ -n "$SIGN_PKG" ]]; then
    PRODUCTBUILD_SIGN_ARGS=(--sign "$SIGN_PKG")
fi

/usr/bin/productbuild \
    --distribution "$DIST_XML" \
    --resources "$RESOURCES_DIR" \
    --package-path "$PKGS_DIR" \
    "${PRODUCTBUILD_SIGN_ARGS[@]}" \
    "$PKG_OUTPUT"

if [[ -n "$NOTARY_PROFILE" ]]; then
    if [[ -z "$SIGN_PKG" ]]; then
        echo "Error: --notary-profile requires --sign-pkg" >&2
        exit 2
    fi
    echo "--> Submitting package for notarization (profile: $NOTARY_PROFILE)..."
    /usr/bin/xcrun notarytool submit "$PKG_OUTPUT" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait
    echo "--> Stapling notarization ticket..."
    /usr/bin/xcrun stapler staple "$PKG_OUTPUT"
    /usr/bin/xcrun stapler validate "$PKG_OUTPUT"
    /usr/sbin/spctl -a -vv -t install "$PKG_OUTPUT"
fi

echo "=== Package Built Successfully ==="
/usr/bin/lipo -info "$CORE_ROOT/usr/local/bin/dock-clamshell"
echo "Package: $PKG_OUTPUT"
/usr/bin/shasum -a 256 "$PKG_OUTPUT"
