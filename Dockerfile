
FROM python:3.11-slim

WORKDIR /app

# 固定 rclone 版本
ARG RCLONE_VERSION=1.76.0

# 复制项目文件
COPY . /app

# 安装系统依赖
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        curl \
        ca-certificates \
        gnupg \
        ffmpeg \
        tzdata \
        unzip && \
    # 安装 Node.js 20
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash - && \
    apt-get install -y --no-install-recommends nodejs && \
    # 安装官方 rclone ARM64 版本
    curl -fsSLO https://downloads.rclone.org/v${RCLONE_VERSION}/rclone-v${RCLONE_VERSION}-linux-arm64.zip && \
    unzip rclone-v${RCLONE_VERSION}-linux-arm64.zip && \
    install -m 755 rclone-v${RCLONE_VERSION}-linux-arm64/rclone /usr/bin/rclone && \
    rm -rf rclone-v${RCLONE_VERSION}-linux-arm64* && \
    # 设置时区
    ln -snf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
    echo Asia/Shanghai > /etc/timezone && \
    # 清理缓存
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# 安装 Python 依赖
RUN pip install --no-cache-dir -r requirements.txt

CMD ["python", "main.py"]
