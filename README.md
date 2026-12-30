# Shadow

**Неофициальный клиент Telegram для iPhone и iPad на основе Telegram-iOS.**

Shadow расширяет настройки внешнего вида, инструменты работы с чатами и сообщениями, управление медиа и обновление приложения с собственным механизмом подписи. Проект не связан с Telegram Messenger LLP и не является официальной сборкой Telegram.

[Релизы](https://github.com/folzy1092/tgfork/releases) · [Каналы обновления](https://github.com/folzy1092/tgfork/blob/main/shadow-update.json) · [Установка](INSTALL-iPhone.md) · [История изменений](shadow-changelog.json)

## Версии и установка

Состояние на 30 декабря 2026 года:

| Канал | Версия Shadow | Сборка |
| --- | --- | --- |
| Stable | 2.10.1 | [38481](https://github.com/folzy1092/tgfork/releases/tag/build-38481) |
| Beta | 2.10.4 | [38484](https://github.com/folzy1092/tgfork/releases/tag/build-38484) |
| Исходный код (`master`) | 2.10.5, основа Telegram 13.5 | В разработке |

Актуальный канал определяется [манифестом](https://github.com/folzy1092/tgfork/blob/main/shadow-update.json), а не последним номером в GitHub Releases. Для установки IPA на физическое устройство необходима совместимая подпись и профиль. Для уведомлений с превью требуется также профиль NotificationService; не передавайте сертификаты, пароли и закрытые ключи другим людям. Подробности: [единая сборка](docs/shadow-one-ipa.md), [диагностика push](docs/shadow-push-diagnostics.md).

## Возможности

- Настройки оформления по аккаунтам, включая фон чатов, кнопки и сезонный снежный эффект.
- Поиск настроек, экспорт и импорт выбранных параметров, предварительный просмотр и отмена.
- Скриншот выделенных сообщений с настройками оформления и приватности: [как это работает](docs/shadow-message-screenshot.md).
- Инструменты медиа и управления чатами, персональные настройки уведомлений.
- Стабильный и бета-каналы обновления, диагностика установки и доставки уведомлений.

## Разработка

Основная ветка — `master`. Версии Xcode, Bazel и macOS указаны в [versions.json](versions.json). Исходный код получают командой:

```sh
git clone --recursive https://github.com/folzy1092/Shadow.git
```

См. [карту проекта](docs/SHADOW_AGENT_MAP.md), [обновление базы Telegram](ОБНОВЛЕНИЕ.md) и [CI](https://github.com/folzy1092/Shadow/actions). Оригинальное руководство по сборке Telegram-iOS сохранено ниже; для Shadow учитывайте соответствующие настройки приложения и свою подпись.

## Лицензии и авторство

[Область действия лицензий и самостоятельные компоненты](docs/LICENSE_SCOPE.md).

Shadow основан на [Telegram-iOS](https://github.com/TelegramMessenger/Telegram-iOS), который [Telegram распространяет по GNU GPL v2 или поздней версии](https://telegram.org/apps). Распространяемый производный клиент, включая интегрированные изменения Shadow, сохраняет применимые права и требования GPL. Сторонние зависимости сохраняют собственные лицензии и уведомления об авторстве.

- При распространении производной сборки необходимо выполнять требования [GNU GPL](https://www.gnu.org/licenses/old-licenses/gpl-2.0.html), включая сохранение авторства и предоставление соответствующего исходного кода. Нельзя выдавать измененную сборку за официальную Shadow.
- Обозначения и оригинальное оформление Shadow защищаются в пределах прав их владельцев; лицензия на код не предоставляет права создавать ложное впечатление об официальной аффилиации.
- Для самостоятельных инструментов и сервисов могут применяться отдельные лицензии только при наличии соответствующих прав и с учетом зависимости от GPL-кода. Наличие кода в другом каталоге само по себе не означает исключения из GPL.
- Этот раздел не отменяет и не ограничивает права, уже предоставленные применимыми лицензиями. Условия использования Telegram API определяются [Telegram API Terms of Service](https://core.telegram.org/api/terms).

## English

Shadow is an independent, unofficial Telegram-iOS fork for iPhone and iPad. It adds appearance customization, chat and media tools, settings import/export, message screenshots, and installation/update diagnostics.

See the [release channel manifest](https://github.com/folzy1092/tgfork/blob/main/shadow-update.json) and [releases](https://github.com/folzy1092/tgfork/releases). A suitable signing identity and provisioning profiles are required for device installation. The distributed derivative client retains applicable GPL-2.0-or-later terms and third-party notices. Project branding does not imply official affiliation with Telegram. Independent components retain their applicable licenses; no additional restriction on GPL rights is imposed.

The original upstream compilation guide follows.

---

# Telegram iOS Source Code Compilation Guide

We welcome all developers to use our API and source code to create applications on our platform.
There are several things we require from **all developers** for the moment.

# Creating your Telegram Application

1. [**Obtain your own api_id**](https://core.telegram.org/api/obtaining_api_id) for your application.
2. Please **do not** use the name Telegram for your app — or make sure your users understand that it is unofficial.
3. Kindly **do not** use our standard logo (white paper plane in a blue circle) as your app's logo.
3. Please study our [**security guidelines**](https://core.telegram.org/mtproto/security_guidelines) and take good care of your users' data and privacy.
4. Please remember to publish **your** code too in order to comply with the licences.

# Quick Compilation Guide

## Get the Code

```
git clone --recursive -j8 https://github.com/TelegramMessenger/Telegram-iOS.git
```

## Setup Xcode

Install Xcode (directly from https://developer.apple.com/download/applications or using the App Store).

## Adjust Configuration

1. Generate a random identifier:
```
openssl rand -hex 8
```
2. Create a new Xcode project. Use `Telegram` as the Product Name. Use `org.{identifier from step 1}` as the Organization Identifier.
3. Open `Keychain Access` and navigate to `Certificates`. Locate `Apple Development: your@email.address (XXXXXXXXXX)` and double tap the certificate. Under `Details`, locate `Organizational Unit`. This is the Team ID.
4. Edit `build-system/template_minimal_development_configuration.json`. Use data from the previous steps.

## Generate an Xcode project

```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=build-system/template_minimal_development_configuration.json \
    --xcodeManagedCodesigning
```

# Advanced Compilation Guide

## Xcode

1. Copy and edit `build-system/appstore-configuration.json`.
2. Copy `build-system/fake-codesigning`. Create and download provisioning profiles, using the `profiles` folder as a reference for the entitlements.
3. Generate an Xcode project:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=configuration_from_step_1.json \
    --codesigningInformationPath=directory_from_step_2
```

## IPA

1. Repeat the steps from the previous section. Use distribution provisioning profiles.
2. Run:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    build \
    --configurationPath=...see previous section... \
    --codesigningInformationPath=...see previous section... \
    --buildNumber=100001 \
    --configuration=release_arm64
```

# FAQ

## Xcode is stuck at "build-request.json not updated yet"

Occasionally, you might observe the following message in your build log:
```
"/Users/xxx/Library/Developer/Xcode/DerivedData/Telegram-xxx/Build/Intermediates.noindex/XCBuildData/xxx.xcbuilddata/build-request.json" not updated yet, waiting...
```

Should this occur, simply cancel the ongoing build and initiate a new one.

## Telegram_xcodeproj: no such package 

Following a system restart, the auto-generated Xcode project might encounter a build failure accompanied by this error:
```
ERROR: Skipping '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj:Telegram_xcodeproj': no such package '@rules_xcodeproj_generated//generator/Telegram/Telegram_xcodeproj': BUILD file not found in directory 'generator/Telegram/Telegram_xcodeproj' of external repository @rules_xcodeproj_generated. Add a BUILD file to a directory to mark it as a package.
```

If you encounter this issue, re-run the project generation steps in the README.


# Tips

## Codesigning is not required for simulator-only builds

Add `--disableProvisioningProfiles`:
```
python3 build-system/Make/Make.py \
    --cacheDir="$HOME/telegram-bazel-cache" \
    generateProject \
    --configurationPath=path-to-configuration.json \
    --codesigningInformationPath=path-to-provisioning-data \
    --disableProvisioningProfiles
```

## Versions

Each release is built using a specific Xcode version (see `versions.json`). The helper script checks the versions of the installed software and reports an error if they don't match the ones specified in `versions.json`. It is possible to bypass these checks:

```
python3 build-system/Make/Make.py --overrideXcodeVersion build ... # Don't check the version of Xcode
```
