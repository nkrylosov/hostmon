HostMon — Telegram мониторинг сервера

Лёгкий bash-бот для мониторинга Linux-сервера через Telegram:

CPU / RAM / Disk
Сеть (Mbps)
Процессы (мини-htop)
Кнопки в Telegram
Алерты (watchdog)

Работает на bash + curl + jq + systemd.

🤖 1. Создание бота (BotFather)

Открываешь Telegram:

👉 ищешь @BotFather

Дальше команды:

/newbot

Он спросит:

имя бота (любое)
username (должен заканчиваться на bot)

Пример:

HostMon Server Bot
hostmon_server_bot
🔑 Получаем TOKEN

BotFather выдаст:

123456789:AAHdsadkjhaskdJHASKD...

👉 это и есть BOT_TOKEN

💬 2. Узнать CHAT_ID

Самый простой способ:

Напиши боту любое сообщение
Выполни:
curl https://api.telegram.org/bot<TOKEN>/getUpdates

Найди:

"chat":{"id":123456789}

👉 это CHAT_ID

⚙️ 3. Установка на сервер
Установить зависимости:
apt update
apt install curl jq -y
Скачать скрипт:
nano /root/hostmon.sh

вставляешь содержимое hostmon.sh

Сделать исполняемым:
chmod +x /root/hostmon.sh
🚀 4. Установка как сервис (systemd)

Создать сервис:

nano /etc/systemd/system/hostmon.service

Вставить:

[Unit]
Description=HostMon Telegram Monitor
After=network.target

[Service]
Type=simple
ExecStart=/root/hostmon.sh
Restart=always
RestartSec=3

StandardOutput=null
StandardError=null

[Install]
WantedBy=multi-user.target
▶️ 5. Запуск
systemctl daemon-reload
systemctl enable hostmon
systemctl start hostmon
📟 6. Использование в Telegram

Команды:

/menu

Кнопки:

📊 Состояние — CPU / RAM / Disk
🧠 Процессы — mini htop
📡 Сеть — вход/выход Mbps
📦 Всё — полный статус
🔥 Паника — рестарт сервиса
🔥 7. Проверка работы
systemctl status hostmon

или логи:

journalctl -u hostmon -f
