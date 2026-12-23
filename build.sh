#!/bin/bash
# Build PitBoard.app without opening Xcode. The Command Line Tools (xcode-select --install) are enough; only the app
# icon needs Xcode itself.
set -euo pipefail
cd "$(dirname "$0")"

APP="PitBoard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

find PitBoard -name '*.swift' -print0 | xargs -0 xcrun --sdk macosx swiftc -O -wmo -swift-version 5 -parse-as-library \
    -module-name PitBoard -target "$(uname -m)-apple-macos14.0" -o "$APP/Contents/MacOS/PitBoard"

# Info.plist gets its values from the project, like in Xcode
setting() { sed -n "s/.*[[:space:]]$1 = \(.*\);/\1/p" PitBoard.xcodeproj/project.pbxproj | head -1; }
sed -e 's/$(EXECUTABLE_NAME)/PitBoard/' -e 's/$(PRODUCT_NAME)/PitBoard/' \
    -e "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$(setting PRODUCT_BUNDLE_IDENTIFIER)/" \
    -e "s/\$(MARKETING_VERSION)/$(setting MARKETING_VERSION)/" \
    -e "s/\$(CURRENT_PROJECT_VERSION)/$(setting CURRENT_PROJECT_VERSION)/" \
    -e "s/\$(MACOSX_DEPLOYMENT_TARGET)/$(setting MACOSX_DEPLOYMENT_TARGET)/" \
    PitBoard/App/Info.plist > "$APP/Contents/Info.plist"

if xcrun actool PitBoard/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
    --target-device mac --minimum-deployment-target 14.0 --output-partial-info-plist "$(mktemp)" > /dev/null 2>&1; then
    plutil -insert CFBundleIconFile -string AppIcon "$APP/Contents/Info.plist"
    plutil -insert CFBundleIconName -string AppIcon "$APP/Contents/Info.plist"
else
    echo "Without Xcode there is no tool for the app icon, so PitBoard gets none."
fi

cp -X PitBoard/Art/* "$APP/Contents/Resources/"

# Menu bar icon of one's own, if there is one; without it the menu bar shows the F1 logo
for f in PitBoard/MenuIcon.png PitBoard/MenuIcon@2x.png; do
    if [ -f "$f" ]; then cp -X "$f" "$APP/Contents/Resources/"; fi
done

codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
