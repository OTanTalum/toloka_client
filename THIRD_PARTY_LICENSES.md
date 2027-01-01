# Сторонні ліцензії

Код Кінотолоки поширюється за [GPL-3.0](LICENSE). Готові збірки містять ще й чужі компоненти, кожен зі своєю ліцензією. Повні тексти є в застосунку: «Налаштування» → «Ліцензії».

## Відео

| Збірка | Компонент | Ліцензія | Звідки |
|---|---|---|---|
| Android | mpv, FFmpeg | LGPL-3.0 або новіша | [media-kit/libmpv-android-video-build](https://github.com/media-kit/libmpv-android-video-build), v1.1.7 |
| Windows | mpv, FFmpeg | LGPL-3.0 або новіша | [media-kit/libmpv-win32-video-build](https://github.com/media-kit/libmpv-win32-video-build), 2023-09-24 |
| Linux | mpv, FFmpeg, x264, x265 та інші | GPL-2.0 або новіша й сумісні | Пакунки Ubuntu 24.04 |

Збірка для Linux містить GPL-компоненти, тому вся вона поширюється за GPL-3.0. Тексти ліцензій бібліотек Ubuntu лежать усередині AppImage в теці `licenses`, а точні версії пакунків — у `licenses/packages.txt`. Їхній початковий код є на [Launchpad](https://launchpad.net/ubuntu/noble/+source). Щоб побачити теку, розпакуйте файл:

```sh
./toloka-linux.AppImage --appimage-extract
```

## Торент-рушій

| Компонент | Ліцензія |
|---|---|
| [libtorrent](https://github.com/arvidn/libtorrent) | BSD-3-Clause |
| [libtorrent4j](https://github.com/aldenml/libtorrent4j) | MIT |
| [Boost](https://www.boost.org) (усередині libtorrent4j) | BSL-1.0 |
| [OpenSSL](https://www.openssl.org) (усередині libtorrent4j) | Apache-2.0 |
| [Kotlin](https://github.com/JetBrains/kotlin) | Apache-2.0 |
| [JSON-java](https://github.com/stleary/JSON-java) (Windows і Linux) | Суспільне надбання |
| [OpenJDK 21, збірка Temurin](https://github.com/adoptium/temurin21-binaries) (Windows і Linux) | GPL-2.0 з Classpath Exception; тексти в `engine/runtime/legal` |

## Застосунок

- [Flutter](https://github.com/flutter/flutter) — BSD-3-Clause.
- Пакунки з pub.dev — BSD, MIT, Apache-2.0 та MPL-2.0 (`dbus`, `nm`). Перелік і версії є в [pubspec.lock](pubspec.lock).
- Шрифт [Manrope](https://github.com/sharanda/manrope) — [SIL OFL 1.1](assets/fonts/OFL.txt).

## Дані й зображення

Описи, постери та дані про акторів надає [TMDB](https://www.themoviedb.org). Логотип TMDB належить TMDB і не поширюється за GPL.

This product uses the TMDB API but is not endorsed or certified by TMDB.

Переліки учасників кінонагород: [film-awards-db](https://github.com/fluzao/film-awards-db) (CC0, чотири записи MIT), Оскар — [oscar_data](https://github.com/DLu/oscar_data) (BSD-2-Clause), Еммі — статті [Вікіпедії](https://en.wikipedia.org) (CC BY-SA 4.0) і [Wikidata](https://www.wikidata.org) (CC0).

На скріншотах у README — вільні фільми [Blender Foundation](https://studio.blender.org/films/) (Creative Commons Attribution).
