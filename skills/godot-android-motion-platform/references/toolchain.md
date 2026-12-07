# Toolchain: Godot 4.x → Android APK from a Mac (headless-friendly)

Worked example: Godot 4.7.2 stable on macOS (Apple Silicon), PolyDock. Versions move with every
Godot release: always read them from the export template, never from memory.

## 1. Install

```sh
brew install --cask godot              # CLI: godot  (4.7.2 at the time)
brew install openjdk@17                # Godot 4.7's Gradle/AGP need JDK 17
# Android SDK: Android Studio's SDK Manager or cmdline-tools → ~/Library/Android/sdk
#   platform-tools, platforms;android-<compileSdk>, build-tools;<version from config.gradle>
echo 'export ANDROID_HOME="$HOME/Library/Android/sdk"; export PATH="$ANDROID_HOME/platform-tools:$PATH"' >> ~/.zshrc
```

PolyDock's SDK: platforms 35 + 37, build-tools 34 + 36, platform-tools; Python 3 for `tools/`.

## 2. Export templates (verify the checksum)

1. Download `Godot_v<ver>-stable_export_templates.tpz` and `SHA512-SUMS.txt` from the same
   GitHub release.
2. `shasum -a 512 Godot_v*_export_templates.tpz` and compare with the line in `SHA512-SUMS.txt`.
3. Unzip; move the `templates/` contents to
   `~/Library/Application Support/Godot/export_templates/<ver>.stable/` (e.g. `4.7.2.stable`).
   It must contain `android_source.zip`, `android_debug.apk`, `android_release.apk`, `version.txt`.

## 3. Match the Gradle stack to the template

Open `android_source.zip` → `config.gradle` (and `build.gradle`) and copy its versions into your
plugin project. For Godot 4.7.2:

| Item | Version |
| --- | --- |
| Android Gradle Plugin | 8.6.1 |
| Kotlin | 2.1.21 |
| Gradle wrapper | 8.11.1 |
| compileSdk / target | 36 |
| JDK | 17 (`sourceCompatibility`/`jvmTarget` 17) |
| Godot library for the plugin | `compileOnly("org.godotengine:godot:4.7.2.stable")` (Maven Central) |

Mismatched AGP/Kotlin between the plugin AAR and the build template is the most common
"export works in the editor but the Gradle build fails" cause. Re-check after every Godot upgrade.

## 4. Editor settings (headless export reads them)

Godot Editor → Editor Settings → Export → Android:
- `Android SDK Path` = `~/Library/Android/sdk`
- `Java SDK Path` = `/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home`
- `Debug Keystore` / user / password (below)

They live in `~/Library/Application Support/Godot/editor_settings-4.7.tres`; set them once in the
GUI, then headless exports work. Godot 4 also reads `GODOT_ANDROID_KEYSTORE_DEBUG_PATH`,
`GODOT_ANDROID_KEYSTORE_DEBUG_USER`, `GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD` (and `_RELEASE_`)
from the environment, handy on CI.

## 5. Debug keystore

```sh
mkdir -p ~/Library/Application\ Support/Godot/keystores
keytool -genkeypair -v -keystore ~/Library/Application\ Support/Godot/keystores/debug.keystore \
  -storepass android -alias androiddebugkey -keypass android -keyalg RSA -validity 9999 \
  -dname "CN=Android Debug,O=Android,C=US"
```

## 6. Android build template (the headless hang)

A Gradle build (`gradle_build/use_gradle_build=true`) is required for v2 plugins (AARs). The
editor's *Project → Install Android Build Template* creates `app/android/`. Headless,
`godot --headless --install-android-build-template` **hangs** in 4.7.2. Do it by hand:

```sh
TPL="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable"
mkdir -p app/android/build
unzip -q "$TPL/android_source.zip" -d app/android/build
printf '4.7.2.stable' > app/android/.build_version
touch app/android/build/.gdignore          # keep Godot from importing the Gradle tree
```

Gitignore `app/android/build/`; document the three lines in `docs/guides/dev-setup.md` so a fresh
clone can rebuild. If `.build_version` doesn't match the editor version, export refuses to run.

## 7. Export preset (`app/export_presets.cfg`, the parts that matter)

