import 'installed_module.dart';

Uri? releasePage({required String source, required String id}) =>
    installedModule.page(source, id);
