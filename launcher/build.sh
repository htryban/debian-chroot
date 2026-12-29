#!/bin/bash
# Builds claude-launcher.apk without Gradle. No dependencies.
set -euo pipefail
cd "$(dirname "$0")"
SDK="${ANDROID_HOME:-/opt/android-sdk}"
BT="$SDK/build-tools/37.0.0"
JAR="$SDK/platforms/android-37.0/android.jar"
OUT=build
rm -rf -- "${OUT:?}"; mkdir -p "$OUT/classes" "$OUT/dex" "$OUT/res"
javac --release 17 -Xlint:-options -cp "$JAR" -d "$OUT/classes" $(find src -name '*.java')
"$BT/d8" --release --min-api 33 --lib "$JAR" --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')
aapt2 compile --dir res -o "$OUT/res/res.zip"
aapt2 link -A assets -I "$JAR" --manifest AndroidManifest.xml -o "$OUT/unsigned.apk" "$OUT/res/res.zip"
(cd "$OUT/dex" && zip -q ../unsigned.apk classes.dex)
zipalign -f -p 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"
# The key and its password stay out of git. Without them, make a new key (it can't update an app signed with another).
if [[ ! -f keystore.properties ]]; then
  [[ ! -e signing.keystore ]] || { echo "signing.keystore is here but keystore.properties is missing" >&2; exit 1; }
  (umask 077
   printf 'storeFile=signing.keystore\nstorePassword=%s\nkeyAlias=app\n' "$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" \
     > keystore.properties)
fi
prop() { sed -n "s/^$1=//p" keystore.properties; }
STORE="$(prop storeFile)"
KS_PASS="$(prop storePassword)"
export KS_PASS
if [[ ! -f "$STORE" ]]; then
  (umask 077
   keytool -genkeypair -keystore "$STORE" -storepass:env KS_PASS -alias "$(prop keyAlias)" \
     -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Claude Launcher" >/dev/null)
fi
"$BT/apksigner" sign --ks "$STORE" --ks-pass env:KS_PASS --ks-key-alias "$(prop keyAlias)" \
  --out claude-launcher.apk "$OUT/aligned.apk"
echo "Built: $(pwd)/claude-launcher.apk"
