#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

BINARY="../../dist/cardio-swift"

VERSION=$(node -p "require('../../package.json').version")
echo "let packageVersion = \"$VERSION\"" > Sources/CardioCLI/Version.swift
swift build --configuration release --product cardio-swift
# Sign the copy in dist. Next to this directory's Info.plist, codesign would
# take the whole directory for a bundle and seal every file in it.
mkdir -p ../../dist
cp .build/release/cardio-swift "$BINARY"
chmod +x "$BINARY"
# The hardened runtime and a secure timestamp are both required for notarization (see notarize.sh)
# Set CARDIO_CODESIGN_IDENTITY=- to sign ad hoc on machines without the Developer ID certificate.
# An ad hoc signed binary runs locally, but can't be notarized or released.
CODESIGN_IDENTITY="${CARDIO_CODESIGN_IDENTITY:-Developer ID Application: Eric Mika (86294Z3YEC)}"
if [[ $CODESIGN_IDENTITY == "-" ]]; then
	codesign --force --options runtime --sign - --entitlements cardio-swift.entitlements "$BINARY"
elif ! codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" --entitlements cardio-swift.entitlements "$BINARY"; then
	echo "Signing as \"$CODESIGN_IDENTITY\" failed. Without that certificate, sign ad hoc with CARDIO_CODESIGN_IDENTITY=- pnpm build" >&2
	exit 1
fi
codesign -dv --verbose=4 "$BINARY"
codesign --verify --strict "$BINARY"
# macOS only asks for Contacts access when the binary carries both the
# entitlement and the usage description linked in from Info.plist
grep -q true < <(grep -A2 'com.apple.security.personal-information.addressbook' < <(codesign -d --entitlements - "$BINARY"))
grep -q 'Contents of' < <(otool -s __TEXT __info_plist "$BINARY")
grep -q NSContactsUsageDescription < <(strings "$BINARY")
