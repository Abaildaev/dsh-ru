#!/usr/bin/env bash
# Ставит официальный DeepSeek Harness для Mac и добавляет русский язык, модели OpenUncensored,
# картинки и видео. Спрашивает ключи, чтобы не нужно было входить в аккаунт DeepSeek.
# Необязательные переменные: APP_DIR (куда ставить), DSH_HOME (папка данных), NO_OPEN=1 (не запускать).
set -euo pipefail

URL="https://download.deepseek.com/desktop/dsh-latest-macos-arm64.dmg"
TEAM="NAN929V4UM" # Hangzhou DeepSeek Artificial Intelligence Co., Ltd
APP="${APP_DIR:-/Applications}/DeepSeek Harness.app"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$REPO/cordis.patch.yml"
DATA="${DSH_HOME:-$HOME/.dsh}"
PROFILE="$DATA/profiles/desktop"
CONF="$PROFILE/cordis.patch.yml"
KEYS="$DATA/.credentials.yaml"

die() { echo "Ошибка: $*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "установщик работает только на macOS."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || die "нужен Mac на Apple Silicon (M1 и новее)."
[ -f "$SRC" ] && [ -f "$REPO/dsh-ru-media/index.js" ] || die "рядом с install.sh нет файлов репозитория."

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
block() { awk -v id="$1" '/^#/{next} /^- /{p=($2=="id:" && $3==id) || ($2=="insert:" && id=="ru-media")} p' "$SRC"; }
has() { grep -Eq "^ *- id: *['\"]?$1['\"]?[[:space:]]*(#.*)?$" "$CONF"; }

mkdir -p "$PROFILE/dsh-ru-media"
cp "$REPO"/dsh-ru-media/* "$PROFILE/dsh-ru-media/"

# С коротким путём к плагину приложение не сохраняет выбор модели для картинок, поэтому пишем полный адрес.
SHORT='name: ./dsh-ru-media/index.js'
FULL="name: file://$(perl -e '$_ = shift; s/([^A-Za-z0-9\/._~-])/sprintf("%%%02X", ord $1)/ge; print' \
  "$(cd "$PROFILE/dsh-ru-media" && pwd)/index.js")"
# Обновляем запись из прежней сборки. Сохраняем остальные поля модели и
# не переписываем вручную заданные уровни, настройки совместимости или язык.
upgrade_profile() {
  SHORT="$SHORT" FULL="$FULL" perl -0777 -e '
    use strict;
    my ($src, $text) = (scalar <>, scalar <>);
    $text =~ s/\Q$ENV{SHORT}\E/$ENV{FULL}/g;
    my ($options) = $src =~ /^(            compat:\n              thinkingFormat: deepseek\n            reasoningEfforts:\n(?:              [^\n]+\n)+)/m;
    die "Missing DeepSeek options" unless $options;
    my ($route) = $text =~ /^(      openuncensored: *\n(?: {8}[^\n]*\n| *\n| *#[^\n]*\n)+)/m;
    if ($route && $route =~ /^        models: *$/m
        && $route =~ /^        api: ["\x27]?openai-completions["\x27]? *$/m
        && $route =~ m{^        baseURL: ["\x27]?https://api\.openuncensored\.com/v1/?["\x27]? *$}m
        && $route !~ /^(?:        (?:reasoning|modelOverrides)|          thinkingFormat):/m) {
      my ($model) = $route =~ /^(          - id: ["\x27]?deepseek-v4\.1-flash-1214-uncensored["\x27]? *\n(?: {12}[^\n]*\n| *\n| *#[^\n]*\n)*)/m;
      if ($model && $model !~ /^            (?:compat|reasoningEfforts):/m) {
        my $updated = $route;
        $updated =~ s/\Q$model\E/$model$options/;
        $text =~ s/\Q$route\E/$updated/;
        $text =~ s/^(- id: locale *\n(?:  [^\n]*\n)*?    preference: )ru *$/${1}ru-x-dsh/m if $text =~ /^    - id: ru-media *$/m;
      }
    }
    print $text;
  ' "$SRC" "$1"
}

if [ ! -f "$CONF" ] || [ -z "$(sed -E 's/#.*//' "$CONF" | tr -d '[:space:]' | sed 's/^\[\]$//')" ]; then
  SHORT="$SHORT" FULL="$FULL" perl -pe 's/\Q$ENV{SHORT}\E/$ENV{FULL}/g' "$SRC" > "$CONF"
  echo "Настройки добавлены: $CONF"
else
  add=()
  for id in locale llm-pi-ai ru-media; do has "$id" || add+=("$id"); done
  staged="$(mktemp "$CONF.XXXXXX")"
  { cat "$CONF"; [ -z "$(tail -c 1 "$CONF")" ] || echo; } | sed $'s/\r$//' > "$staged"
  for id in ${add[@]+"${add[@]}"}; do block "$id" >> "$staged"; done
  updated="$(mktemp "$CONF.XXXXXX")"
  upgrade_profile "$staged" > "$updated"
  rm -f "$staged"
  if ! cmp -s "$CONF" "$updated"; then
    backup="$CONF.backup-$(date +%Y%m%d-%H%M%S)"
    cp -p "$CONF" "$backup"
    mv "$updated" "$CONF"
    [ "${#add[@]}" = 0 ] || echo "Добавлено: ${add[*]}."
    echo "Настройки обновлены, прежние сохранены в $backup"
  else
    rm -f "$updated"
  fi
  if ! grep -q 'api.openuncensored.com' "$CONF"; then
    echo "У вас уже настроены свои поставщики моделей, их я не менял."
    echo "Добавьте блок openuncensored из $SRC в раздел providers файла $CONF вручную."
  fi
fi

has_key() { [ -f "$KEYS" ] && grep -Eq "^ +['\"]?$1['\"]? *:" "$KEYS"; }

# Записывает ключ в хранилище приложения. Файл доступен только владельцу, иначе приложение его не примет.
save_key() {
  local new
  new="$(umask 077 && mktemp "$KEYS.XXXXXX")"
  [ -f "$KEYS" ] || printf 'version: 1\n' > "$new"
  [ ! -f "$KEYS" ] || cat "$KEYS" > "$new"
  NAME="$1" VALUE="$2" perl -0pi -e '
    my $line = "$ENV{NAME}: \"$ENV{VALUE}\"\n";
    s/\n*\z/\n/;
    s/^refs:[ \t]*(?:\{\}[ \t]*)?(?:#.*)?\n(?=((?:[ \t]*(?:#.*)?\n)*)([ ]*))/"refs:\n" . ($2 || "  ") . $line/me
      or $_ .= "refs:\n  $line";' "$new"
  mv "$new" "$KEYS"
}

ask_key() { # имя в хранилище, название
  has_key "$1" && return
  local value=""
  printf 'Ключ %s (вставьте и нажмите Enter; если его нет, просто Enter): ' "$2"
  read -rs value || true
  echo
  value="$(printf '%s' "$value" | tr -d '[:space:]')"
  [ -n "$value" ] || return 0
  case "$value" in
    *[!A-Za-z0-9._-]*) echo "Это не похоже на ключ, пропускаю. Его можно добавить в приложении." ;;
    *) save_key "$1" "$value"; echo "Ключ $2 сохранён." ;;
  esac
}

ask_key OPENUNCENSORED_API_KEY OpenUncensored
ask_key DEEPSEEK_API_KEY DeepSeek

# Без DeepSeek приложение по умолчанию всё равно обращалось бы к нему, поэтому выбираем модель OpenUncensored.
if has_key OPENUNCENSORED_API_KEY && ! grep -qi deepseek "$KEYS" &&
  ! has agent-default-model && grep -q 'api.openuncensored.com' "$CONF"; then
  cat >> "$CONF" <<'YAML'
- id: agent-default-model
  name: '@deepseek-ai/dsh-agent-default-model'
  config:
    provider: openuncensored
    model: deepseek-v4.1-flash-1214-uncensored
YAML
fi

[ "${NO_OPEN:-}" = 1 ] || open "$APP"
if has_key OPENUNCENSORED_API_KEY || has_key DEEPSEEK_API_KEY; then
  echo "Готово. Если приложение уже было открыто, перезапустите его."
else
  echo "Готово. Ключи не введены: добавьте их в приложении или запустите установщик ещё раз."
fi
