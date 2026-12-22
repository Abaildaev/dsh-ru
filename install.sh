#!/usr/bin/env bash
# Ставит официальный DeepSeek Harness для Mac и добавляет русский язык и модели OpenUncensored.
# Необязательные переменные: APP_DIR (куда ставить), DSH_HOME (папка данных), NO_OPEN=1 (не запускать).
set -euo pipefail

URL="https://download.deepseek.com/desktop/dsh-latest-macos-arm64.dmg"
TEAM="NAN929V4UM" # Hangzhou DeepSeek Artificial Intelligence Co., Ltd
APP="${APP_DIR:-/Applications}/DeepSeek Harness.app"
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/cordis.patch.yml"
PROFILE="${DSH_HOME:-$HOME/.dsh}/profiles/desktop"
CONF="$PROFILE/cordis.patch.yml"

die() { echo "Ошибка: $*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "установщик работает только на macOS."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || die "нужен Mac на Apple Silicon (M1 и новее)."
[ -f "$SRC" ] || die "рядом с install.sh нет файла cordis.patch.yml."

check_signature() {
  codesign --verify --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$1" ||
    die "подпись не принадлежит DeepSeek, установка остановлена."
}

if [ -d "$APP" ]; then
  check_signature "$APP"
  echo "Приложение уже установлено: $APP"
else
  tmp="$(mktemp -d)"
  trap 'hdiutil detach "$tmp/mnt" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
  echo "Скачиваю DeepSeek Harness с сайта DeepSeek (около 290 МБ)..."
  curl -fL --retry 3 --progress-bar -o "$tmp/dsh.dmg" "$URL"
  mkdir "$tmp/mnt"
  hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$tmp/mnt" "$tmp/dsh.dmg" >/dev/null 2>&1 ||
    die "не удалось открыть скачанный образ."
  check_signature "$tmp/mnt/DeepSeek Harness.app"
  mkdir -p "$(dirname "$APP")"
  ditto "$tmp/mnt/DeepSeek Harness.app" "$APP"
  echo "Установлено: $APP"
fi

# Печатает одну запись верхнего уровня из cordis.patch.yml.
block() { awk -v id="$1" '/^- /{p=($2=="id:" && $3==id)} p' "$SRC"; }
has() { grep -Eq "^- id: *['\"]?$1['\"]? *(#.*)?$" "$CONF"; }

mkdir -p "$PROFILE"
if [ ! -f "$CONF" ] || [ -z "$(sed -E 's/#.*//' "$CONF" | tr -d '[:space:]' | sed 's/^\[\]$//')" ]; then
  cp "$SRC" "$CONF"
  echo "Настройки добавлены: $CONF"
else
  add=()
  for id in locale llm-pi-ai; do has "$id" || add+=("$id"); done
  if [ "${#add[@]}" -gt 0 ]; then
    backup="$CONF.backup-$(date +%Y%m%d-%H%M%S)"
    cp -p "$CONF" "$backup"
    [ -z "$(tail -c 1 "$CONF")" ] || echo >> "$CONF"
    for id in "${add[@]}"; do block "$id" >> "$CONF"; done
    echo "Добавлено: ${add[*]}. Прежние настройки сохранены в $backup"
  fi
  if ! grep -q 'api.openuncensored.com' "$CONF"; then
    echo "У вас уже настроены свои поставщики моделей, их я не менял."
    echo "Добавьте блок openuncensored из $SRC в раздел providers файла $CONF вручную."
  fi
fi

[ "${NO_OPEN:-}" = 1 ] || open "$APP"
echo "Готово. Вставьте ключи: Настройки → Модели → Редактировать."
