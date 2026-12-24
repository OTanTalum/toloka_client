# toloka_client

Flutter-застосунок для пошуку релізів на Android-планшеті й телефоні. Працює також на Android TV з пульта. Показує новинки й шукає на Утопії (utp.to), Толоці (toloka.to) та Мазепі (mazepa.to), групує роздачі за фільмом, пам'ятає обране та місце, де зупинився перегляд, дає magnet-посилання та програє відео через P2P, поки файл послідовно завантажується. Рішення й подальші етапи описані в [ARCHITECTURE.md](ARCHITECTURE.md).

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

Після зміни таблиць у `lib/storage/database.dart` оновіть згенерований код:

```sh
dart run build_runner build
```

## Складання APK

```sh
flutter build apk --debug     # build/app/outputs/flutter-apk/app-debug.apk
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk
```

Щоб постери, широкі зображення, описи, жанри й актори бралися з каталогу TMDB, додайте ключ API (короткий v3 або токен v4) зі змінної середовища:

```sh
flutter build apk --release --dart-define=TMDB_API_KEY="$TMDB_API_KEY"
```

Без ключа зображення беруться лише зі сторінок роздач, а описів, жанрів і акторів немає. Не додавайте ключ у репозиторій; з готового APK його можна дістати, тож не публікуйте збірку там, де це важливо.

Release-збірка поки підписується debug-ключем із шаблону Flutter. Перед поширенням потрібно налаштувати власний ключ.
