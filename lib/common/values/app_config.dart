import 'package:hugeicons_pro/hugeicons.dart';

import '../../pages/main/main_page.dart';
import '../../router/app_router.dart';

class AppConfig {
  static const String isDarkTheme = 'isDarkTheme';
  static const String isFloatBottom = 'isFloatBottom';
  static const String backgroundPath = 'backgroundPath';

  static final List<BottomData> bottomItems = [
    BottomData(HugeIconsStroke.home01, HugeIconsSolid.home01, AppRouter.home, '发现'),
    BottomData(HugeIconsStroke.search01, HugeIconsSolid.search02, AppRouter.search, '搜索'),
    BottomData(HugeIconsStroke.user, HugeIconsSolid.user, AppRouter.user, '我的'),
    BottomData(HugeIconsStroke.settings03, HugeIconsSolid.settings03, AppRouter.setting, '设置'),
  ];

  static const String userInfoKey = 'USER_INFO_KEY';
}
