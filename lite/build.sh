#!/bin/sh
# Make the release download: ./lite/build.sh  ->  lite/build/debian-lite.sh
set -e
cd "$(dirname "$0")"
bash -n debian-lite.sh
mkdir -p build
cp debian-lite.sh build/debian-lite.sh
(cd build && sha256sum debian-lite.sh > debian-lite.sh.sha256)
echo "lite/build/debian-lite.sh ($(sed -n 's/^LITE_VERSION=//p' debian-lite.sh))"
