#!/bin/bash
# install.sh – автоматическая установка мониторинга с PostgreSQL

set -e

if [ "$EUID" -ne 0 ]; then
  echo "❌ Запустите с sudo: sudo ./install.sh"
  exit 1
fi

# Определение дистрибутива
if [ -f /etc/debian_version ]; then
  PKG_INSTALL="apt-get install -y"
  PG_START="systemctl start postgresql"
  PG_ENABLE="systemctl enable postgresql"
else
  echo "❌ Поддерживаются только Debian/Ubuntu."
  exit 1
fi

# Ввод токена и интерфейса
read -p "🤖 Введите Telegram Bot Token: " BOT_TOKEN
read -p "🌐 Введите сетевой интерфейс (например, eth0): " IFACE

# Генерация пароля для БД
DB_PASS=$(openssl rand -base64 12 | tr -dc 'a-zA-Z0-9!@#$%^&*()_+' | head -c 16)
echo "🔑 Сгенерирован пароль для БД: $DB_PASS (сохраните его)"

echo "📦 Установка зависимостей и PostgreSQL..."
$PKG_INSTALL curl jq bc postgresql postgresql-contrib

echo "🔄 Запуск PostgreSQL..."
$PG_START
$PG_ENABLE

# Создание БД и пользователя
echo "📊 Создание базы данных и пользователя..."
sudo -u postgres psql -c "CREATE USER hostmon WITH PASSWORD '$DB_PASS';" || true
sudo -u postgres psql -c "CREATE DATABASE hostmon OWNER hostmon;" || true
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE hostmon TO hostmon;" || true

# Создание таблиц
echo "📄 Создание таблиц..."
cat > /tmp/init.sql <<'EOF'
CREATE TABLE IF NOT EXISTS metrics (
    id SERIAL PRIMARY KEY,
    timestamp TIMESTAMPTZ DEFAULT NOW(),
    cpu INT,
    ram INT,
    disk INT,
    load VARCHAR(10),
    host_ip VARCHAR(15),
    host_name VARCHAR(255)
);

CREATE TABLE IF NOT EXISTS alerts (
    id SERIAL PRIMARY KEY,
    timestamp TIMESTAMPTZ DEFAULT NOW(),
    type VARCHAR(20),
    message TEXT,
    host_ip VARCHAR(15),
    host_name VARCHAR(255)
);
EOF

sudo -u postgres psql -d hostmon -f /tmp/init.sql
rm /tmp/init.sql

# Создание директории и копирование скрипта
echo "📁 Создание /opt/hostmon..."
mkdir -p /opt/hostmon

if [ ! -f hostmon.sh ]; then
  echo "❌ Файл hostmon.sh не найден в текущей папке."
  exit 1
fi

echo "📄 Копирование скрипта..."
cp hostmon.sh /opt/hostmon/
chmod +x /opt/hostmon/hostmon.sh

# Редактирование скрипта для подстановки параметров
echo "🔧 Настройка параметров в скрипте..."
sed -i "s/^BOT_TOKEN=.*/BOT_TOKEN=\"$BOT_TOKEN\"/" /opt/hostmon/hostmon.sh
sed -i "s/^IFACE=.*/IFACE=\"$IFACE\"/" /opt/hostmon/hostmon.sh
sed -i "s/^DB_HOST=.*/DB_HOST=\"localhost\"/" /opt/hostmon/hostmon.sh
sed -i "s/^DB_NAME=.*/DB_NAME=\"hostmon\"/" /opt/hostmon/hostmon.sh
sed -i "s/^DB_USER=.*/DB_USER=\"hostmon\"/" /opt/hostmon/hostmon.sh
sed -i "s/^DB_PASS=.*/DB_PASS=\"$DB_PASS\"/" /opt/hostmon/hostmon.sh

# Создание systemd-сервиса
echo "📄 Создание systemd-сервиса..."
cat > /etc/systemd/system/hostmon.service <<EOF
[Unit]
Description=Host Monitoring Telegram Bot
After=network.target postgresql.service

[Service]
ExecStart=/opt/hostmon/hostmon.sh
Restart=always
RestartSec=10
User=root

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable hostmon.service

echo ""
echo "✅ Установка завершена!"
echo ""
echo "📌 Параметры для подключения к БД:"
echo "   Хост: localhost"
echo "   База: hostmon"
echo "   Пользователь: hostmon"
echo "   Пароль: $DB_PASS"
echo ""
echo "📌 Скрипт настроен с указанными вами токеном и интерфейсом."
echo "📌 Запустите сервис: sudo systemctl start hostmon.service"
echo "📌 Проверьте статус: sudo systemctl status hostmon.service"
echo "📌 Логи: journalctl -u hostmon.service -f"
