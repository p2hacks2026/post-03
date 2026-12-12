#!/bin/sh
set -eu

[ "${PLATFORM_NAME:-}" = macosx ] || exit 0
source_dir="$SRCROOT/../prototypes/mediapipe-blink"
destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/MediaPipe"
mkdir -p "$destination"
nested_entitlements="${SCRIPT_OUTPUT_FILE_0:-}"
if [ -z "${SCRIPT_OUTPUT_FILE_0:-}" ]; then
    nested_entitlements="$TEMP_DIR/mediapipe-runtime.entitlements"
fi
cat > "$nested_entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
</dict></plist>
PLIST

for architecture in $ARCHS; do
    runtime=$(BLINK_PYTHON_ARCH="$architecture" /bin/sh "$source_dir/xcode_service.sh" prepare)
    target="$destination/$architecture"
    mkdir -p "$target"
    # Package files are copied before signing so the shared runtime cache stays intact.
    /usr/bin/rsync -a --delete --exclude '__pycache__' --exclude '*.pyc' "$runtime/" "$target/"
    /bin/cp "$source_dir/blink_service.py" "$source_dir/blink_preview.py" "$target/"

    if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
        identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
        /usr/bin/find "$target" -type f \( -name '*.so' -o -name '*.dylib' -o -path '*/python/bin/*' \) \
            -exec /bin/sh -ec '
                identity=$1
                entitlements=$2
                shift 2
                for file do
                    case "$(/usr/bin/file -b "$file")" in
                        *Mach-O*) if [ "$identity" = - ]; then
                            /usr/bin/codesign --force --timestamp=none --sign - "$file"
                        elif [ "${file#*/python/bin/}" != "$file" ]; then
                            /usr/bin/codesign --force --options runtime --entitlements "$entitlements" --sign "$identity" "$file"
                        else
                            /usr/bin/codesign --force --options runtime --sign "$identity" "$file"
                        fi ;;
                    esac
                done
            ' sign "$identity" "$nested_entitlements" {} +
    fi
done
