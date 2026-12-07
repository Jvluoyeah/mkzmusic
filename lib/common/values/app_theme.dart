import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class AppTheme {
  static const String fontFamily = 'NotoSansSC';

  static ThemeData dark = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: const Color(0xFF2C2C2C),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
      selectedLabelStyle: const TextStyle(fontSize: 12),
      selectedIconTheme: IconThemeData(color: const Color(0XFF1ED760), size: 24.sp),
      unselectedIconTheme: IconThemeData(color: Colors.grey, size: 24.sp),
      unselectedItemColor: Colors.grey,
      selectedItemColor: const Color(0XFF1ED760),
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: const Color(0xFF2C2C2C),
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: Colors.white,
        fontSize: 18.sp,
        fontWeight: FontWeight.w500,
      ),
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.dark,
        statusBarIconBrightness: Brightness.light,
      ),
    ),
  );

  static ThemeData light = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: Colors.white,
    listTileTheme: const ListTileThemeData(iconColor: Color(0xFF2C2C2C)),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
      selectedLabelStyle: const TextStyle(fontSize: 12),
      selectedIconTheme: IconThemeData(color: const Color(0XFF1ED760), size: 24.sp),
      unselectedIconTheme: IconThemeData(color: const Color(0xFF656565), size: 24.sp),
      unselectedItemColor: const Color(0xFF656565),
      selectedItemColor: const Color(0XFF1ED760),
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: Colors.white,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: Colors.black,
        fontSize: 18.sp,
        fontWeight: FontWeight.w400,
      ),
      iconTheme: const IconThemeData(color: Colors.black),
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarBrightness: Brightness.light,
        statusBarIconBrightness: Brightness.dark,
      ),
    ),
  );
}
