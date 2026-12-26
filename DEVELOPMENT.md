# Розробка

Про будову застосунку написано в [ARCHITECTURE.md](ARCHITECTURE.md).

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

Обмін історією можна перевірити зі справжнім сервером, запустивши його поруч:

```sh
KINOTOLOKA_SERVER=http://127.0.0.1:8787 flutter test test/ui/shared_history_test.dart
```

Спільний перегляд так само перевіряє `test/together/live_test.dart`: кілька глядачів у реальному часі проходять зависання, обрив зв'язку, запізнення та повільний інтернет. Триває близько хвилини.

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

## Linux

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
