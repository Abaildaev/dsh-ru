# DSH RU

Готовая настройка [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) для Mac и Windows: русский интерфейс, модели DeepSeek и четыре модели [OpenUncensored](https://openuncensored.com/).

Это независимый проект, не связанный с DeepSeek и OpenUncensored. Самого приложения здесь нет: установщик скачивает оригинал с сайта DeepSeek, проверяет подпись разработчика и добавляет настройки. Русский перевод встроен в приложение, здесь он только включается.

## Установка

Нужно около 2 ГБ свободного места. Права администратора на Windows не требуются.

**Mac** на Apple Silicon (M1 и новее), в «Терминале»:

```bash
git clone https://github.com/Abaildaev/dsh-ru.git && bash dsh-ru/install.sh
```

**Windows** (64-разрядная), в PowerShell:

```powershell
$f="$env:TEMP\dsh-ru.ps1"; irm https://raw.githubusercontent.com/Abaildaev/dsh-ru/main/install.ps1 -OutFile $f; powershell -ExecutionPolicy Bypass -File $f
```

Откроется установщик DeepSeek, пройдите его до конца. Настройки к этому моменту уже добавлены.

Если приложение уже стоит, скрипт его не трогает и только добавляет настройки. Перед изменением существующих настроек он сохраняет их копию рядом. Если у вас уже есть свои поставщики моделей, он их не меняет и подсказывает, что добавить вручную.

## Ключи

Ключей в репозитории нет, нужны свои:

1. **DeepSeek.** При первом запуске приложение попросит войти в аккаунт DeepSeek или добавить ключ API. Ключ создаётся на [platform.deepseek.com](https://platform.deepseek.com/api_keys).
2. **OpenUncensored.** Купите ключ на [openuncensored.com/credits](https://openuncensored.com/credits), минимум $5, без регистрации. Его показывают один раз. В приложении откройте «Настройки» → «Модели» → OpenUncensored → «Редактировать», вставьте ключ и сохраните.

Модели OpenUncensored появляются в списке только после того, как вставлен ключ.

## Модели

| Модель | Идентификатор | Ввод | Контекст |
| --- | --- | --- | --- |
| DeepSeek V4.1 Flash 1214 Uncensored | `deepseek-v4.1-flash-1214-uncensored` | Текст и картинки | 1M |
| Kimi K3.1 Pro Uncensored | `kimi-k3.1-pro-uncensored` | Текст | 1M |
| Muse Glimmer 1.5 30B Uncensored | `muse-glimmer-1.5-30b-uncensored` | Текст | 256K |
| GLM 5.3 Flash Uncensored | `glm-5.3-flash-uncensored` | Текст | 1M |

Модели самого DeepSeek приложение загружает само.

Проверено 22 декабря 2026 года на версии 0.3.0-rc.4: все четыре модели создали файл по заданию и ответили по-русски. Модели проверялись на Mac. На Windows Server 2025 проверены установка без окон (`-Silent`), запуск и настройки. Установщик берёт последнюю версию приложения, в более новых формат настроек может измениться.

## Свои модели

Список лежит в [cordis.patch.yml](cordis.patch.yml). После установки его проще менять в приложении: «Настройки» → «Модели» → OpenUncensored → «Редактировать». Все доступные модели перечислены на [openuncensored.com/models](https://openuncensored.com/models).

## Перед началом

- DeepSeek Harness выпускается как предварительная версия. Агент меняет файлы и запускает команды, поэтому не давайте ему папки с важными данными без резервной копии. Подробнее в [предупреждении DeepSeek](https://github.com/deepseek-ai/deepseek-harness/blob/master/SAFETY.md).
- Текст разговора и файлы, которые читает агент, уходят поставщику выбранной модели.
- По умолчанию приложение отправляет DeepSeek статистику использования.
- Ключи лежат в файле `~/.dsh/.credentials.yaml` (на Windows `%USERPROFILE%\.dsh\.credentials.yaml`). Не публикуйте его.

## Удаление

На Mac удалите DeepSeek Harness из «Программ», на Windows через «Параметры» → «Приложения». Настройки, ключи и история разговоров останутся в папке `.dsh` в домашней папке пользователя: если они больше не нужны, удалите и её.
