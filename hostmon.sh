#!/bin/bash

BOT_TOKEN="Вставить токен"
CHAT_ID="Вставить чат ИД"
IFACE="enp2s0"

STATE="/tmp/hostmon"
mkdir -p "$STATE"

offset=0
panel_id=""

CPU_WARN=85
RAM_WARN=85
DISK_WARN=90

# ---------- SEND ----------
send() {
  curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/sendMessage" \
    -d chat_id="$CHAT_ID" \
    -d text="$1" >/dev/null
}

# ---------- EDIT ----------
edit() {
  curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/editMessageText" \
    -d chat_id="$CHAT_ID" \
    -d message_id="$panel_id" \
    -d text="$1" \
    -d reply_markup='{
      "inline_keyboard":[
        [{"text":"📊 Состояние","callback_data":"status"}],
        [{"text":"🧠 Процессы","callback_data":"htop"}],
        [{"text":"📡 Сеть","callback_data":"net"}],
        [{"text":"📦 Всё","callback_data":"all"}],
        [{"text":"🔥 Паника","callback_data":"panic"}]
      ]
    }' >/dev/null
}

# ---------- CPU / RAM / DISK ----------
cpu() {
  top -bn1 | awk '/Cpu/ {print int($2+$4)}'
}

ram() {
  free | awk '/Mem:/ {printf "%.0f",$3/$2*100}'
}

disk() {
  df / | awk 'NR==2 {gsub("%",""); print $5}'
}

# ---------- NET ----------
net() {
  RX1=$(cat /sys/class/net/$IFACE/statistics/rx_bytes)
  TX1=$(cat /sys/class/net/$IFACE/statistics/tx_bytes)
  sleep 1
  RX2=$(cat /sys/class/net/$IFACE/statistics/rx_bytes)
  TX2=$(cat /sys/class/net/$IFACE/statistics/tx_bytes)

  RX=$(( (RX2-RX1)*8/1024/1024 ))
  TX=$(( (TX2-TX1)*8/1024/1024 ))

  echo "RX: ${RX} Mbps | TX: ${TX} Mbps"
}

# ---------- BAR ----------
bar() {
  v=$1
  f=$((v/10))
  [ $f -gt 10 ] && f=10
  printf "%0.s█" $(seq 1 $f)
}

# ---------- STATUS ----------
status() {
  C=$(cpu)
  R=$(ram)
  D=$(disk)
  N=$(net)

  echo -e "📊 СОСТОЯНИЕ СЕРВЕРА

CPU: $C% $(bar $C)
RAM: $R% $(bar $R)
DISK: $D%

📡 $N"
}

# ---------- HTOP (СТАБИЛЬНЫЙ 100%) ----------
htop() {

echo "🧠 ПРОЦЕССЫ (ТОП ПО CPU)

$(ps -eo pid,comm,pcpu,pmem --no-headers \
| grep -Ev 'ps|awk|grep|head|bash|sh' \
| sort -k3 -nr \
| head -n 8 \
| awk '
BEGIN {
  printf "%-7s %-15s %-6s %-6s\n", "PID", "ПРОЦЕСС", "CPU%", "RAM%"
}
{
  printf "%-7s %-15.15s %-6.1f %-6.1f\n", $1, $2, $3, $4
}')"
}

# ---------- ALL ----------
all() {
  echo -e "$(status)

$(htop)"
}

# ---------- PANIC ----------
panic() {
  send "🚨 ПАНИКА
сервер уходит в перезагрузку"
  systemctl restart hostmon
}

# ---------- PANEL ----------
send_panel() {
  RESP=$(curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/sendMessage" \
    -d chat_id="$CHAT_ID" \
    -d text="📟 панель загружается...")

  panel_id=$(echo "$RESP" | jq -r '.result.message_id')

  edit "$(status)"
}

# ---------- WATCHDOG ----------
watchdog() {
  C=$(cpu)
  R=$(ram)
  D=$(disk)

  [ $C -gt $CPU_WARN ] && [ ! -f $STATE/cpu ] && { touch $STATE/cpu; send "🔥 CPU $C%"; }
  [ $C -le $CPU_WARN ] && rm -f $STATE/cpu

  [ $R -gt $RAM_WARN ] && [ ! -f $STATE/ram ] && { touch $STATE/ram; send "🧠 RAM $R%"; }
  [ $R -le $RAM_WARN ] && rm -f $STATE/ram

  [ $D -gt $DISK_WARN ] && [ ! -f $STATE/disk ] && { touch $STATE/disk; send "📦 DISK $D%"; }
  [ $D -le $DISK_WARN ] && rm -f $STATE/disk
}

# ---------- LOOP ----------
while true; do

  UPDATES=$(curl -s "https://api.telegram.org/bot$BOT_TOKEN/getUpdates?timeout=5&offset=$offset")

  COUNT=$(echo "$UPDATES" | jq '.result | length')

  if [ "$COUNT" -gt 0 ]; then

    offset=$(echo "$UPDATES" | jq '.result[-1].update_id + 1')

    i=0
    while [ $i -lt $COUNT ]; do

      u=$(echo "$UPDATES" | jq ".result[$i]")

      MSG=$(echo "$u" | jq -r '.message.text // empty')
      CB=$(echo "$u" | jq -r '.callback_query.data // empty')
      CHAT=$(echo "$u" | jq -r '.message.chat.id // .callback_query.message.chat.id // empty')

      [ "$CHAT" != "$CHAT_ID" ] && { i=$((i+1)); continue; }

      case "$MSG" in
        "/menu") send_panel ;;
      esac

      case "$CB" in
        status) edit "$(status)" ;;
        htop) edit "$(htop)" ;;
        net) edit "$(status)" ;;
        all) edit "$(all)" ;;
        panic) panic ;;
      esac

      i=$((i+1))
    done
  fi

  watchdog
  sleep 2

done
