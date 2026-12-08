
#!/usr/bin/env bash
# DouyinLiveRecorder 錄製完成後自動上傳 OneDrive
# 上傳成功且驗證遠端檔案大小一致後，才刪除本機檔案。

set -uo pipefail

LOG_DIR="/app/logs"
LOG_FILE="$LOG_DIR/upload_to_onedrive.log"
RCLONE_LOG="$LOG_DIR/rclone.log"

mkdir -p "$LOG_DIR"
exec >>"$LOG_FILE" 2>&1

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

log "腳本啟動，參數數量=$#"

if [[ "$#" -lt 2 ]]; then
    log "用法: $0 <record_name> <file_path> [save_type]"
    exit 2
fi

record_name="$1"
file_path="$2"
save_type="${3:-}"
split_option="${4:-}"
convert_option="${5:-}"

remote_name="${RCLONE_REMOTE:-onedrive}"
remote_dir="${remote_name}:${RCLONE_ONEDRIVE_DIR:-DouyinLiveRecorder}"

# 可透過環境變數調整
TRANSFERS="${RCLONE_TRANSFERS:-1}"
CHECKERS="${RCLONE_CHECKERS:-4}"
CHUNK_SIZE="${RCLONE_ONEDRIVE_CHUNK_SIZE:-40M}"
RETRIES="${RCLONE_RETRIES:-5}"
LOW_LEVEL_RETRIES="${RCLONE_LOW_LEVEL_RETRIES:-10}"
MULTI_THREAD_STREAMS="${RCLONE_MULTI_THREAD_STREAMS:-4}"

log "record_name=$record_name"
log "file_path=$file_path"
log "save_type=$save_type"
log "split_option=$split_option"
log "convert_option=$convert_option"
log "remote=$remote_dir"

# 檢查 rclone
if ! command -v rclone >/dev/null 2>&1; then
    log "ERROR: 找不到 rclone"
    exit 1
fi

log "rclone=$(command -v rclone)"
rclone version | head -n 1

# 檢查分段錄製檔案及轉檔後的 MP4
if [[ "$file_path" == *"%03d"* ]]; then
    glob_pattern="${file_path//%03d/*}"

    if ! compgen -G "$glob_pattern" >/dev/null 2>&1; then
        converted_file_path="${file_path%.*}.mp4"
        converted_glob="${converted_file_path//%03d/*}"

        if compgen -G "$converted_glob" >/dev/null 2>&1; then
            log "找不到原始分段檔，改用 MP4：$converted_file_path"
            file_path="$converted_file_path"

        elif [[ "$convert_option" == "converts_to_mp4:True" ]]; then
            log "ERROR: MP4 轉檔已啟用，但找不到 MP4 分段檔"
            exit 1
        fi
    fi
fi

# 收集待上傳檔案
files=()

if [[ "$file_path" == *"%03d"* ]]; then
    glob_pattern="${file_path//%03d/*}"
    mapfile -t files < <(compgen -G "$glob_pattern" || true)
else
    files=("$file_path")
fi

if [[ "${#files[@]}" -eq 0 ]]; then
    log "ERROR: 找不到待上傳檔案：$file_path"
    exit 1
fi

log "待上傳檔案數量=${#files[@]}"

uploaded_count=0

for upload_file in "${files[@]}"; do

    if [[ ! -s "$upload_file" ]]; then
        log "WARNING: 檔案不存在或為空，跳過：$upload_file"
        continue
    fi

    filename="$(basename "$upload_file")"
    remote_path="$remote_dir/$filename"
    local_size="$(stat -c '%s' "$upload_file")"

    log "========================================"
    log "開始上傳：$upload_file"
    log "檔案大小：$local_size bytes"
    log "目標位置：$remote_path"

    start_time=$(date +%s)

    # 執行上傳
    if ! rclone copyto "$upload_file" "$remote_path" \
        --transfers "$TRANSFERS" \
        --checkers "$CHECKERS" \
        --onedrive-chunk-size "$CHUNK_SIZE" \
        --retries "$RETRIES" \
        --low-level-retries "$LOW_LEVEL_RETRIES" \
        --multi-thread-streams "$MULTI_THREAD_STREAMS" \
        --stats 30s \
        --log-file="$RCLONE_LOG" \
        --log-level INFO; then

        log "ERROR: rclone 上傳失敗，保留本機檔案：$upload_file"
        exit 1
    fi

    elapsed=$(($(date +%s) - start_time))

    log "rclone 回報上傳成功，耗時 ${elapsed} 秒"
    
    # 驗證 OneDrive 遠端檔案
    if ! remote_info=$(rclone lsjson \
        --stat \
        --no-mimetype \
        --no-modtime \
        "$remote_path"); then

        log "ERROR: 無法確認 OneDrive 遠端檔案，保留本機檔案"
        exit 1
    fi

    remote_size=$(printf '%s' "$remote_info" | python -c \
        'import json,sys; print(json.load(sys.stdin)["Size"])') || {
        log "ERROR: 無法解析遠端檔案資訊，保留本機檔案"
        exit 1
    }

    log "本機大小：$local_size bytes"
    log "遠端大小：$remote_size bytes"

    if [[ "$local_size" != "$remote_size" ]]; then
        log "ERROR: 本機與遠端檔案大小不一致，保留本機檔案"
        exit 1
    fi

    log "遠端檔案驗證成功"

    # 驗證成功後才刪除本機檔案
    if rm -- "$upload_file"; then
        log "已刪除本機檔案：$upload_file"
    else
        log "ERROR: OneDrive 上傳成功，但本機檔案刪除失敗"
        exit 1
    fi

    uploaded_count=$((uploaded_count + 1))

done

if [[ "$uploaded_count" -eq 0 ]]; then
    log "ERROR: 沒有任何有效檔案完成上傳"
    exit 1
fi

log "========================================"
log "OneDrive 上傳全部完成"
log "成功檔案數量：$uploaded_count"
log "目標資料夾：$remote_dir"
