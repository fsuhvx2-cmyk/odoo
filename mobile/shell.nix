{ pkgs ? import <nixpkgs> {
    config = {
      allowUnfree = true;
      android_sdk.accept_license = true;
    };
  }
}:

# Dev shell for Vallheim Flutter + Android (same androidenv as platform/work/ynmm).
# Usage: nix-shell
# Then: cd vallheim_app && write_local_properties && flutter build apk --release

let
  androidComposition = pkgs.androidenv.composeAndroidPackages {
    abiVersions = [ "armeabi-v7a" "arm64-v8a" ];
    platformVersions = [ "33" "34" "35" "36" ];
    buildToolsVersions = [ "30.0.3" "34.0.0" "35.0.0" ];
    cmakeVersions = [ "3.22.1" ];
    includeEmulator = false;
    includeSources = false;
    includeSystemImages = false;
    includeNDK = true;
    ndkVersions = [ "28.2.13676358" ];
  };

  androidSdk = androidComposition.androidsdk;
  projectRoot = toString ./.;
in
pkgs.mkShell {
  name = "vallheim-flutter-env";

  buildInputs = with pkgs; [
    flutter
    git
    jdk17
    androidSdk
    pkg-config
    gcc
    gnumake
    zip
    unzip
    gtk3
    glib
  ];

  shellHook = ''
    export ANDROID_HOME="${androidSdk}/libexec/android-sdk"
    export ANDROID_SDK_ROOT="${androidSdk}/libexec/android-sdk"
    export JAVA_HOME="${pkgs.jdk17}"
    export GRADLE_OPTS="-Dorg.gradle.java.home=${pkgs.jdk17}"
    export PUB_CACHE="''${PUB_CACHE:-$HOME/.pub-cache}"

    write_local_properties() {
      local app_dir="''${1:-${projectRoot}/vallheim_app}"
      local flutter_sdk
      flutter_sdk="$(dirname "$(dirname "$(command -v flutter)")")"
      mkdir -p "$app_dir/android"
      cat > "$app_dir/android/local.properties" <<EOF
sdk.dir=$ANDROID_HOME
flutter.sdk=$flutter_sdk
EOF
    }

    clean_flutter_android() {
      local app_dir="''${1:-${projectRoot}/vallheim_app}"
      rm -rf \
        "$app_dir/build" \
        "$app_dir/.dart_tool" \
        "$app_dir/android/.gradle" \
        "$app_dir/android/app/build" \
        "$app_dir/android/.kotlin"
    }

    echo "========================================="
    echo "Vallheim Flutter env (Android SDK + Flutter)."
    echo "  write_local_properties"
    echo "  clean_flutter_android"
    echo "  ./build_apk.sh"
    echo "========================================="
  '';
}
