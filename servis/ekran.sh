#!/bin/zsh
# Paşam'ın gözü: ana ekranın görüntüsünü alır, nokta boyutuna küçültür.
# Böylece görüntüdeki (x,y) piksel = cliclick koordinatı olur.
D="$(cd "$(dirname "$0")" && pwd)/ekran"; mkdir -p "$D"
B=$(osascript -e 'tell application "Finder" to get bounds of window of desktop' 2>/dev/null)
W=$(echo "$B" | awk -F', ' '{print $3}'); H=$(echo "$B" | awk -F', ' '{print $4}')
# Paşam'ın eli (servis/fare) görünüyorsa çekimden önce gizle: içeriği örtmesin
pgrep -qx el-imleci && { notifyutil -p com.pasam.el.gizle; sleep 0.05; }
screencapture -x -m "$D/ekran.png" || { echo "ekran görüntüsü alınamadı (Ekran Kaydı izni?)"; exit 1; }
[[ -n "$W" ]] && sips -z "$H" "$W" "$D/ekran.png" >/dev/null
echo "$D/ekran.png ${W}x${H} — görüntüdeki piksel koordinatı doğrudan cliclick koordinatıdır"
