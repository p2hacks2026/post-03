#!/bin/sh
set -eu

[ "${PLATFORM_NAME:-}" = macosx ] || exit 0
source_dir="$SRCROOT/../prototypes/mediapipe-blink"
destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/MediaPipe"
mkdir -p "$destination"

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
                shift
                for file do
                    case "$(/usr/bin/file -b "$file")" in
                        *Mach-O*) if [ "$identity" = - ]; then
                            /usr/bin/codesign --force --timestamp=none --sign - "$file"
                        else
                            /usr/bin/codesign --force --options runtime --sign "$identity" "$file"
                        fi ;;
                    esac
                done
            ' sign "$identity" {} +
    fi
done
