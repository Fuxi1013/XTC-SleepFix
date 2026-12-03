#!/usr/bin/env bash
# Build XTC SleepFix APK without Gradle.
# Requires: JDK 11+, Android SDK Build-Tools, Android platform android.jar.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/build_out"

# ---- locate JDK ----
if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/javac" ]; then
  JAVA="$JAVA_HOME/bin"
else
  JAVA="$(dirname "$(command -v javac)")"
fi

# ---- locate Android SDK ----
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
BT="$(ls -d "$SDK"/build-tools/* 2>/dev/null | sort -V | tail -1)"
[ -n "$BT" ] || { echo "build-tools not found under $SDK"; exit 1; }

AJ="$SDK/platforms/android-30/android.jar"
if [ ! -f "$AJ" ]; then
  AJ="$(ls "$SDK"/platforms/*/android.jar 2>/dev/null | head -1)"
fi
[ -f "$AJ" ] || { echo "android.jar not found under $SDK"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/stubs" "$OUT/obj" "$OUT/dex" "$ROOT/dist"

echo '== javac stubs'
mapfile -t STUBS < <(find "$ROOT/stubs" -name '*.java')
"$JAVA/javac" --release 11 -d "$OUT/stubs" "${STUBS[@]}"

echo '== javac hook'
mapfile -t HOOKS < <(find "$ROOT/app/src/main/java" -name '*.java')
"$JAVA/javac" --release 11 -cp "$OUT/stubs" -d "$OUT/obj" "${HOOKS[@]}"

echo '== d8'
mapfile -t CLASSES < <(find "$OUT/obj" -name '*.class')
"$BT/d8" --release --min-api 30 --lib "$AJ" --classpath "$OUT/stubs" --output "$OUT/dex" "${CLASSES[@]}"

echo '== aapt2 link'
"$BT/aapt2" link -o "$OUT/base.apk" -I "$AJ" \
  --manifest "$ROOT/app/src/main/AndroidManifest.xml" \
  -A "$ROOT/app/src/main/assets" \
  --min-sdk-version 30 --target-sdk-version 30

echo '== add classes.dex'
python3 - "$OUT/base.apk" "$OUT/unsigned.apk" "$OUT/dex/classes.dex" <<'PY'
import sys, shutil, zipfile
shutil.copy(sys.argv[1], sys.argv[2])
with zipfile.ZipFile(sys.argv[2], 'a', zipfile.ZIP_DEFLATED) as z:
    z.write(sys.argv[3], 'classes.dex')
PY

echo '== zipalign'
"$BT/zipalign" -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

echo '== keystore'
mkdir -p "$ROOT/keystore"
KS="$ROOT/keystore/debug.keystore"
if [ ! -f "$KS" ]; then
  "$JAVA/keytool" -genkeypair -keystore "$KS" -alias debug -keyalg RSA -keysize 2048 \
    -validity 10000 -storepass android -keypass android \
    -dname "CN=Fuxi,OU=Dev,O=XTC,L=CN,ST=CN,C=CN" >/dev/null 2>&1
fi

echo '== apksigner'
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
  --out "$OUT/XTCSleepFix.apk" "$OUT/aligned.apk"

cp -f "$OUT/XTCSleepFix.apk" "$ROOT/dist/XTCSleepFix.apk"
echo
echo "built: $OUT/XTCSleepFix.apk"
