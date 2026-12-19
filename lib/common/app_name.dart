import 'dart:ui';

String nameForLocale(Locale locale) =>
    locale.languageCode == 'zh' ? '月律' : 'Lunote';

String get appDisplayName => nameForLocale(PlatformDispatcher.instance.locale);
