# HUSTOJ Alpine — 最小化 Docker 镜像
# 基于 Alpine 3.21 的单容器方案（Nginx + PHP-FPM + MariaDB + judged）
# License: GPL-2.0 (继承自 HUSTOJ)

# ============================================================
# Stage 1: Builder — 编译 judged 和 judge_client
# ============================================================
FROM alpine:3.21 AS builder

ARG HTTP_PROXY
ARG HTTPS_PROXY
ARG http_proxy
ARG https_proxy

RUN apk add --no-cache \
    build-base \
    mariadb-connector-c-dev \
    git

# mariadb-connector-c-dev already provides libmysqlclient.so; make sure
# /usr/lib/mariadb/ has a copy for the linker search paths in the Makefile
RUN mkdir -p /usr/lib/mariadb && \
    ln -s /usr/lib/libmariadb.so /usr/lib/mariadb/libmysqlclient.so

WORKDIR /tmp
RUN git clone --depth 1 https://github.com/zhblue/hustoj.git hustoj

# 编译 judged
WORKDIR /tmp/hustoj/trunk/core/judged
RUN g++ -Wall -c -DOJ_USE_MYSQL \
    -I/usr/include/mysql \
    judged.cc && \
    g++ -Wall -o judged judged.o -L/usr/lib -lmysqlclient && \
    cp judged /usr/local/bin/

# 编译 judge_client (需要补丁: musl 不支持 stdin=freopen, basename 需 GNU_SOURCE)
WORKDIR /tmp/hustoj/trunk/core/judge_client
RUN sed -i \
    -e '1i#define _GNU_SOURCE' \
    -e '1i#include <libgen.h>' \
    -e 's/stdin=freopen/freopen/g' \
    -e 's/stdout=freopen/freopen/g' \
    -e 's/stderr=freopen/freopen/g' \
    judge_client.cc && \
    g++ -Wall -c -DOJ_USE_MYSQL -D_GNU_SOURCE \
    -I/usr/include/mysql \
    judge_client.cc && \
    g++ -Wall -o judge_client judge_client.o -L/usr/lib -lmysqlclient && \
    cp judge_client /usr/local/bin/

# ============================================================
# Stage 2: Runtime — 最小运行环境
# ============================================================
FROM alpine:3.21

ARG HTTP_PROXY
ARG HTTPS_PROXY
ARG http_proxy
ARG https_proxy

# 安装运行时依赖
RUN apk add --no-cache \
    bash \
    tzdata \
    mariadb \
    mariadb-client \
    nginx \
    php83 \
    php83-fpm \
    php83-pdo \
    php83-pdo_mysql \
    php83-mysqli \
    php83-gd \
    php83-mbstring \
    php83-xml \
    php83-zip \
    php83-session \
    php83-curl \
    mariadb-connector-c \
    mawk

# 从 builder 复制编译产物
COPY --from=builder /usr/local/bin/judged /usr/local/bin/judge_client /usr/local/bin/

# 复制 Web 源码和 DB schema
COPY --from=builder /tmp/hustoj/trunk/web /home/judge/src/web
COPY --from=builder /tmp/hustoj/trunk/install/db.sql /home/judge/src/install/db.sql
COPY --from=builder /tmp/hustoj/trunk/install/java0.policy /home/judge/etc/java0.policy

# 复制容器配置
COPY nginx.conf /etc/nginx/nginx.conf
COPY docker-entrypoint.sh /usr/local/bin/

# 创建 HUSTOJ 目录结构
RUN adduser -D -u 1536 -h /home/judge judge && \
    mkdir -p /home/judge/etc /home/judge/log && \
    mkdir -p /home/judge/run0 /home/judge/run1 /home/judge/run2 /home/judge/run3 && \
    mkdir -p /home/judge/data && \
    chown judge:judge /home/judge/run0 /home/judge/run1 /home/judge/run2 /home/judge/run3 && \
    chown nginx:nginx /home/judge/data /home/judge/src/web/upload && \
    chmod +x /usr/local/bin/docker-entrypoint.sh

# PHP config: 上传限制 + 压制警告（HUSTOJ 老代码大量未定义变量）
RUN sed -i 's/^post_max_size = .*/post_max_size = 80M/' /etc/php83/php.ini && \
    sed -i 's/^upload_max_filesize = .*/upload_max_filesize = 80M/' /etc/php83/php.ini && \
    sed -i 's/^;cgi.fix_pathinfo=1/cgi.fix_pathinfo=0/' /etc/php83/php.ini && \
    sed -i 's/^error_reporting = .*/error_reporting = E_ALL \& ~E_WARNING \& ~E_NOTICE \& ~E_DEPRECATED/' /etc/php83/php.ini

# PHP-FPM: 监听 127.0.0.1:9000 + chdir 到 web root（HUSTOJ 用相对路径）
RUN sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php83/php-fpm.d/www.conf && \
    sed -i 's|^;chdir = .*|chdir = /home/judge/src/web|' /etc/php83/php-fpm.d/www.conf

# awk 兼容处理 (judge_client 依赖)
RUN rm -f /usr/bin/awk && ln -s /usr/bin/mawk /usr/bin/awk

WORKDIR /home/judge
EXPOSE 80

VOLUME ["/data"]

ENTRYPOINT ["docker-entrypoint.sh"]
