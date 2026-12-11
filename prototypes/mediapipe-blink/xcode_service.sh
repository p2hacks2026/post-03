#!/bin/sh
# 開発用。Xcodeが起動したサービスだけを停止する。
set -eu

directory=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
service="$directory/blink_service.py"
cache="${BLINK_MEDIAPIPE_CACHE:-$directory/.cache}"
requirements_hash=$(/usr/bin/shasum -a 256 "$directory/requirements.txt")
arch=${BLINK_PYTHON_ARCH:-$(/usr/bin/uname -m)}
runtime="$cache/xcode-python-3.14.10-20261124-$arch-${requirements_hash%% *}"
python="$runtime/python/bin/python3"
model="$runtime/face_landmarker.task"
pid_file="$cache/meyasume-xcode.pid"
log_file="$cache/meyasume-xcode.log"

prepare_runtime() {
    if [ -x "$python" ] && [ -r "$model" ]; then return; fi

    case "$arch" in
        arm64)
            platform=aarch64
            python_sha=81fca81fcc8a715288fd12286b66bbdaaf4a0db6818bc91826ddbcffae2ac2cf
            ;;
        x86_64)
            platform=x86_64
            python_sha=8198777467d9d3900417dc1cfd9d512956deaebabe293d08aea5cfa5c70d6957
            ;;
        *) printf '%s\n' "未対応のMacアーキテクチャです: $arch" >&2; return 1 ;;
    esac

    (
        stage=$(/usr/bin/mktemp -d "$cache/runtime.XXXXXX")
        trap '/bin/rm -rf "$stage"' EXIT
        archive="cpython-3.14.10%2B20261124-$platform-apple-darwin-install_only_stripped.tar.gz"
        /usr/bin/curl -fL --retry 2 "https://github.com/astral-sh/python-build-standalone/releases/download/20261124/$archive" -o "$stage/python.tar.gz"
        printf '%s  %s\n' "$python_sha" "$stage/python.tar.gz" | /usr/bin/shasum -a 256 -c -
        /usr/bin/tar -xzf "$stage/python.tar.gz" -C "$stage"
        /bin/rm "$stage/python.tar.gz"
        "$stage/python/bin/python3" -I -m pip --isolated install --disable-pip-version-check --only-binary=:all: \
            --target "$stage/packages" -r "$directory/requirements.txt"
        /usr/bin/curl -fL --retry 2 "https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task" -o "$stage/face_landmarker.task"
        printf '%s  %s\n' 64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff "$stage/face_landmarker.task" | /usr/bin/shasum -a 256 -c -
        # 完成した環境だけを公開する。同時に準備した起動があれば最初の結果を使う。
        "$stage/python/bin/python3" -I -c '
import errno, os, sys
try:
    os.rename(sys.argv[1], sys.argv[2])
except OSError as error:
    if error.errno not in (errno.EEXIST, errno.ENOTEMPTY):
        raise
' "$stage" "$runtime"
    )
}
managed_pid() {
    [ -r "$pid_file" ] || return 1
    read -r pid < "$pid_file" || return 1
    case "$pid" in ''|*[!0-9]*) return 1 ;; esac
    command=$(/bin/ps -p "$pid" -o command=) || return 1
    case "$command" in
        *"$service --model $model") printf '%s\n' "$pid" ;;
        *) return 1 ;;
    esac
}

case "${1:-}" in
    prepare)
        /bin/mkdir -p "$cache"
        prepare_runtime >&2
        printf '%s\n' "$runtime"
        ;;
    start)
        /bin/mkdir -p "$cache"
        if managed_pid >/dev/null; then exit 0; fi
        if [ ! -x "$python" ] || [ ! -r "$model" ]; then
            printf '%s\n' "瞬き計測環境を準備中: $cache/setup.log"
            prepare_runtime > "$cache/setup.log" 2>&1
        fi

        # Xcodeの実行アクションが終わっても、標準入出力を閉じた子プロセスは動き続ける。
        /usr/bin/nohup /usr/bin/env PYTHONPATH="$runtime/packages" PYTHONNOUSERSITE=1 MPLCONFIGDIR="$cache/matplotlib" "$python" "$service" --model "$model" > "$log_file" 2>&1 </dev/null &
        pid=$!
        printf '%s\n' "$pid" > "$pid_file"

        # モデルの初期化とポートの確保が済んでからアプリを起動する。
        for _ in $(/usr/bin/jot 60); do
            if ! kill -0 "$pid" 2>/dev/null; then break; fi
            if /usr/bin/grep -q 'MediaPipe 起動済み' "$log_file"; then exit 0; fi
            sleep 0.5
        done
        kill "$pid" 2>/dev/null || true
        rm -f "$pid_file"
        printf '%s\n' "MediaPipeの起動に失敗しました: $log_file" >&2
        exit 1
        ;;
    stop)
        if pid=$(managed_pid); then kill "$pid" 2>/dev/null || true; fi
        rm -f "$pid_file"
        ;;
    *) exit 2 ;;
esac
