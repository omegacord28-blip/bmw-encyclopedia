#!/usr/bin/env bash
# Builds a debug-signed arm64 APK:  tools/build_apk.sh [output.apk]
# Needs: JDK 17+, Android SDK (ANDROID_HOME with platform-tools, build-tools;34.0.0, platforms;android-34).
# Godot 4.3 and its export templates are downloaded automatically when missing.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-build/island-shooter.apk}"
GODOT_VER="4.3-stable"
GODOT_TPL_DIR="$HOME/.local/share/godot/export_templates/4.3.stable"
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/android}}"
JAVA_HOME_DIR="${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}"

if ! command -v godot >/dev/null 2>&1; then
  mkdir -p .tools && cd .tools
  curl -sL -o godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VER}/Godot_v${GODOT_VER}_linux.x86_64.zip"
  unzip -qo godot.zip && chmod +x "Godot_v${GODOT_VER}_linux.x86_64"
  export PATH="$PWD:$PATH"; ln -sf "Godot_v${GODOT_VER}_linux.x86_64" godot
  cd ..
fi
if [ ! -f "$GODOT_TPL_DIR/android_debug.apk" ]; then
  mkdir -p .tools "$GODOT_TPL_DIR" && curl -sL -o .tools/tpl.tpz "https://github.com/godotengine/godot/releases/download/${GODOT_VER}/Godot_v${GODOT_VER}_export_templates.tpz"
  unzip -qo .tools/tpl.tpz -d .tools/tpl && cp -r .tools/tpl/templates/* "$GODOT_TPL_DIR/"
fi
KS="$HOME/.android/debug.keystore"
if [ ! -f "$KS" ]; then
  mkdir -p "$HOME/.android"
  keytool -genkeypair -keystore "$KS" -alias androiddebugkey -storepass android -keypass android \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
mkdir -p "$HOME/.config/godot"
cat > "$HOME/.config/godot/editor_settings-4.3.tres" <<SETTINGS
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$ANDROID_HOME"
export/android/java_sdk_path = "$JAVA_HOME_DIR"
export/android/debug_keystore = "$KS"
export/android/debug_keystore_user = "androiddebugkey"
export/android/debug_keystore_pass = "android"
SETTINGS

mkdir -p "$(dirname "$OUT")"
godot --headless --import || true
godot --headless --export-debug "Android" "$OUT"
ls -la "$OUT"
