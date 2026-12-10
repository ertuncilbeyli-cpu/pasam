#!/bin/sh
# Paşam'ın uyku izni: yalnız "şu saatte uyan" ve "uyanmayı iptal et" komutlarına şifresiz yönetici izni verir.
# Başka hiçbir sudo komutu şifresiz olmaz. Geri almak için: sudo rm /etc/sudoers.d/pasam-uyanma
# Kullanım: sh uyku-izni-kur.sh [kullanıcı adı]   (Paşam'ın kurulum penceresi yönetici olarak çalıştırır)
set -e
K="${1:-$(id -un)}"
case "$K" in *[!A-Za-z0-9._-]*|"") echo "geçersiz kullanıcı adı"; exit 1 ;; esac
[ "$K" = root ] && { echo "kullanıcı adı verilmeli"; exit 1; }
if [ "$(id -u)" -eq 0 ]; then S=""; else S="sudo"; fi
G="$(mktemp)"
printf '%s ALL=(root) NOPASSWD: /usr/bin/pmset schedule wake *, /usr/bin/pmset schedule cancel wake *\n' "$K" > "$G"
$S /usr/sbin/visudo -cf "$G"
$S /usr/bin/install -m 440 -o root -g wheel "$G" /etc/sudoers.d/pasam-uyanma
rm -f "$G"
echo "Paşam uyku izni kuruldu."
