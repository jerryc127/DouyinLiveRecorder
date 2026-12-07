#!/bin/bash
# 錄製完成後自動上傳到 OneDrive（透過 rclone）
#
# 使用前：
#   1. 安裝 rclone 並執行 rclone config，新增一個 type = onedrive 的遠端
#   2. 若遠端名稱不是 onedrive，設定環境變數 RCLONE_REMOTE（例如 RCLONE_REMOTE=myw）
#   3. 可選：用 RCLONE_ONEDRIVE_DIR 指定雲端資料夾名稱，預設 DouyinLiveRecorder
#   4. 執行 config/config.ini 的「自定義腳本執行命令」填入：
#        bash /app/upload_to_onedrive.sh

set -u

log_file="/app/logs/upload_to_onedrive.log"
mkdir -p "$(dirname "$log_file")"
exec >>"$log_file" 2>&1
echo "[$(date '+%Y-%m-%d %H:%M:%S')] 腳本啟動，參數數量=$#"

if [ "$#" -lt 2 ]; then
    echo "用法: $0 <record_name> <file_path> [save_type]" >&2
    exit 2
fi

record_name="$1"
file_path="$2"
remote_name="${RCLONE_REMOTE:-onedrive}"
remote_dir="${remote_name}:${RCLONE_ONEDRIVE_DIR:-DouyinLiveRecorder}"
save_type="${3:-}"
split_option="${4:-}"
convert_option="${5:-}"
echo "[$(date '+%Y-%m-%d %H:%M:%S')] record_name=$record_name file_path=$file_path save_type=$save_type $split_option $convert_option"

if [[ "$file_path" == *"%03d"* && ! -e "${file_path//%03d/*}" ]]; then
    converted_file_path="${file_path%.*}.mp4"
    if compgen -G "${converted_file_path//%03d/*}" >/dev/null 2>&1; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] 找不到原始分段檔，改用轉檔後檔案：$converted_file_path"
        file_path="$converted_file_path"
    elif [[ "$convert_option" == "converts_to_mp4:True" ]]; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] 已啟用 MP4 轉檔，但找不到 MP4 分段檔，停止上傳 TS：$file_path" >&2
        exit 1
    fi
fi

if ! command -v rclone >/dev/null 2>&1; then
    echo "找不到 rclone，請先安裝並執行 rclone config" >&2
    exit 1
fi
echo "[$(date '+%Y-%m-%d %H:%M:%S')] rclone=$(command -v rclone)"

files=()
if [[ "$file_path" == *"%03d"* ]]; then
    glob_pattern="${file_path//%03d/*}"
    while IFS= read -r matched_file; do
        files+=("$matched_file")
    done < <(compgen -G "$glob_pattern" || true)
else
    files=("$file_path")
fi

if [ "${#files[@]}" -eq 0 ]; then
    echo "找不到要上傳的檔案：$file_path" >&2
    exit 1
fi
echo "[$(date '+%Y-%m-%d %H:%M:%S')] 待上傳檔案數量=${#files[@]}"

for upload_file in "${files[@]}"; do
    if [ ! -s "$upload_file" ]; then
        echo "略過不存在或空白檔案：$upload_file" >&2
        continue
    fi

    echo "[$(date '+%Y-%m-%d %H:%M:%S')] 開始上傳：$upload_file"
    rclone copyto "$upload_file" \
        "$remote_dir/$(basename "$upload_file")" \
        --transfers 1 \
        --checkers 4 \
        --multi-thread-streams 4 \
        --retries 3 \
        --low-level-retries 10 \
        --log-file=/app/logs/rclone.log \
        --log-level=INFO

    if [ "$?" -ne 0 ]; then
        echo "上傳失敗：$upload_file" >&2
        exit 1
    fi
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] rclone 上傳成功：$upload_file"

    if rm -f "$upload_file"; then
        echo "已刪除本機檔案：$upload_file"
    else
        echo "OneDrive 上傳成功，但刪除本機檔案失敗：$upload_file" >&2
        exit 1
    fi

done

echo "OneDrive 上傳完成：$remote_dir"
