#!/bin/bash
# 一键启动脚本：在沙箱环境重置后重建并启动所有服务
# 用法：bash /workspace/start.sh
set -u

WORKSPACE=/workspace
LOGDIR=/var/log/dzdp
mkdir -p "$LOGDIR"

echo "========== [1/6] apt update + mariadb-server =========="
if ! id mysql >/dev/null 2>&1; then
  apt-get update 2>&1 | tail -2
  DEBIAN_FRONTEND=noninteractive apt-get install -y mariadb-server 2>&1 | tail -2
fi

echo "========== [2/6] maven settings.xml =========="
mkdir -p /root/.m2
cat > /root/.m2/settings.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0"
          xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
          xsi:schemaLocation="http://maven.apache.org/SETTINGS/1.0.0 https://maven.apache.org/xsd/settings-1.0.0.xsd">
  <proxies>
    <proxy>
      <id>http-proxy</id>
      <active>true</active>
      <protocol>http</protocol>
      <host>127.0.0.1</host>
      <port>18080</port>
      <nonProxyHosts>localhost|127.0.0.1</nonProxyHosts>
    </proxy>
    <proxy>
      <id>https-proxy</id>
      <active>true</active>
      <protocol>https</protocol>
      <host>127.0.0.1</host>
      <port>18080</port>
      <nonProxyHosts>localhost|127.0.0.1</nonProxyHosts>
    </proxy>
  </proxies>
</settings>
EOF
echo "settings.xml written"

echo "========== [3/6] npm install =========="
if [ ! -d "$WORKSPACE/frontend/node_modules" ]; then
  cd "$WORKSPACE/frontend" && npm install 2>&1 | tail -3
fi

echo "========== [4/6] 启动 mariadbd + 导数据 + 建用户 =========="
if ! pgrep -x mariadbd >/dev/null 2>&1; then
  mkdir -p /var/run/mysqld
  chown mysql:mysql /var/run/mysqld 2>/dev/null
  nohup mariadbd --user=mysql --datadir=/var/lib/mysql \
    --socket=/var/run/mysqld/mysqld.sock --port=3306 --bind-address=127.0.0.1 \
    > "$LOGDIR/mariadb.log" 2>&1 &
  for i in $(seq 1 15); do
    mysqladmin ping -uroot >/dev/null 2>&1 && break
    sleep 1
  done
fi
mysql -uroot < "$WORKSPACE/sql/schema.sql" 2>&1 | tail -2
mysql -uroot dzdp5 < "$WORKSPACE/sql/data.sql" 2>&1 | tail -2
mysql -uroot -e "CREATE USER IF NOT EXISTS 'dbadmin'@'%' IDENTIFIED BY 'dbadmin@2026'; GRANT ALL PRIVILEGES ON dzdp5.* TO 'dbadmin'@'%'; FLUSH PRIVILEGES;" 2>&1
mysql -uroot -e "SELECT COUNT(*) AS shops FROM dzdp5.tb_shop;"

echo "========== [5/6] 启动后端 + 前端 =========="
if ! pgrep -f "spring-boot:run" >/dev/null 2>&1; then
  cd "$WORKSPACE/backend" && nohup mvn -DskipTests spring-boot:run > "$LOGDIR/backend.log" 2>&1 &
  echo "backend starting (pid $!)"
fi
if ! pgrep -f "vite" >/dev/null 2>&1; then
  cd "$WORKSPACE/frontend" && nohup npm run dev > "$LOGDIR/frontend.log" 2>&1 &
  echo "frontend starting (pid $!)"
fi

echo "========== [6/6] 等待服务就绪 =========="
for i in $(seq 1 60); do
  BE=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8080/api/categories 2>/dev/null)
  FE=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:5173/ 2>/dev/null)
  if [ "$BE" = "200" ] && [ "$FE" = "200" ]; then
    echo "READY: backend=$BE frontend=$FE"
    break
  fi
  echo "  waiting... backend=$BE frontend=$FE ($i)"
  sleep 3
done

echo "========== 最终验证 =========="
echo "Backend  /api/categories: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/api/categories)"
echo "Vite     /api/categories: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5173/api/categories)"
echo "Vite     root          : $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:5173/)"
echo "========== DONE =========="
echo "预览: http://localhost:5173/"
echo "日志: $LOGDIR/{mariadb,backend,frontend}.log"
