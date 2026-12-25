# Кінотолока

Кінотолока — Flutter-застосунок для пошуку релізів на Android-планшеті й телефоні. Працює також на Android TV з пульта, на Windows і Linux. Показує новинки й шукає на Утопії (utp.to), Толоці (toloka.to) та Мазепі (mazepa.to), групує роздачі за фільмом, пам'ятає обране та місце, де зупинився перегляд, радить схожі фільми за кількома вибраними, вибирає випадковий за настроєм, дає magnet-посилання та програє відео через P2P, поки файл послідовно завантажується. Рішення й подальші етапи описані в [ARCHITECTURE.md](ARCHITECTURE.md).

## Запуск

Потрібні Flutter 3.47+ (Dart 3.13+) та Android SDK.

```sh
flutter pub get
flutter run
```

Далі відкрийте «Налаштування» в меню та увійдіть в Утопію, Толоку або Мазепу своїм логіном і паролем. Паролі не зберігаються, лишаються тільки зашифровані сесії.

### Без акаунтів

```sh
flutter run --dart-define=DEMO=true
```

Замість трекерів будуть вигадані релізи. Для «sintel» працюють magnet і перегляд: це вільний фільм Blender Foundation.

## Перевірка

```sh
flutter analyze
flutter test
```

Те саме GitHub Actions (`.github/workflows/test.yml`) запускає для кожного pull request і перед релізом: якщо щось не пройшло, реліз не вийде. Коли змінено `android/` або залежності, `android.yml` ще до злиття перевіряє, чи складається APK.

Після зміни таблиць у `lib/storage/database.dart` оновіть згенерований код:

```sh
dart run build_runner build
```

## Складання APK

```sh
flutter build apk --debug     # build/app/outputs/flutter-apk/app-debug.apk
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

Постери, широкі зображення, описи, жанри, ключові слова, рекомендації, актори, знімальна група й радник працюють через каталог TMDB. Його ключ API (короткий v3 або токен v4) вшивається під час складання, користувач про нього не знає:

```sh
flutter build apk --release --dart-define=TMDB_API_KEY="$TMDB_API_KEY"
```

Без ключа зображення беруться лише зі сторінок роздач, а описів, жанрів, добірок, рекомендацій, акторів і радника немає. Для релізів ключ лежить у секреті репозиторію `TMDB_API_KEY`; без нього реліз не збереться. Не додавайте ключ у репозиторій. З готового застосунку його можна дістати, тож якщо ним почне користуватися хтось інший, створіть новий на TMDB, оновіть секрет і випустіть нову версію.

## Windows

Потрібні Windows 10 чи 11, Visual Studio з C++ та ATL, JDK 21 і Gradle 8.14+.

```sh
gradle -p desktop_engine bundle    # торент-рушій із власною мінімальною Java
flutter build windows --release    # build/windows/x64/runner/Release
```

Те саме робить GitHub Actions (`.github/workflows/windows.yml`): архів `toloka-windows-x64` можна завантажити внизу сторінки запуску в розділі Artifacts.

Інсталятор складається на Linux з розпакованого архіву:

```sh
makensis -DAPP="$PWD/app" -DOUT="$PWD/toloka-setup.exe" windows/installer.nsi
```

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

У Linux клавіші й маленьке вікно ті самі.

На інших екранах Esc, Alt+← і бокова кнопка миші повертають назад, F5 оновлює новинки, Ctrl+F відкриває пошук.

## Linux

Застосунок — один файл `toloka-linux.AppImage` для 64-розрядних Intel та AMD: Ubuntu 24.04, Debian 13, Fedora 40, Linux Mint 22, Arch або новіші. Встановлювати нічого не треба:

```sh
chmod +x toloka-linux.AppImage
./toloka-linux.AppImage
```

Входи в трекери зберігає сховище ключів системи: GNOME Keyring або KWallet. Без нього входити доведеться після кожного запуску. Відео й база лежать у `~/.cache/io.github.otantalum.toloka_client` і `~/.local/share/io.github.otantalum.toloka_client`.

Для складання потрібні JDK 21, Gradle 8.14+ і бібліотеки з `.github/workflows/linux.yml`:

```sh
gradle -p desktop_engine bundle                       # торент-рушій
flutter build linux --release                         # build/linux/x64/release/bundle
linux/appimage/build.sh dist/toloka-linux.AppImage    # один файл з усіма бібліотеками
```

## Нова версія

Кнопка «Оновити застосунок» у «Налаштуваннях» бере найновіший [реліз на GitHub](https://github.com/OTanTalum/toloka_client/releases). Щоб випустити його, збільште `version` у `pubspec.yaml` (обидві частини, наприклад `1.2.0+3`) і злийте зміни в `main`. `.github/workflows/release.yml` складе APK, інсталятор та AppImage і опублікує реліз `v1.2.0`. Якщо версія не змінилася, нового релізу не буде.

## Підпис APK

Android ставить оновлення лише з тим самим підписом, що й у встановленого застосунку. Release-збірка підписується ключем `~/.android/debug.keystore`; для релізів він лежить у секреті репозиторію `ANDROID_KEYSTORE` (base64), а `release.yml` звіряє підпис готових APK перед публікацією. Інше місце ключа задає змінна `TOLOKA_KEYSTORE`. Не втратьте цей ключ і не додавайте його в репозиторій: з іншим застосунок доведеться видаляти й ставити заново.