```ini
[preset.0]
name="Android Debug"
platform="Android"
runnable=true
include_filter="*.json"            ; cartridge.json etc. are not resources: exported only if listed
export_path="../build/<app>-debug.apk"

[preset.0.options]
gradle_build/use_gradle_build=true
shader_baker/enabled=true           ; needs a windowed export run to bake (see perf runbook)
architectures/arm64-v8a=true        ; arm64 only: smaller, faster builds
architectures/armeabi-v7a=false
package/unique_name="dev.<org>.<app>"
package/signed=true
screen/immersive_mode=true
```

Permissions come from the plugin's `AndroidManifest.xml` (merged by Gradle), not the preset.

`project.godot` essentials for this kind of app:

```ini
[application]
run/main_scene="res://debug/boot/boot.tscn"     ; boot picker during development
config/features=PackedStringArray("4.7", "Mobile")
[display]
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"
window/handheld/orientation=6                   ; sensor: host landscape, phone portrait set in code
[editor_plugins]
enabled=PackedStringArray("res://addons/<plugin>/plugin.cfg")
[rendering]
renderer/rendering_method="mobile"
textures/vram_compression/import_etc2_astc=true
```

Each role sets its own orientation at runtime: controller
`DisplayServer.screen_set_orientation(DisplayServer.SCREEN_PORTRAIT)` +
`get_window().content_scale_size = Vector2i(720, 1280)`; host stays landscape 1280×720.

## 8. Build the plugin, export, install

```sh
cd android-plugin && JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home ./gradlew :plugin:assemble
# a Copy task finalizes assemble: AARs → app/addons/<plugin>/bin/<name>-{debug,release}.aar
cd .. && godot --headless --path app --import                 # registers new class_names
godot --headless --path app --export-debug "Android Debug"    # → build/<app>-debug.apk
adb -s <serial> install -r build/<app>-debug.apk
```

First export from a clean clone, following only the docs, is part of "done" for this stage.

## 9. Smoke APK first

Before any feature: an APK whose boot scene shows `OS.get_model_name()`, local IPs
(`IP.get_local_addresses()`) and `Engine.has_singleton("<Plugin>")`, installed on the host and one
phone. It proves SDK paths, keystore, template, plugin packaging and install permissions in one go;
every later failure is then about your code.

## 10. Release signing and store builds

PolyDock status (v0.7.0): only the debug keystore and one `Android Debug` preset exist; the owner
side-loads debug-signed APKs. That is fine for the family LAN, not for anything public. Checklist
before the first release build:

- [ ] **Release keystore**, created once, never committed, backed up outside the repo (losing it
  means you can never update the app under the same package id; with Play App Signing the upload
  key can be reset, the app-signing key cannot):
  `keytool -genkeypair -v -keystore <safe>/release.keystore -alias <alias> -keyalg RSA -keysize 2048 -validity 10000`.
- [ ] Credentials through the environment, not the preset file:
  `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER`, `_PASSWORD`. `export_presets.cfg` is committed;
  keep `keystore/release*` empty in it (Godot 4 keeps preset secrets in the gitignored `.godot/export_credentials.cfg`).
- [ ] A separate **`Android Release` preset** (same `package/unique_name`, `include_filter="*.json"`,
  plugin enabled, `shader_baker/enabled=true`, debug-only boot buttons and probe scenes excluded).
- [ ] **`version/code`** (integer) incremented on every build you hand out or upload; stores
  reject a repeated code and Android refuses to downgrade. **`version/name`** = the shipped semver
  (`0.7.0`); bump it in the same `release(<game>)` commit as `cartridge.json` and the CHANGELOG.
- [ ] Format: **AAB** for Google Play (`gradle_build/export_format` = AAB, Gradle build required),
  APK for side-loading. Export with `godot --path app --export-release "Android Release" build/<app>.aab`
  from a **windowed** session (the shader baker does not run headless).
- [ ] Check the store's current target-API requirement against the template's `config.gradle`
  before upgrading Godot, and test the release build on the real host + a phone (release builds
  strip debug-only code paths; verify the plugin singleton still loads).
- [ ] Record the signing decision (who holds the key, where it is backed up) as an ADR.
