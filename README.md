# Кінотолока

[![Тести](https://github.com/OTanTalum/toloka_client/actions/workflows/test.yml/badge.svg)](https://github.com/OTanTalum/toloka_client/actions/workflows/test.yml)
[![Останній реліз](https://img.shields.io/github/v/release/OTanTalum/toloka_client?label=%D1%80%D0%B5%D0%BB%D1%96%D0%B7)](https://github.com/OTanTalum/toloka_client/releases/latest)
[![Ліцензія GPL-3.0](https://img.shields.io/badge/%D0%BB%D1%96%D1%86%D0%B5%D0%BD%D0%B7%D1%96%D1%8F-GPL--3.0-blue)](LICENSE)

Один пошук на трьох українських трекерах, із плеєром, який починає показ, поки файл ще завантажується. Працює на телефоні, планшеті, Android TV, Windows і Linux.

![Головний екран на комп'ютері](docs/screenshots/home.jpg)

## Завантажити

| Пристрій | Файл |
|---|---|
| Телефон, планшет або телевізор з Android | [toloka-arm64.apk](https://github.com/OTanTalum/toloka_client/releases/latest/download/toloka-arm64.apk) |
| Старіший Android, 32-розрядний, зокрема багато TV-стіків | [toloka-arm32.apk](https://github.com/OTanTalum/toloka_client/releases/latest/download/toloka-arm32.apk) |
| Windows 10 або 11 | [toloka-setup.exe](https://github.com/OTanTalum/toloka_client/releases/latest/download/toloka-setup.exe) |
| Linux: Ubuntu 24.04, Debian 13, Fedora 40, Mint 22, Arch або новіші | [toloka-linux.AppImage](https://github.com/OTanTalum/toloka_client/releases/latest/download/toloka-linux.AppImage) |

- **Android** попросить дозвіл на встановлення з невідомого джерела.
- **Windows** може показати попередження SmartScreen, бо інсталятор не має платного підпису.
- **Linux** не потребує встановлення: `chmod +x toloka-linux.AppImage`, потім запустіть файл.

Після запуску відкрийте «Налаштування» та увійдіть в Утопію, Толоку або Мазепу своїм акаунтом. Пароль надсилається лише на сайт трекера й не зберігається: на пристрої лишається зашифрована сесія. Далі застосунок оновлюється кнопкою «Оновити застосунок».

## Що вміє

- **Спільний пошук.** Шукає одразу на [Утопії](https://utp.to), [Толоці](https://toloka.to) та [Мазепі](https://mazepa.to) і збирає всі роздачі фільму в одну плитку. Є фільтри за якістю, українським звуком, роком і жанром.
- **Перегляд без очікування.** Відео вмикається, поки файл завантажується. Можна змінити якість, звукову доріжку й субтитри, а наступна серія запускається сама.
- **Сторінка фільму.** Опис, жанри, актори, знімальна група, скріншоти й рекомендації.
- **Радник.** Додайте до п'яти улюблених фільмів чи серіалів, і він підбере схожі.
- **Рандом.** Вибирає фільм за настроєм, якщо не знаєте, що ввімкнути.
- **Моє.** Обране, історія та місце, де зупинився перегляд.
- **Телевізор.** Окремий інтерфейс для пульта.
- **Комп'ютер.** Клавіатура й маленьке вікно поверх інших.

![Сторінка фільму на комп'ютері](docs/screenshots/title.jpg)

<p>
  <img src="docs/screenshots/phone-home.jpg" width="300" alt="Головний екран на телефоні">
  <img src="docs/screenshots/phone-title.jpg" width="300" alt="Сторінка фільму на телефоні">
</p>

## Клавіші на комп'ютері

| Клавіша | У плеєрі |
|---|---|
| Пробіл або клік | Пауза |
| ← → | 10 секунд назад або вперед |
| ↑ ↓ або коліщатко | Гучність |
| M | Без звуку |
| F або подвійний клік | Весь екран |
| P | Маленьке вікно без рамок поверх усіх вікон і назад |
| Esc | Вийти з маленького вікна або повного екрана, потім із плеєра |

Маленьке вікно можна тягнути за будь-яке місце відео й змінювати за краї та кути; подвійний клік повертає звичайне.

На інших екранах Esc, Alt+← і бокова кнопка миші повертають назад, F5 оновлює новинки, Ctrl+F відкриває пошук.

## Як це зроблено

Застосунок написано на Flutter. Торент-рушій на Kotlin використовує libtorrent, а відео показує mpv. Власного сервера немає: пошук, розбір сторінок і сортування відбуваються на пристрої. Докладніше в [ARCHITECTURE.md](ARCHITECTURE.md).

Спробувати без акаунтів можна в демонстраційному режимі з вигаданими роздачами. Потрібні Flutter 3.47+ та Android SDK:

```sh
flutter pub get
flutter run --dart-define=DEMO=true
```

Як складати, перевіряти й випускати версії, описано в [DEVELOPMENT.md](DEVELOPMENT.md).

## Відповідальне використання

Кінотолока — клієнт до сторонніх сайтів. Вона не зберігає й не розміщує фільмів і не обходить обмежень доступу. Поки ви дивитеся, застосунок також роздає завантажене іншим. Дивіться й роздавайте лише те, на що маєте право, і дотримуйтеся правил трекера та законів своєї країни.

Проєкт неофіційний і не пов'язаний з Утопією, Толокою, Мазепою чи TMDB.

## Ліцензія

Код поширюється за [GPL-3.0](LICENSE). Компоненти інших авторів перелічено в [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

<img src="assets/images/tmdb.png" width="120" alt="TMDB">

This product uses the TMDB API but is not endorsed or certified by TMDB.

На скріншотах — вільні фільми [Blender Foundation](https://studio.blender.org/films/).
