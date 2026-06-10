#!/bin/bash
# HUSTOJ-Alpine Entrypoint
# 首次运行初始化 MariaDB + 导入数据，然后启动所有服务
set -e

MYSQL_DATA_DIR="/var/lib/mysql"
JUDGE_HOME="/home/judge"
JUDGE_ETC="${JUDGE_HOME}/etc"
WEB_ROOT="${JUDGE_HOME}/src/web"
DB_SQL="${JUDGE_HOME}/src/install/db.sql"
MYSQL_SOCKET="/run/mysqld/mysqld.sock"

# === 生成随机密码 ===
PASSWORD=$(tr -cd '[:alnum:]' < /dev/urandom | fold -w30 | head -n1)
CPU_CORES=$(grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)

# === 初始化 MariaDB（仅首次） ===
if [ ! -d "${MYSQL_DATA_DIR}/mysql" ]; then
    echo "[init] 初始化 MariaDB 数据目录..."
    mysql_install_db --user=mysql --datadir="${MYSQL_DATA_DIR}" >/dev/null 2>&1

    echo "[init] 启动 MariaDB 进行初始化..."
    mkdir -p /run/mysqld
    chown -R mysql:mysql /run/mysqld "${MYSQL_DATA_DIR}"
    mysqld --user=mysql --datadir="${MYSQL_DATA_DIR}" \
           --skip-networking --socket="${MYSQL_SOCKET}" &
    MYSQL_PID=$!

    # 等 MySQL 就绪
    for i in $(seq 30); do
        if mysql -u root --socket="${MYSQL_SOCKET}" -e "SELECT 1" >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done

    echo "[init] 创建数据库和用户..."
    mysql -u root --socket="${MYSQL_SOCKET}" <<-EOSQL
        CREATE DATABASE IF NOT EXISTS jol CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
        CREATE USER IF NOT EXISTS 'hustoj'@'localhost' IDENTIFIED BY '${PASSWORD}';
        CREATE USER IF NOT EXISTS 'hustoj'@'%' IDENTIFIED BY '${PASSWORD}';
        GRANT ALL PRIVILEGES ON jol.* TO 'hustoj'@'localhost';
        GRANT ALL PRIVILEGES ON jol.* TO 'hustoj'@'%';
        FLUSH PRIVILEGES;
EOSQL

    echo "[init] 导入数据库结构..."
    mysql -u root --socket="${MYSQL_SOCKET}" jol < "${DB_SQL}"

    echo "[init] 创建管理员账号 (admin/admin)..."
    # HUSTOJ 旧密码格式: MD5 hex (32 chars)
    ADMIN_PASS_MD5="21232f297a57a5a743894a0e4a801fc3"
    mysql -u root --socket="${MYSQL_SOCKET}" jol \
        -e "INSERT IGNORE INTO users(user_id, email, password, reg_time, nick) \
            VALUES('admin', 'admin@local', '${ADMIN_PASS_MD5}', NOW(), 'Administrator')"
    mysql -u root --socket="${MYSQL_SOCKET}" jol \
        -e "INSERT IGNORE INTO jol.privilege VALUES('admin','administrator','true','N');"

    echo "[init] 停止 MariaDB 完成初始化..."
    mysqladmin -u root --socket="${MYSQL_SOCKET}" shutdown
    wait "${MYSQL_PID}" 2>/dev/null || true
fi

