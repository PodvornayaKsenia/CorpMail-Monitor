#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077
if [ -e .env ]; then
 if ! grep -q "^PREVIEW_PASSWORD=" .env; then
  printf "\nPREVIEW_PASSWORD=%s\n" "$(openssl rand -hex 24)" >> .env
 fi
 if ! grep -q "^ADMIN_PASSWORD=" .env; then
  printf "\nADMIN_PASSWORD=%s\n" "$(openssl rand -hex 16)" >> .env
 fi
 echo "Настройки уже существуют: .env"
 exit 0
fi
tmp=$(mktemp .env.XXXXXX)
trap 'rm -f "$tmp"' EXIT
for key in PREVIEW_PASSWORD DB_PASSWORD E1_PASSWORD E2_PASSWORD IB_PASSWORD ADMIN_PASSWORD; do
 value=$(openssl rand -hex 16)
 printf '%s=%s\n' "$key" "$value" >> "$tmp"
done
printf 'APP_UID=%s\nAPP_GID=%s\n' "$(id -u)" "$(id -g)" >> "$tmp"
ln "$tmp" .env
echo "Пароли созданы в .env. Сохрани этот файл у себя."
