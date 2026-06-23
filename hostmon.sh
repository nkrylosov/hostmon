#!/bin/bash

BOT_TOKEN="token"
IFACE="eth interface"

DB_HOST="host"
DB_NAME="hostmon"
DB_USER="user"
DB_PASS="strong pass"

panel_chat=""
panel_id=""

# ---------- HOST INFO ----------
HOST_IP=$(ip route get 1.1.1.1 | awk '{print $7; exit}')
HOST_NAME=$(hostname)

# ---------- METRICS TIMER ----------
LAST_METRICS=0
METRICS_INTERVAL=600

# ---------- DB ----------
db() {
  PGPASSWORD="$DB_PASS" psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" -t -c "$1" >/dev/null 2>&1
}

# ---------- TELEGRAM ----------
send() {
  curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/sendMessage" \
    -d chat_id="$1" \
    -d text="$2" >/dev/null
}

edit() {
  curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/editMessageText" \
    -d chat_id="$1" \
    -d message_id="$2" \
    -d text="$3" \
    -d reply_markup='{
      "inline_keyboard":[
        [{"text":"📊 Состояние","callback_data":"status"}],
        [{"text":"🧠 Процессы","callback_data":"htop"}],
        [{"text":"📦 Всё","callback_data":"all"}],
        [{"text":"🚨 Паника","callback_data":"panic"}]
      ]
    }' >/dev/null
}

to_int() {
  awk -v v="$1" 'BEGIN {print int(v+0)}'
}

# ---------- METRICS ----------
loadavg() { awk '{print $1}' /proc/loadavg; }

cpu() {
  top -bn1 | awk '/Cpu/ {print int($2+$4)}'
}

ram() {
  free | awk '/Mem:/ {printf "%.0f",$3/$2*100}'
}

disk() {
  df / | awk 'NR==2 {gsub("%",""); print $5}'
}

uptime_human() {
  uptime -p | sed 's/up //'
}

net() {
  RX1=$(cat /sys/class/net/$IFACE/statistics/rx_bytes)
  TX1=$(cat /sys/class/net/$IFACE/statistics/tx_bytes)
  sleep 1
  RX2=$(cat /sys/class/net/$IFACE/statistics/rx_bytes)
  TX2=$(cat /sys/class/net/$IFACE/statistics/tx_bytes)

  RX=$(( (RX2-RX1)*8/1024/1024 ))
  TX=$(( (TX2-TX1)*8/1024/1024 ))

  echo "📡 RX: ${RX} Mbps | TX: ${TX} Mbps"
}

# ---------- DB WRITE ----------
write_metrics() {
  L=$(loadavg)
  R=$(ram)
  D=$(disk)
  C=$(cpu)

  db "INSERT INTO metrics(cpu, ram, disk, load, host_ip, host_name)
      VALUES ($C,$R,$D,$L,'$HOST_IP','$HOST_NAME');"
}

write_alert() {
  db "INSERT INTO alerts(type, message, host_ip, host_name)
      VALUES ('$1','$2','$HOST_IP','$HOST_NAME');"
}

# ---------- STATUS ----------
status() {
  L=$(loadavg)
  R=$(ram)
  D=$(disk)
  U=$(uptime_human)
  N=$(net)

  echo -e "📊 СЕРВЕР 

🖥 Хост: $HOST_NAME
🌐 IP: $HOST_IP

⏱ Аптайм: $U

📈 Load: $L
🧠 RAM: $R%
💾 DISK: $D%

$N"
}

htop() {
  echo -e "🧠 ПРОЦЕССЫ

$(ps -eo pid,comm,pcpu,pmem --no-headers \
| sort -k3 -nr \
| head -n 8 \
| awk 'BEGIN {printf "%-7s %-15s %-6s %-6s\n","PID","PROC","CPU","RAM"}
{printf "%-7s %-15.15s %-6.1f %-6.1f\n",$1,$2,$3,$4}')"
}

all() {
  echo -e "$(status)\n\n$(htop)"
}

# ---------- WATCHDOG ----------
watchdog() {
  L=$(to_int "$(loadavg)")
  R=$(to_int "$(ram)")
  D=$(to_int "$(disk)")

  if [ "$L" -gt 4 ]; then
    write_alert "load" "🔥 высокая нагрузка: $L"
    send "$panel_chat" "🔥 НАГРУЗКА: $L ($HOST_NAME)"
  fi

  if [ "$R" -gt 85 ]; then
    write_alert "ram" "🧠 память перегружена: $R%"
    send "$panel_chat" "🧠 RAM ВЫСОКИЙ: $R% ($HOST_NAME)"
  fi

  if [ "$D" -gt 90 ]; then
    write_alert "disk" "💾 диск почти полный: $D%"
    send "$panel_chat" "💾 DISK ВЫСОКИЙ: $D% ($HOST_NAME)"
  fi
}

# ---------- PANEL ----------
send_panel() {
  RESP=$(curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/sendMessage" \
    -d chat_id="$1" \
    -d text="📟 панель сервера")

  panel_id=$(echo "$RESP" | jq -r '.result.message_id')
  panel_chat="$1"

  edit "$panel_chat" "$panel_id" "$(status)"
}

# ---------- LOOP ----------
offset=0

while true; do

UPDATES=$(curl -s "https://api.telegram.org/bot$BOT_TOKEN/getUpdates?timeout=10&offset=$offset")
COUNT=$(echo "$UPDATES" | jq '.result | length')

if [ "$COUNT" -gt 0 ]; then
  i=0
  while [ $i -lt "$COUNT" ]; do

    u=$(echo "$UPDATES" | jq ".result[$i]")

    UPDATE_ID=$(echo "$u" | jq -r '.update_id')
    MSG=$(echo "$u" | jq -r '.message.text // empty')

    CB=$(echo "$u" | jq -r '.callback_query.data // empty')
    CHAT=$(echo "$u" | jq -r '.message.chat.id // .callback_query.message.chat.id // empty')
    MID=$(echo "$u" | jq -r '.callback_query.message.message_id // empty')

    offset=$((UPDATE_ID + 1))

    case "$MSG" in
      "/menu") send_panel "$CHAT" ;;
      "/status") send "$CHAT" "$(status)" ;;
      "/htop") send "$CHAT" "$(htop)" ;;
      "/all") send "$CHAT" "$(all)" ;;
    esac

    case "$CB" in
      status) edit "$CHAT" "$MID" "$(status)" ;;
      htop)   edit "$CHAT" "$MID" "$(htop)" ;;
      all)    edit "$CHAT" "$MID" "$(all)" ;;
      panic)
        send "$CHAT" "🚨 ПЕРЕЗАПУСК СЕРВИСА ($HOST_NAME)"
        systemctl restart hostmon
        ;;
    esac

    i=$((i+1))
  done
fi

watchdog

NOW=$(date +%s)
if [ $((NOW - LAST_METRICS)) -ge "$METRICS_INTERVAL" ]; then
  write_metrics
  LAST_METRICS=$NOW
fi

sleep 10
done