# === 生成 judge.conf ===
echo "[init] 生成 judge.conf..."
cat > "${JUDGE_ETC}/judge.conf" <<-CONF
# HUSTOJ Judge Config (Alpine)
OJ_HOST_NAME=127.0.0.1
OJ_USER_NAME=hustoj
OJ_PASSWORD=${PASSWORD}
OJ_DB_NAME=jol
OJ_PORT_NUMBER=3306
OJ_RUNNING=${CPU_CORES}
OJ_SLEEP_TIME=1
OJ_TOTAL=1
OJ_MOD=0
OJ_JAVA_TIME_BONUS=2
OJ_JAVA_MEMORY_BONUS=64
OJ_JAVA_XMS=-Xms64M
OJ_JAVA_XMX=-Xmx128M
OJ_SIM_ENABLE=0
OJ_OI_MODE=0
OJ_SHM_RUN=0
OJ_USE_MAX_TIME=0
OJ_TIME_LIMIT_TO_TOTAL=1
OJ_LANG_SET=0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20
OJ_COMPILE_CHROOT=0
OJ_TURBO_MODE=0
OJ_CPU_COMPENSATION=1.0
OJ_UDP_ENABLE=1
OJ_UDP_SERVER=127.0.0.1
OJ_UDP_PORT=1536
OJ_PYTHON_FREE=0
OJ_COPY_DATA=0
OJ_USE_DOCKER=0
OJ_DEDICATED=1
CONF

# === 生成 db_info.inc.php ===
echo "[init] 生成 db_info.inc.php..."
cat > "${WEB_ROOT}/include/db_info.inc.php" <<-PHP
<?php
static \$DB_HOST="localhost";
static \$DB_NAME="jol";
static \$DB_USER="hustoj";
static \$DB_PASS="${PASSWORD}";
static \$OJ_NAME="HUSTOJ-Alpine";
static \$OJ_HOME="./";
static \$OJ_ADMIN="root@localhost";
static \$OJ_DATA="/home/judge/data";
static \$OJ_BBS=false;
static \$OJ_ONLINE=false;
static \$OJ_LANG="cn";
static \$OJ_SIM=false;
static \$OJ_VCODE=false;
static \$OJ_REG_SPEED=60;
static \$OJ_MAIL=false;
static \$OJ_MEMCACHE=false;
static \$OJ_UDP=true;
static \$OJ_UDPSERVER="127.0.0.1";
static \$OJ_UDPPORT=1536;
static \$OJ_TEMPLATE="syzoj";
static \$OJ_REGISTER=true;
static \$OJ_LOGIN_MOD="hustoj";
static \$OJ_RANK_HIDDEN="'admin'";
static \$OJ_ACE_EDITOR=true;
static \$OJ_SUBMIT_COOLDOWN_TIME=10;
require_once(dirname(__FILE__) . "/pdo.php");
require_once(dirname(__FILE__) . "/init.php");
PHP

chown nginx:nginx "${WEB_ROOT}/include/db_info.inc.php"

# === 确保 MySQL 目录权限正确 ===
chown -R mysql:mysql "${MYSQL_DATA_DIR}"
mkdir -p /run/mysqld
chown mysql:mysql /run/mysqld

# === 启动所有服务 ===

echo "[start] 启动 MariaDB..."
mysqld --user=mysql --datadir="${MYSQL_DATA_DIR}" \
       --socket="${MYSQL_SOCKET}" \
       --port=3306 \
       --bind-address=127.0.0.1 &
MYSQL_PID=$!

# 等 MySQL 就绪
for i in $(seq 30); do
    if mysql -u root --socket="${MYSQL_SOCKET}" -e "SELECT 1" >/dev/null 2>&1; then
        break
    fi
    sleep 1
done

echo "[start] 启动 PHP-FPM..."
php-fpm83 -R

echo "[start] 启动 Nginx..."
nginx -g "daemon off;" &
NGINX_PID=$!

echo "[start] 启动 judged..."
judged /home/judge &
sleep 2  # 等 judged daemonize

echo "[ready] HUSTOJ-Alpine 启动完毕 (admin/admin)"
echo "        Web: http://localhost:80"
echo "        密码保存在 ${JUDGE_ETC}/judge.conf"

# === 服务监控（用 pgrep 而非 PID 跟踪，因 judged 会 fork 后父进程退出）===
while true; do
    if ! kill -0 "${MYSQL_PID}" 2>/dev/null; then
        echo "[error] MariaDB 异常退出"
        exit 1
    fi
    if ! pgrep -x judged >/dev/null 2>&1; then
        echo "[warn] judged 未运行，5秒后启动..."
        sleep 5
        judged /home/judge &
        sleep 2
    fi
    sleep 10
done
