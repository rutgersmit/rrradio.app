#!/bin/bash
set -e

# Ad-hoc signed *with* the entitlements, so the app runs sandboxed like the
# Xcode build and reads the same saved stations
# (~/Library/Containers/nl.rrradio.app). An unsigned build isn't sandboxed and
# would start with an empty station list.

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"

echo "Building rrradio..."

xcodebuild \
  -project "$PROJECT_DIR/rrradio.xcodeproj" \
  -scheme rrradio \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR/DerivedData" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="-" \
  DEVELOPMENT_TEAM="" \
  CONFIGURATION_BUILD_DIR="$BUILD_DIR/Release"

APP="$BUILD_DIR/Release/rrradio.app"

if [ -d "$APP" ]; then
  echo ""
  echo "Build succeeded: $APP"
  echo "Opening..."
  open "$APP"
else
  echo "Build output not found at $APP"
  exit 1
fi
