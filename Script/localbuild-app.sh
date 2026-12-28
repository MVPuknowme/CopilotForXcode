#!/bin/bash
set -euo pipefail

# Determine paths relative to script location
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$( cd "${SCRIPT_DIR}/.." && pwd )"

# Define build directory
BUILD_DIR="${PROJECT_ROOT}/build"
mkdir -p "${BUILD_DIR}"

# Set variables
APP_NAME="GitHub Copilot for Xcode"
SCHEME_NAME="Copilot for Xcode"
CONFIGURATION="Release"
ARCHIVE_PATH="${BUILD_DIR}/Archives/${APP_NAME}.xcarchive"
XCWORKSPACE_PATH="${PROJECT_ROOT}/Copilot for Xcode.xcworkspace"
EXPORT_PATH="${BUILD_DIR}/Export"
EXPORT_OPTIONS_PLIST="${PROJECT_ROOT}/Script/export-options-local.plist"

# Build the archive
xcodebuild \
    -scheme "${SCHEME_NAME}" \
    -quiet \
    -archivePath "${ARCHIVE_PATH}" \
    -configuration "${CONFIGURATION}" \
    -skipMacroValidation \
    -showBuildTimingSummary \
    -disableAutomaticPackageResolution \
    -workspace "${XCWORKSPACE_PATH}" -arch arm64 \
    archive \
    APP_VERSION='0.0.0'

# Export archive to .app
xcodebuild -exportArchive \
  -archivePath "${ARCHIVE_PATH}" \
  -exportOptionsPlist "${EXPORT_OPTIONS_PLIST}" \
  -exportPath "${EXPORT_PATH}"

APP_PATH="${EXPORT_PATH}/${APP_NAME}.app"
if [[ ! -x "${APP_PATH}/Contents/MacOS/${APP_NAME}" ]]; then
    echo "Export did not produce the expected executable in ${APP_PATH}" >&2
    exit 1
fi
echo "App packaged successfully at ${APP_PATH}"

open "${EXPORT_PATH}"
