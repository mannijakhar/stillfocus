#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
./build.command
release_version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' 'dist/Still Focus.app/Contents/Info.plist')
release_name="Still-Focus-${release_version}-macOS-universal.zip"
codesign --verify --deep --strict 'dist/Still Focus.app'
COPYFILE_DISABLE=1 /usr/bin/ditto -c -k --norsrc --noextattr --noqtn --keepParent 'dist/Still Focus.app' "dist/$release_name"
(cd dist && shasum -a 256 "$release_name" > "$release_name.sha256")
print "Packaged dist/$release_name"
