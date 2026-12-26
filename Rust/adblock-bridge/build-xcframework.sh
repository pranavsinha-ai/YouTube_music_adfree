#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
OUT_DIR="$ROOT_DIR/Frameworks"
XCFRAMEWORK_PATH="$OUT_DIR/AdblockRust.xcframework"
HEADERS_DIR="$SCRIPT_DIR/include"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi

echo "==> Running Rust unit tests..."
cargo test --manifest-path "$SCRIPT_DIR/Cargo.toml"

TARGETS=(
    "aarch64-apple-ios"
    "aarch64-apple-ios-sim"
    "aarch64-apple-darwin"
)

for TARGET in "${TARGETS[@]}"; do
    echo "==> Building adblock_bridge for $TARGET..."
    cargo build --release --target "$TARGET" --manifest-path "$SCRIPT_DIR/Cargo.toml"
done

mkdir -p "$OUT_DIR"
rm -rf "$XCFRAMEWORK_PATH"

echo "==> Creating $XCFRAMEWORK_PATH..."
xcodebuild -create-xcframework \
    -library "$SCRIPT_DIR/target/aarch64-apple-ios/release/libadblock_bridge.a" -headers "$HEADERS_DIR" \
    -library "$SCRIPT_DIR/target/aarch64-apple-ios-sim/release/libadblock_bridge.a" -headers "$HEADERS_DIR" \
    -library "$SCRIPT_DIR/target/aarch64-apple-darwin/release/libadblock_bridge.a" -headers "$HEADERS_DIR" \
    -output "$XCFRAMEWORK_PATH"

echo "==> Built $XCFRAMEWORK_PATH successfully!"
