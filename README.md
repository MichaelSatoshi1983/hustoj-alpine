# HUSTOJ-Alpine

基于 Alpine Linux 的最小化 HUSTOJ 单容器镜像，大小约 **342MB**（官方 Ubuntu 版 600MB+）。

## 架构

单容器：**MariaDB + Nginx + PHP 8.3 FPM + judged** 运行在 Alpine 3.21 上。

```
Alpine 3.21
├── MariaDB (jol 数据库)
├── Nginx (:80 → /home/judge/src/web)
├── PHP 8.3 FPM (127.0.0.1:9000)
└── judged + judge_client (ptrace 判题沙箱)
```

## 快速开始

```bash
# 构建
docker build -t hustoj-alpine .

# 运行
docker run -d --privileged --name hustoj -p 8888:80 hustoj-alpine
```

等待约 25 秒初始化，打开 http://localhost:8888。

## 默认账号

| 角色 | 用户名 | 密码 |
|---|---|---|
| Web 管理员 | `admin` | `admin` |
| MySQL | `hustoj` | 随机生成（`docker exec hustoj cat /home/judge/etc/judge.conf`） |

## 构建（代理）

```bash
docker build \
  --build-arg HTTP_PROXY=$HTTP_PROXY \
  --build-arg HTTPS_PROXY=$HTTPS_PROXY \
  -t hustoj-alpine .
```

## 数据持久化

```bash
docker run -d --privileged --name hustoj \
  -p 8888:80 \
  -v /my/hustoj/data:/var/lib/mysql \
  -v /my/hustoj/data:/home/judge/data \
  -v /my/hustoj/data:/home/judge/src/web/upload \
  hustoj-alpine
```

## 日志

```bash
docker logs hustoj
docker exec hustoj tail -f /var/log/nginx/access.log
```

## 从零构建说明

1. `git clone https://github.com/zhblue/hustoj.git` — Dockerfile 内自动克隆
2. 多阶段构建：builder 编译 judged/judge_client，runtime 只包含运行环境
3. 首次启动自动初始化 MariaDB、导入 db.sql、创建 admin 用户

## 已知限制

- 需要 `--privileged` 模式运行（judge_client 使用 ptrace 限制 syscall）
- 不支持 HTTP 分布式判题集群（可自行扩展）
- 默认只支持 C/C++ 判题（可扩展 Java/Python）

## License

GPL-2.0. 基于 [zhblue/hustoj](https://github.com/zhblue/hustoj) 构建。
