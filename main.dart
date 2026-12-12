// =============================================================================
// حساباتي (محفظتي سابقاً) — تطبيق تسجيل المصروفات والدخل (Flutter)
// النسخة المجمَّعة في ملف واحد للبناء على GitHub Actions.
// الملف يحتوي على التطبيق كاملاً: الألوان، النماذج، التخزين، الشاشات والعناصر.
// =============================================================================

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/material.dart' as m;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:crypto/crypto.dart' show Hmac, sha256;
import 'package:desktop_drop/desktop_drop.dart' show DropDoneDetails, DropFileItem, DropItemKind, DropTarget;
import 'package:file_picker/file_picker.dart' show FilePicker, FileType, PlatformFile;
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart' show OpenFilex, OpenResult, ResultType;
import 'package:local_auth/local_auth.dart' show LocalAuthentication;
import 'package:path_provider/path_provider.dart' show getApplicationSupportDirectory;
import 'package:shared_preferences/shared_preferences.dart';

part 'src/workspace.dart';
part 'src/notes.dart';
part 'src/tasks.dart';
part 'src/companies.dart';
part 'src/desktop_shell.dart';
part 'src/i18n.dart';
part 'src/i18n_en.dart';
part 'src/lock.dart';
part 'src/backgrounds.dart';
part 'src/note_table.dart';
part 'src/company_stats.dart';
part 'src/sync.dart';
part 'src/drive.dart';

// -----------------------------------------------------------------------------
// core/theme.dart
// -----------------------------------------------------------------------------

/// الخط الأساسي للتطبيق (مضمَّن داخل assets/fonts).
const String kFontFamily = 'IBMPlexSansArabic';

/// مدة ظهور رسائل التأكيد أسفل الشاشة (مثل «تم حذف العملية»). تنبيهات الميزانية تبقى أطول.
const Duration kSnackDuration = Duration(seconds: 1);

/// ألوان الهوية: أزرق لازوردي مستوحى من الحُلي المصرية مع لمسة ذهبية.
class AppColors {
  AppColors._();

  static const Color lapis = Color(0xFF1F3C88);
  static const Color lapisLight = Color(0xFF3A5FD0);
  static const Color lapisDeep = Color(0xFF13285E);
  static const Color gold = Color(0xFFE2A93B);
  static const Color goldSoft = Color(0xFFF6D58E);

  static const Color income = Color(0xFF067647);
  static const Color expense = Color(0xFFD92D20);
  static const Color transfer = Color(0xFF1570EF);
  static const Color warning = Color(0xFFF79009);
}

/// يعيد اللون بدرجة شفافية محددة (من 0 إلى 1) بطريقة تعمل على كل إصدارات Flutter.
Color fade(Color color, double opacity) {
  final double o = opacity < 0.0 ? 0.0 : (opacity > 1.0 ? 1.0 : opacity);
  return color.withAlpha((o * 255).round());
}

/// ألوان إضافية خاصة بالتطبيق (فاتح / داكن).
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.card,
    required this.cardBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.chip,
    required this.divider,
    required this.keypadKey,
    required this.shadow,
    required this.incomeText,
    required this.expenseText,
    required this.warningText,
  });

  final Color background;
  final Color card;
  final Color cardBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color chip;
  final Color divider;
  final Color keypadKey;
  final Color shadow;

  /// ألوان نصوص الدخل/المصروف/التحذير بتباين مناسب للقراءة في كل وضع.
  final Color incomeText;
  final Color expenseText;
  final Color warningText;

  static const AppPalette light = AppPalette(
    background: Color(0xFFF3F5FA),
    card: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE7EAF3),
    textPrimary: Color(0xFF101828),
    textSecondary: Color(0xFF475467),
    textMuted: Color(0xFF667085),
    chip: Color(0xFFEDF1FA),
    divider: Color(0xFFEAECF0),
    keypadKey: Color(0xFFF2F4F9),
    shadow: Color(0x121F3C88),
    incomeText: Color(0xFF067647),
    expenseText: Color(0xFFD92D20),
    warningText: Color(0xFFB54708),
  );

  // الداكن أسود قاتم محايد (لا رمادي مزرق) لراحة العين، مع نصوص بتباين يتجاوز 7:1.
  static const AppPalette dark = AppPalette(
    background: Color(0xFF050505),
    card: Color(0xFF111112),
    cardBorder: Color(0xFF242426),
    textPrimary: Color(0xFFF5F5F5),
    textSecondary: Color(0xFFC7C7CC),
    textMuted: Color(0xFF9C9CA3),
    chip: Color(0xFF1B1B1D),
    divider: Color(0xFF1F1F21),
    keypadKey: Color(0xFF1B1B1D),
    shadow: Color(0x66000000),
    incomeText: Color(0xFF4ADE80),
    expenseText: Color(0xFFFF7A70),
    warningText: Color(0xFFFDB022),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? card,
    Color? cardBorder,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? chip,
    Color? divider,
    Color? keypadKey,
    Color? shadow,
    Color? incomeText,
    Color? expenseText,
    Color? warningText,
  }) {
    return AppPalette(
      background: background ?? this.background,
      card: card ?? this.card,
      cardBorder: cardBorder ?? this.cardBorder,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      chip: chip ?? this.chip,
      divider: divider ?? this.divider,
      keypadKey: keypadKey ?? this.keypadKey,
      shadow: shadow ?? this.shadow,
      incomeText: incomeText ?? this.incomeText,
      expenseText: expenseText ?? this.expenseText,
      warningText: warningText ?? this.warningText,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      chip: Color.lerp(chip, other.chip, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      keypadKey: Color.lerp(keypadKey, other.keypadKey, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      incomeText: Color.lerp(incomeText, other.incomeText, t)!,
      expenseText: Color.lerp(expenseText, other.expenseText, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
    );
  }
}

/// اختصارات للوصول السريع للألوان من أي Widget.
extension ThemeContextX on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
  ColorScheme get colors => Theme.of(this).colorScheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// اللون الأساسي للأزرار الممتلئة (بنص أبيض) في الوضعين.
  Color get brand => isDark ? AppColors.lapisLight : AppColors.lapis;
}

class AppTheme {
  AppTheme._();

  static final ThemeData light = _build(Brightness.light);
  static final ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final bool isDark = brightness == Brightness.dark;
    final AppPalette palette = isDark ? AppPalette.dark : AppPalette.light;
    final Color primary = isDark ? const Color(0xFF8AA4FF) : AppColors.lapis;

    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: AppColors.lapis,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: isDark ? const Color(0xFF000000) : Colors.white,
      secondary: AppColors.gold,
      onSecondary: const Color(0xFF2B1D00),
      error: AppColors.expense,
      onError: Colors.white,
      surface: palette.card,
      onSurface: palette.textPrimary,
      // في الداكن: درجات سوداء محايدة للحوارات والقوائم بدل الأزرق الذي يولّده fromSeed.
      surfaceContainerLowest: isDark ? const Color(0xFF000000) : null,
      surfaceContainerLow: isDark ? const Color(0xFF0D0D0E) : null,
      surfaceContainer: isDark ? const Color(0xFF141415) : null,
      surfaceContainerHigh: isDark ? const Color(0xFF19191B) : null,
      surfaceContainerHighest: isDark ? const Color(0xFF222224) : null,
      surfaceTint: isDark ? Colors.transparent : null,
    );

    final ThemeData base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: kFontFamily,
      scaffoldBackgroundColor: palette.background,
      canvasColor: palette.background,
      dividerColor: palette.divider,
      splashColor: fade(primary, 0.08),
      highlightColor: fade(primary, 0.04),
      extensions: <ThemeExtension<dynamic>>[palette],
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF1C1C1E) : const Color(0xFF1D2939),
        contentTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
        actionTextColor: AppColors.goldSoft,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.card,
        modalBackgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: palette.textMuted,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: fade(primary, 0.25),
        selectionHandleColor: primary,
      ),
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: palette.textPrimary,
        displayColor: palette.textPrimary,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// core/app_icons.dart
// -----------------------------------------------------------------------------

/// سجل الأيقونات المستخدمة في التصنيفات والحسابات.
/// نحفظ "مفتاح" الأيقونة فقط في البيانات حتى تبقى الأيقونات ثابتة
/// (وهذا يسمح لـ Flutter بتقليص ملف الأيقونات عند بناء نسخة الإصدار).
class AppIcons {
  AppIcons._();

  static const Map<String, IconData> all = <String, IconData>{
    'restaurant': Icons.restaurant_rounded,
    'coffee': Icons.local_cafe_rounded,
    'basket': Icons.shopping_basket_rounded,
    'cart': Icons.shopping_cart_rounded,
    'car': Icons.directions_car_rounded,
    'bus': Icons.directions_bus_rounded,
    'fuel': Icons.local_gas_station_rounded,
    'receipt': Icons.receipt_long_rounded,
    'bolt': Icons.bolt_rounded,
    'water': Icons.water_drop_rounded,
    'wifi': Icons.wifi_rounded,
    'phone': Icons.phone_android_rounded,
    'home': Icons.home_rounded,
    'build': Icons.build_rounded,
    'health': Icons.medical_services_rounded,
    'pharmacy': Icons.local_pharmacy_rounded,
    'school': Icons.school_rounded,
    'book': Icons.menu_book_rounded,
    'bag': Icons.shopping_bag_rounded,
    'clothes': Icons.checkroom_rounded,
    'movie': Icons.movie_rounded,
    'celebration': Icons.celebration_rounded,
    'sports': Icons.sports_soccer_rounded,
    'fitness': Icons.fitness_center_rounded,
    'travel': Icons.flight_rounded,
    'gift': Icons.card_giftcard_rounded,
    'charity': Icons.volunteer_activism_rounded,
    'pets': Icons.pets_rounded,
    'child': Icons.child_care_rounded,
    'beauty': Icons.spa_rounded,
    'games': Icons.sports_esports_rounded,
    'subscriptions': Icons.subscriptions_rounded,
    'salary': Icons.work_rounded,
    'laptop': Icons.laptop_mac_rounded,
    'trophy': Icons.emoji_events_rounded,
    'trending': Icons.trending_up_rounded,
    'redeem': Icons.redeem_rounded,
    'savings': Icons.savings_rounded,
    'cash': Icons.payments_rounded,
    'bank': Icons.account_balance_rounded,
    'wallet': Icons.account_balance_wallet_rounded,
    'card': Icons.credit_card_rounded,
    'mobile_wallet': Icons.phone_iphone_rounded,
    'more': Icons.more_horiz_rounded,
    'category': Icons.category_rounded,
  };

  /// الأيقونات المقترحة عند إنشاء تصنيف.
  static const List<String> categoryKeys = <String>[
    'restaurant', 'coffee', 'basket', 'cart', 'car', 'bus', 'fuel', 'receipt',
    'bolt', 'water', 'wifi', 'phone', 'home', 'build', 'health', 'pharmacy',
    'school', 'book', 'bag', 'clothes', 'movie', 'celebration', 'sports',
    'fitness', 'travel', 'gift', 'charity', 'pets', 'child', 'beauty', 'games',
    'subscriptions', 'salary', 'laptop', 'trophy', 'trending', 'redeem',
    'savings', 'more', 'category',
  ];

  /// الأيقونات المقترحة عند إنشاء حساب.
  static const List<String> accountKeys = <String>[
    'cash', 'bank', 'wallet', 'card', 'mobile_wallet', 'savings', 'salary', 'home',
  ];

  static IconData of(String key) => all[key] ?? Icons.category_rounded;
}

/// لوحة ألوان التصنيفات والحسابات (نحفظ رقم اللون فقط).
class AppSwatches {
  AppSwatches._();

  static const List<Color> all = <Color>[
    Color(0xFFF97316), // 0 برتقالي
    Color(0xFF22C55E), // 1 أخضر
    Color(0xFF3B82F6), // 2 أزرق
    Color(0xFF8B5CF6), // 3 بنفسجي
    Color(0xFF14B8A6), // 4 تركوازي
    Color(0xFFEF4444), // 5 أحمر
    Color(0xFF6366F1), // 6 نيلي
    Color(0xFFEC4899), // 7 وردي
    Color(0xFFF59E0B), // 8 كهرماني
    Color(0xFFF43F5E), // 9 قرمزي
    Color(0xFF10B981), // 10 زمردي
    Color(0xFF64748B), // 11 رمادي
    Color(0xFF06B6D4), // 12 سماوي
    Color(0xFF16A34A), // 13 أخضر غامق
    Color(0xFF2563EB), // 14 أزرق غامق
    Color(0xFFDC2626), // 15 أحمر غامق
    Color(0xFFB7791F), // 16 ذهبي
    Color(0xFF0EA5E9), // 17 أزرق فاتح
  ];

  static Color at(int index) => all[index.abs() % all.length];
}

// -----------------------------------------------------------------------------
// core/formatters.dart
// -----------------------------------------------------------------------------

/// أدوات تنسيق الأرقام والمبالغ والنصوص العربية.
class Fmt {
  Fmt._();

  /// علامة اتجاه (من اليسار لليمين) تمنع انقلاب الإشارة السالبة داخل النص العربي.
  static const String _lrm = '‎';

  static const String _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const String _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

  /// 1234.5 => "1,234.5"
  static String number(double value, {int decimals = 2}) {
    if (value.isNaN || value.isInfinite) return '0';
    final String fixed = value.abs().toStringAsFixed(decimals);
    final bool negative = value < 0 && double.parse(fixed) != 0;
    final List<String> parts = fixed.split('.');
    String fraction = parts.length > 1 ? parts[1] : '';
    while (fraction.endsWith('0')) {
      fraction = fraction.substring(0, fraction.length - 1);
    }
    final String grouped = groupThousands(parts[0]);
    return '${negative ? '-' : ''}$grouped${fraction.isEmpty ? '' : '.$fraction'}';
  }

  /// يضيف فواصل الآلاف لسلسلة أرقام صحيحة: "1234567" => "1,234,567"
  static String groupThousands(String digits) {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      final int remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) buffer.write(',');
    }
    return buffer.toString();
  }

  /// مبلغ مع العملة: "1,250 ج.م" (الإشارة تُحدَّد تلقائياً أو تُمرَّر صراحةً).
  static String money(double value, String currency, {String sign = ''}) {
    final String s = sign.isNotEmpty ? sign : (value < 0 ? '-' : '');
    return '$_lrm$s${number(value.abs())}$_lrm $currency';
  }

  /// مبلغ بإشارة + أو - حسب نوعه.
  static String signedMoney(double value, String currency, {required bool positive}) {
    return money(value.abs(), currency, sign: positive ? '+' : '-');
  }

  /// صيغة مختصرة للأرقام الكبيرة: 12500 => "12.5 ألف"
  static String compact(double value) {
    final double v = value.abs();
    final String sign = value < 0 ? '-' : '';
    if (v >= 1000000) return '$sign${_short(v / 1000000)} مليون';
    if (v >= 10000) return '$sign${_short(v / 1000)} ألف';
    return '$sign${number(v, decimals: 0)}';
  }

  static String _short(double v) {
    final String s = v.toStringAsFixed(v >= 100 ? 0 : 1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  /// 0.456 => "46%"
  static String percent(double ratio) {
    if (ratio.isNaN || ratio.isInfinite) return '0%';
    return '${(ratio * 100).round()}%';
  }

  /// صيغة خام بدون فواصل (تُستخدم داخل لوحة الأرقام): 1250.5
  static String plain(double value) {
    String out = value.toStringAsFixed(2);
    if (out.contains('.')) {
      while (out.endsWith('0')) {
        out = out.substring(0, out.length - 1);
      }
      if (out.endsWith('.')) out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /// يحوّل الأرقام العربية (٠-٩) والفارسية إلى أرقام إنجليزية.
  static String normalizeDigits(String input) {
    final StringBuffer buffer = StringBuffer();
    for (final String ch in input.split('')) {
      final int arabic = _arabicDigits.indexOf(ch);
      if (arabic >= 0) {
        buffer.write(arabic);
        continue;
      }
      final int persian = _persianDigits.indexOf(ch);
      if (persian >= 0) {
        buffer.write(persian);
        continue;
      }
      if (ch == '٫') {
        buffer.write('.');
      } else if (ch == '٬') {
        buffer.write(',');
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  /// توحيد الكتابة العربية للبحث والمطابقة (الهمزات، التاء المربوطة، التشكيل...).
  static String normalizeArabic(String input) {
    String s = input.toLowerCase();
    s = s.replaceAll(RegExp('[ً-ْـ]'), '');
    s = s.replaceAll(RegExp('[أإآ]'), 'ا');
    s = s.replaceAll('ة', 'ه');
    s = s.replaceAll('ى', 'ي');
    return s;
  }

  /// قراءة مبلغ مكتوب بأي صيغة أرقام. يعيد null إن لم يكن رقماً صالحاً.
  static double? parseAmount(String input) {
    final String s = normalizeDigits(input).replaceAll(',', '').replaceAll(' ', '').trim();
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }
}

// -----------------------------------------------------------------------------
// core/dates.dart
// -----------------------------------------------------------------------------

/// نوع الفترة الزمنية المستخدمة في الإحصائيات والملخصات.
enum PeriodKind { week, month, year }

/// فترة زمنية [start, end) — النهاية غير مشمولة.
class Period {
  const Period(this.start, this.end, this.kind);

  final DateTime start;
  final DateTime end;
  final PeriodKind kind;

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  int get dayCount => AppDates.daysBetween(start, end);

  @override
  bool operator ==(Object other) =>
      other is Period && other.start == start && other.end == end && other.kind == kind;

  @override
  int get hashCode => Object.hash(start, end, kind);
}

/// أدوات التواريخ باللغة العربية (أسماء الشهور المستخدمة في مصر).
class AppDates {
  AppDates._();

  static const List<String> months = <String>[
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];

  /// بترتيب DateTime.weekday (الاثنين = 1).
  static const List<String> weekdays = <String>[
    'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد',
  ];

  static const List<String> weekdayInitials = <String>['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// عدد الأيام بين تاريخين (بدون تأثر بالتوقيت الصيفي).
  static int daysBetween(DateTime from, DateTime to) {
    final DateTime a = DateTime.utc(from.year, from.month, from.day);
    final DateTime b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  static String weekday(DateTime d) => weekdays[d.weekday - 1];

  static String dayMonth(DateTime d) => '${d.day} ${months[d.month - 1]}';

  static String dayMonthYear(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  static String monthYear(DateTime d) => '${months[d.month - 1]} ${d.year}';

  static String fullDate(DateTime d) => '${weekday(d)}، ${dayMonthYear(d)}';

  static String time(DateTime d) {
    final int hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final String minute = d.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${d.hour < 12 ? 'ص' : 'م'}';
  }

  /// "اليوم" / "أمس" / "الخميس 3 ديسمبر"
  static String relativeDay(DateTime d, {DateTime? now}) {
    final DateTime ref = now ?? DateTime.now();
    final int diff = daysBetween(d, ref);
    if (diff == 0) return 'اليوم';
    if (diff == 1) return 'أمس';
    if (diff == -1) return 'غداً';
    final String label = '${weekday(d)} ${dayMonth(d)}';
    return d.year == ref.year ? label : '$label ${d.year}';
  }

  static String greeting([DateTime? now]) {
    final int h = (now ?? DateTime.now()).hour;
    return (h >= 5 && h < 12) ? 'صباح الخير' : 'مساء الخير';
  }

  /// الشهر المالي: يبدأ من يوم [startDay] (1..28).
  static Period monthPeriod(DateTime ref, int startDay) {
    final DateTime start = ref.day >= startDay
        ? DateTime(ref.year, ref.month, startDay)
        : DateTime(ref.year, ref.month - 1, startDay);
    final DateTime end = DateTime(start.year, start.month + 1, startDay);
    return Period(start, end, PeriodKind.month);
  }

  /// الأسبوع يبدأ يوم السبت.
  static Period weekPeriod(DateTime ref) {
    final DateTime d = dateOnly(ref);
    final int diff = (d.weekday - DateTime.saturday + 7) % 7;
    final DateTime start = DateTime(d.year, d.month, d.day - diff);
    return Period(start, DateTime(start.year, start.month, start.day + 7), PeriodKind.week);
  }

  static Period yearPeriod(DateTime ref) =>
      Period(DateTime(ref.year), DateTime(ref.year + 1), PeriodKind.year);

  static Period periodOf(PeriodKind kind, DateTime ref, int startDay) {
    return switch (kind) {
      PeriodKind.week => weekPeriod(ref),
      PeriodKind.month => monthPeriod(ref, startDay),
      PeriodKind.year => yearPeriod(ref),
    };
  }

  /// الانتقال للفترة السابقة (-1) أو التالية (+1).
  static Period shiftPeriod(Period p, int offset, int startDay) {
    return switch (p.kind) {
      PeriodKind.week =>
        weekPeriod(DateTime(p.start.year, p.start.month, p.start.day + 7 * offset)),
      PeriodKind.month =>
        monthPeriod(DateTime(p.start.year, p.start.month + offset, p.start.day), startDay),
      PeriodKind.year => yearPeriod(DateTime(p.start.year + offset)),
    };
  }

  static DateTime lastDay(Period p) => DateTime(p.end.year, p.end.month, p.end.day - 1);

  static String periodLabel(Period p, int startDay) {
    return switch (p.kind) {
      PeriodKind.week => '${dayMonth(p.start)} - ${dayMonth(lastDay(p))}',
      PeriodKind.month => startDay == 1
          ? monthYear(p.start)
          : '${dayMonth(p.start)} - ${dayMonth(lastDay(p))}',
      PeriodKind.year => '${p.start.year}',
    };
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String isoDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  static String isoDateTime(DateTime d) => '${isoDate(d)} ${_two(d.hour)}:${_two(d.minute)}';
}

// -----------------------------------------------------------------------------
// core/calculator.dart
// -----------------------------------------------------------------------------

/// آلة حاسبة صغيرة لإدخال المبالغ بعمليات حسابية: مثل 120+45×2
class Calculator {
  Calculator._();

  static const int _maxLength = 28;
  static const int _maxIntegerDigits = 9;

  static bool isOperator(String ch) => ch == '+' || ch == '-' || ch == '×' || ch == '÷';

  static bool hasOperator(String expr) {
    for (int i = 0; i < expr.length; i++) {
      if (isOperator(expr[i])) return true;
    }
    return false;
  }

  /// الرمز الظاهر على المفتاح.
  static String displaySymbol(String key) => key == '-' ? '−' : key;

  /// يطبّق ضغطة مفتاح على التعبير الحالي ويعيد التعبير الجديد.
  static String input(String expr, String key) {
    if (key == 'back') {
      return expr.isEmpty ? expr : expr.substring(0, expr.length - 1);
    }
    if (isOperator(key)) {
      if (expr.isEmpty) return expr;
      final String last = expr[expr.length - 1];
      if (isOperator(last) || last == '.') {
        return expr.substring(0, expr.length - 1) + key;
      }
      if (expr.length >= _maxLength) return expr;
      return expr + key;
    }

    final String current = _lastNumber(expr);
    if (key == '.') {
      if (current.contains('.')) return expr;
      if (current.isEmpty) return '${expr}0.';
      return '$expr.';
    }

    // رقم
    if (expr.length >= _maxLength) return expr;
    if (current == '0') {
      return expr.substring(0, expr.length - 1) + key;
    }
    if (current.contains('.')) {
      final int decimals = current.length - current.indexOf('.') - 1;
      if (decimals >= 2) return expr;
    } else if (current.length >= _maxIntegerDigits) {
      return expr;
    }
    return expr + key;
  }

  static String _lastNumber(String expr) {
    int i = expr.length - 1;
    while (i >= 0 && !isOperator(expr[i])) {
      i--;
    }
    return expr.substring(i + 1);
  }

  /// يحسب قيمة التعبير مع مراعاة أولوية الضرب والقسمة.
  /// يعيد null في حالة القسمة على صفر.
  static double? evaluate(String expr) {
    String e = expr;
    while (e.isNotEmpty && (isOperator(e[e.length - 1]) || e[e.length - 1] == '.')) {
      e = e.substring(0, e.length - 1);
    }
    if (e.isEmpty) return 0.0;

    final List<double> numbers = <double>[];
    final List<String> ops = <String>[];
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < e.length; i++) {
      final String ch = e[i];
      if (isOperator(ch)) {
        numbers.add(double.tryParse(buffer.toString()) ?? 0.0);
        buffer.clear();
        ops.add(ch);
      } else {
        buffer.write(ch);
      }
    }
    numbers.add(double.tryParse(buffer.toString()) ?? 0.0);

    // المرحلة الأولى: الضرب والقسمة
    final List<double> terms = <double>[numbers.first];
    final List<String> addOps = <String>[];
    for (int i = 0; i < ops.length; i++) {
      final String op = ops[i];
      final double next = numbers[i + 1];
      if (op == '×') {
        terms[terms.length - 1] = terms.last * next;
      } else if (op == '÷') {
        if (next == 0) return null;
        terms[terms.length - 1] = terms.last / next;
      } else {
        addOps.add(op);
        terms.add(next);
      }
    }

    // المرحلة الثانية: الجمع والطرح
    double result = terms.first;
    for (int i = 0; i < addOps.length; i++) {
      result = addOps[i] == '+' ? result + terms[i + 1] : result - terms[i + 1];
    }
    return result;
  }

  /// تنسيق رقم واحد أثناء الكتابة مع الحفاظ على العلامة العشرية: "1250." => "1,250."
  static String prettyNumber(String raw) {
    if (raw.isEmpty) return '';
    final int dot = raw.indexOf('.');
    if (dot < 0) return Fmt.groupThousands(raw);
    return '${Fmt.groupThousands(raw.substring(0, dot))}${raw.substring(dot)}';
  }

  /// تنسيق التعبير كاملاً للعرض: "1250+45×2" => "1,250 + 45 × 2"
  static String prettyExpression(String expr) {
    final StringBuffer out = StringBuffer();
    final StringBuffer number = StringBuffer();
    for (int i = 0; i < expr.length; i++) {
      final String ch = expr[i];
      if (isOperator(ch)) {
        out.write(prettyNumber(number.toString()));
        number.clear();
        out.write(' ${displaySymbol(ch)} ');
      } else {
        number.write(ch);
      }
    }
    out.write(prettyNumber(number.toString()));
    return out.toString().trim();
  }
}

// -----------------------------------------------------------------------------
// core/ids.dart
// -----------------------------------------------------------------------------

final math.Random _random = math.Random();
int _counter = 0;

/// معرّف فريد قصير لكل عنصر (عملية، تصنيف، حساب...).
String newId() {
  _counter = (_counter + 1) % 1296;
  final int micros = DateTime.now().microsecondsSinceEpoch;
  final String rand = _random.nextInt(0x7fffffff).toRadixString(36);
  return '${micros.toRadixString(36)}${_counter.toRadixString(36)}$rand';
}

// -----------------------------------------------------------------------------
// core/smart_parser.dart
// -----------------------------------------------------------------------------

/// نتيجة تحليل جملة الإدخال الذكي.
class SmartEntryResult {
  const SmartEntryResult({
    required this.amount,
    required this.type,
    required this.category,
    required this.account,
    required this.date,
    required this.note,
  });

  final double? amount;
  final TxType type;
  final TxCategory? category;
  final Account? account;
  final DateTime date;
  final String note;
}

/// "الإدخال الذكي": يفهم جملة قصيرة مثل «غدا 85» أو «+5000 مرتب» أو
/// «بنزين ٣٠٠ فيزا امبارح» ويستخرج منها المبلغ والنوع والتصنيف والحساب واليوم.
class SmartParser {
  SmartParser._();

  static const List<String> _incomeMarkers = <String>[
    'قبضت', 'استلمت', 'جالي', 'وصلني', 'اتحولي', 'كسبت', 'دخل',
  ];
  static const List<String> _yesterdayWords = <String>['امبارح', 'مبارح', 'امس', 'البارحه'];
  static const List<String> _todayWords = <String>['النهارده', 'انهارده', 'اليوم', 'دلوقتي'];
  static const List<String> _thousandWords = <String>['الف', 'الاف', 'k'];
  static const List<String> _currencyWords = <String>[
    'ج', 'جم', 'ج.م', 'جنيه', 'جنيها', 'جنيهات', 'egp', 'le',
  ];
  static const List<String> _prefixes = <String>['وال', 'بال', 'فال', 'لل', 'ال', 'و', 'ب', 'ل'];

  /// كل الصيغ الممكنة للكلمة بعد حذف أدوات مثل "ال" و"بال" و"لل".
  static Set<String> _forms(String word) {
    final Set<String> forms = <String>{word};
    for (final String p in _prefixes) {
      if (word.startsWith(p) && word.length - p.length >= 2) {
        forms.add(word.substring(p.length));
      }
    }
    return forms;
  }

  static int _score(List<String> keywords, String text, List<Set<String>> words) {
    int score = 0;
    final Set<String> seen = <String>{};
    for (final String raw in keywords) {
      final String kw = Fmt.normalizeArabic(raw.trim());
      if (kw.isEmpty || !seen.add(kw)) continue;
      if (kw.contains(' ')) {
        if (' $text '.contains(' $kw ')) score += 3;
        continue;
      }
      bool exact = false;
      for (final Set<String> forms in words) {
        if (forms.contains(kw)) {
          exact = true;
          break;
        }
      }
      if (exact) {
        score += 2;
        continue;
      }
      if (kw.length < 4) continue;
      for (final Set<String> forms in words) {
        final bool partial = forms.any(
          (String f) => f.length >= 4 && (f.startsWith(kw) || kw.startsWith(f)),
        );
        if (partial) {
          score += 1;
          break;
        }
      }
    }
    return score;
  }

  static SmartEntryResult parse(
    String input, {
    required List<TxCategory> categories,
    required List<Account> accounts,
    DateTime? now,
  }) {
    final DateTime clock = now ?? DateTime.now();
    String text = Fmt.normalizeDigits(input).trim();

    bool forcedIncome = false;
    if (text.startsWith('+')) {
      forcedIncome = true;
      text = text.substring(1).trim();
    }

    // إزالة فواصل الآلاف: 1,500 => 1500
    String previous;
    do {
      previous = text;
      text = text.replaceAllMapped(
        RegExp(r'(\d),(\d{3})(?!\d)'),
        (Match m) => '${m.group(1)}${m.group(2)}',
      );
    } while (text != previous);

    final RegExpMatch? numberMatch = RegExp(r'\d+(?:\.\d+)?').firstMatch(text);
    final String? numberText = numberMatch?.group(0);
    double? amount = numberText == null ? null : double.tryParse(numberText);

    final String normalizedAll = Fmt.normalizeArabic(text);
    int dayOffset = 0;
    if (normalizedAll.contains('اول امبارح') || normalizedAll.contains('اول امس')) {
      dayOffset = 2;
    }

    final List<String> tokens =
        text.split(RegExp(r'\s+')).where((String t) => t.isNotEmpty).toList();
    final List<String> kept = <String>[];
    bool amountConsumed = false;
    bool previousWasAmount = false;
    double multiplier = 1.0;

    for (final String token in tokens) {
      final String norm = Fmt.normalizeArabic(token);
      if (!amountConsumed && numberText != null && token.contains(numberText)) {
        amountConsumed = true;
        previousWasAmount = true;
        final String rest = token.replaceFirst(numberText, '');
        final String restNorm = Fmt.normalizeArabic(rest);
        if (rest.isEmpty || _currencyWords.contains(restNorm)) continue;
        if (_thousandWords.contains(restNorm)) {
          multiplier = 1000.0;
          continue;
        }
        kept.add(rest);
        continue;
      }
      if (previousWasAmount && _thousandWords.contains(norm)) {
        multiplier = 1000.0;
        previousWasAmount = false;
        continue;
      }
      previousWasAmount = false;
      if (_currencyWords.contains(norm)) continue;
      if (dayOffset == 2 && (norm == 'اول' || _yesterdayWords.contains(norm))) continue;
      if (_yesterdayWords.contains(norm)) {
        if (dayOffset == 0) dayOffset = 1;
        continue;
      }
      if (_todayWords.contains(norm)) continue;
      kept.add(token);
    }

    if (amount != null) {
      amount = (amount * multiplier * 100).roundToDouble() / 100;
    }

    final List<Set<String>> words =
        kept.map((String t) => _forms(Fmt.normalizeArabic(t))).toList();
    final String keptText = Fmt.normalizeArabic(kept.join(' '));

    // نوع العملية
    TxType type = forcedIncome ? TxType.income : TxType.expense;
    bool incomeHint = false;
    if (!forcedIncome) {
      for (final Set<String> forms in words) {
        if (forms.any(_incomeMarkers.contains)) {
          incomeHint = true;
          break;
        }
      }
    }
    final bool onlyIncome = forcedIncome || incomeHint;

    // التصنيف: المصروفات أولاً ثم الدخل (عند التساوي يُفضَّل المصروف)
    final List<TxCategory> ordered = <TxCategory>[
      ...categories.where((TxCategory c) => c.type == TxType.expense),
      ...categories.where((TxCategory c) => c.type == TxType.income),
    ];
    TxCategory? best;
    int bestScore = 0;
    for (final TxCategory c in ordered) {
      if (onlyIncome && c.type != TxType.income) continue;
      final int s = _score(<String>[c.name, ...c.keywords], keptText, words);
      if (s > bestScore) {
        best = c;
        bestScore = s;
      }
    }
    if (best != null) {
      type = best.type;
    } else if (onlyIncome) {
      type = TxType.income;
    }

    // الحساب
    Account? account;
    int accountScore = 0;
    for (final Account a in accounts) {
      final int s = _score(<String>[a.name, ...a.keywords], keptText, words);
      if (s > accountScore) {
        account = a;
        accountScore = s;
      }
    }

    // الملاحظة = الكلمات المتبقية بعد حذف كلمات الحساب
    List<String> noteTokens = kept;
    if (account != null) {
      final Set<String> accountWords = <String>{};
      for (final String k in <String>[account.name, ...account.keywords]) {
        for (final String w in Fmt.normalizeArabic(k).split(' ')) {
          if (w.isNotEmpty) accountWords.add(w);
        }
      }
      noteTokens = kept
          .where((String t) => !_forms(Fmt.normalizeArabic(t)).any(accountWords.contains))
          .toList();
    }

    final DateTime date = DateTime(
      clock.year,
      clock.month,
      clock.day - dayOffset,
      clock.hour,
      clock.minute,
    );

    return SmartEntryResult(
      amount: amount,
      type: type,
      category: best,
      account: account,
      date: date,
      note: noteTokens.join(' ').trim(),
    );
  }
}

// -----------------------------------------------------------------------------
// models/tx_type.dart
// -----------------------------------------------------------------------------

/// نوع العملية: مصروف / دخل / تحويل بين الحسابات.
enum TxType { expense, income, transfer }

extension TxTypeX on TxType {
  String get label => switch (this) {
        TxType.expense => 'مصروف',
        TxType.income => 'دخل',
        TxType.transfer => 'تحويل',
      };

  String get pluralLabel => switch (this) {
        TxType.expense => 'المصروفات',
        TxType.income => 'الدخل',
        TxType.transfer => 'التحويلات',
      };

  Color get color => switch (this) {
        TxType.expense => AppColors.expense,
        TxType.income => AppColors.income,
        TxType.transfer => AppColors.transfer,
      };

  IconData get icon => switch (this) {
        TxType.expense => Icons.north_east_rounded,
        TxType.income => Icons.south_west_rounded,
        TxType.transfer => Icons.swap_horiz_rounded,
      };
}

/// تكرار العملية التلقائي.
enum RepeatFrequency { none, daily, weekly, monthly, yearly }

extension RepeatFrequencyX on RepeatFrequency {
  String get label => switch (this) {
        RepeatFrequency.none => 'بدون تكرار',
        RepeatFrequency.daily => 'يومياً',
        RepeatFrequency.weekly => 'أسبوعياً',
        RepeatFrequency.monthly => 'شهرياً',
        RepeatFrequency.yearly => 'سنوياً',
      };
}

/// قراءة قيمة enum من اسمها بأمان (مع قيمة احتياطية).
T enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final T value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

// -----------------------------------------------------------------------------
// models/category.dart
// -----------------------------------------------------------------------------

/// تصنيف المصروف أو الدخل.
class TxCategory {
  const TxCategory({
    required this.id,
    required this.name,
    required this.type,
    required this.iconKey,
    required this.colorIndex,
    this.keywords = const <String>[],
    this.budget,
    this.isSystem = false,
  });

  final String id;
  final String name;
  final TxType type;
  final String iconKey;
  final int colorIndex;

  /// كلمات يتعرف بها "الإدخال الذكي" على التصنيف تلقائياً.
  final List<String> keywords;

  /// ميزانية شهرية اختيارية (للمصروفات).
  final double? budget;

  /// تصنيف أساسي لا يمكن حذفه (مثل "أخرى").
  final bool isSystem;

  IconData get icon => AppIcons.of(iconKey);
  Color get color => AppSwatches.at(colorIndex);
  bool get hasBudget => budget != null && budget! > 0;

  TxCategory copyWith({
    String? name,
    TxType? type,
    String? iconKey,
    int? colorIndex,
    List<String>? keywords,
    double? budget,
    bool clearBudget = false,
  }) {
    return TxCategory(
      id: id,
      name: name ?? this.name,
      type: type ?? this.type,
      iconKey: iconKey ?? this.iconKey,
      colorIndex: colorIndex ?? this.colorIndex,
      keywords: keywords ?? this.keywords,
      budget: clearBudget ? null : (budget ?? this.budget),
      isSystem: isSystem,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'type': type.name,
        'icon': iconKey,
        'color': colorIndex,
        'keywords': keywords,
        'budget': budget,
        'system': isSystem,
      };

  factory TxCategory.fromJson(Map<String, dynamic> json) {
    return TxCategory(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? 'تصنيف',
      type: enumByName(TxType.values, json['type'], TxType.expense),
      iconKey: (json['icon'] as String?) ?? 'category',
      colorIndex: (json['color'] as num?)?.toInt() ?? 0,
      keywords: (json['keywords'] as List<dynamic>?)?.map((dynamic e) => e.toString()).toList() ??
          const <String>[],
      budget: (json['budget'] as num?)?.toDouble(),
      isSystem: json['system'] == true,
    );
  }
}

// -----------------------------------------------------------------------------
// models/account.dart
// -----------------------------------------------------------------------------

/// حساب أو محفظة (كاش، بنك، محفظة إلكترونية...).
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorIndex,
    this.initialBalance = 0.0,
    this.keywords = const <String>[],
  });

  final String id;
  final String name;
  final String iconKey;
  final int colorIndex;

  /// الرصيد الافتتاحي قبل تسجيل أي عملية.
  final double initialBalance;

  /// كلمات يتعرف بها الإدخال الذكي على الحساب (مثل: فيزا، فودافون كاش).
  final List<String> keywords;

  IconData get icon => AppIcons.of(iconKey);
  Color get color => AppSwatches.at(colorIndex);

  Account copyWith({
    String? name,
    String? iconKey,
    int? colorIndex,
    double? initialBalance,
    List<String>? keywords,
  }) {
    return Account(
      id: id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      colorIndex: colorIndex ?? this.colorIndex,
      initialBalance: initialBalance ?? this.initialBalance,
      keywords: keywords ?? this.keywords,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'icon': iconKey,
        'color': colorIndex,
        'initialBalance': initialBalance,
        'keywords': keywords,
      };

  factory Account.fromJson(Map<String, dynamic> json) {
    return Account(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? 'حساب',
      iconKey: (json['icon'] as String?) ?? 'wallet',
      colorIndex: (json['color'] as num?)?.toInt() ?? 14,
      initialBalance: (json['initialBalance'] as num?)?.toDouble() ?? 0.0,
      keywords: (json['keywords'] as List<dynamic>?)?.map((dynamic e) => e.toString()).toList() ??
          const <String>[],
    );
  }
}

// -----------------------------------------------------------------------------
// models/wallet_transaction.dart
// -----------------------------------------------------------------------------

/// عملية مالية واحدة (مصروف / دخل / تحويل).
class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    this.toAccountId,
    required this.date,
    this.note = '',
    this.recurringId,
    required this.createdAt,
  });

  final String id;
  final TxType type;
  final double amount;

  /// فارغ في حالة التحويل.
  final String categoryId;

  /// الحساب المصدر (أو حساب العملية).
  final String accountId;

  /// الحساب المستلم في حالة التحويل فقط.
  final String? toAccountId;

  final DateTime date;
  final String note;

  /// إن كانت العملية مُنشأة من قاعدة تكرار.
  final String? recurringId;

  final DateTime createdAt;

  bool get isTransfer => type == TxType.transfer;

  WalletTransaction copyWith({
    String? id,
    double? amount,
    String? categoryId,
    String? accountId,
    DateTime? date,
    String? note,
    DateTime? createdAt,
  }) {
    return WalletTransaction(
      id: id ?? this.id,
      type: type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId,
      date: date ?? this.date,
      note: note ?? this.note,
      recurringId: recurringId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'amount': amount,
        'categoryId': categoryId,
        'accountId': accountId,
        'toAccountId': toAccountId,
        'date': date.toIso8601String(),
        'note': note,
        'recurringId': recurringId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory WalletTransaction.fromJson(Map<String, dynamic> json) {
    final DateTime now = DateTime.now();
    return WalletTransaction(
      id: json['id'] as String,
      type: enumByName(TxType.values, json['type'], TxType.expense),
      amount: (json['amount'] as num).toDouble(),
      categoryId: (json['categoryId'] as String?) ?? '',
      accountId: (json['accountId'] as String?) ?? '',
      toAccountId: json['toAccountId'] as String?,
      date: DateTime.tryParse((json['date'] as String?) ?? '') ?? now,
      note: (json['note'] as String?) ?? '',
      recurringId: json['recurringId'] as String?,
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? now,
    );
  }
}

// -----------------------------------------------------------------------------
// models/quick_template.dart
// -----------------------------------------------------------------------------

/// اختصار سريع: يسجّل عملية متكررة الاستخدام بلمسة واحدة.
class QuickTemplate {
  const QuickTemplate({
    required this.id,
    required this.title,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    this.note = '',
  });

  final String id;
  final String title;
  final TxType type;
  final double amount;
  final String categoryId;
  final String accountId;
  final String note;

  QuickTemplate copyWith({
    String? title,
    TxType? type,
    double? amount,
    String? categoryId,
    String? accountId,
    String? note,
  }) {
    return QuickTemplate(
      id: id,
      title: title ?? this.title,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId ?? this.accountId,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'type': type.name,
        'amount': amount,
        'categoryId': categoryId,
        'accountId': accountId,
        'note': note,
      };

  factory QuickTemplate.fromJson(Map<String, dynamic> json) {
    return QuickTemplate(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? 'اختصار',
      type: enumByName(TxType.values, json['type'], TxType.expense),
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      categoryId: (json['categoryId'] as String?) ?? '',
      accountId: (json['accountId'] as String?) ?? '',
      note: (json['note'] as String?) ?? '',
    );
  }
}

// -----------------------------------------------------------------------------
// models/recurring_rule.dart
// -----------------------------------------------------------------------------

/// قاعدة عملية متكررة (إيجار شهري، اشتراك، مرتب...).
class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    this.toAccountId,
    this.note = '',
    required this.frequency,
    required this.nextDate,
    required this.anchorDay,
    this.active = true,
  });

  /// ينشئ قاعدة من عملية مسجلة؛ أول موعد قادم يكون بعد تاريخ العملية.
  factory RecurringRule.fromTransaction(
    WalletTransaction tx,
    RepeatFrequency frequency, {
    required String id,
  }) {
    final RecurringRule rule = RecurringRule(
      id: id,
      type: tx.type,
      amount: tx.amount,
      categoryId: tx.categoryId,
      accountId: tx.accountId,
      toAccountId: tx.toAccountId,
      note: tx.note,
      frequency: frequency,
      nextDate: tx.date,
      anchorDay: tx.date.day,
    );
    return rule.copyWith(nextDate: rule.nextOccurrence(tx.date));
  }

  final String id;
  final TxType type;
  final double amount;
  final String categoryId;
  final String accountId;
  final String? toAccountId;
  final String note;
  final RepeatFrequency frequency;
  final DateTime nextDate;

  /// يوم الشهر الأصلي (للحفاظ عليه في الشهور القصيرة).
  final int anchorDay;
  final bool active;

  DateTime nextOccurrence(DateTime from) {
    return switch (frequency) {
      RepeatFrequency.none => from,
      RepeatFrequency.daily => DateTime(from.year, from.month, from.day + 1, from.hour, from.minute),
      RepeatFrequency.weekly => DateTime(from.year, from.month, from.day + 7, from.hour, from.minute),
      RepeatFrequency.monthly => _addMonths(from, 1),
      RepeatFrequency.yearly => _addMonths(from, 12),
    };
  }

  DateTime _addMonths(DateTime d, int months) {
    final int total = d.month - 1 + months;
    final int year = d.year + total ~/ 12;
    final int month = total % 12 + 1;
    final int lastDay = DateTime(year, month + 1, 0).day;
    final int day = anchorDay > lastDay ? lastDay : anchorDay;
    return DateTime(year, month, day, d.hour, d.minute);
  }

  RecurringRule copyWith({
    DateTime? nextDate,
    bool? active,
    String? categoryId,
  }) {
    return RecurringRule(
      id: id,
      type: type,
      amount: amount,
      categoryId: categoryId ?? this.categoryId,
      accountId: accountId,
      toAccountId: toAccountId,
      note: note,
      frequency: frequency,
      nextDate: nextDate ?? this.nextDate,
      anchorDay: anchorDay,
      active: active ?? this.active,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'amount': amount,
        'categoryId': categoryId,
        'accountId': accountId,
        'toAccountId': toAccountId,
        'note': note,
        'frequency': frequency.name,
        'nextDate': nextDate.toIso8601String(),
        'anchorDay': anchorDay,
        'active': active,
      };

  factory RecurringRule.fromJson(Map<String, dynamic> json) {
    final DateTime next = DateTime.tryParse((json['nextDate'] as String?) ?? '') ?? DateTime.now();
    return RecurringRule(
      id: json['id'] as String,
      type: enumByName(TxType.values, json['type'], TxType.expense),
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      categoryId: (json['categoryId'] as String?) ?? '',
      accountId: (json['accountId'] as String?) ?? '',
      toAccountId: json['toAccountId'] as String?,
      note: (json['note'] as String?) ?? '',
      frequency: enumByName(RepeatFrequency.values, json['frequency'], RepeatFrequency.monthly),
      nextDate: next,
      anchorDay: (json['anchorDay'] as num?)?.toInt() ?? next.day,
      active: json['active'] != false,
    );
  }
}

// -----------------------------------------------------------------------------
// models/app_settings.dart
// -----------------------------------------------------------------------------

/// تفضيلات المستخدم.
class AppSettings {
  const AppSettings({
    this.currency = 'ج.م',
    this.themeMode = ThemeMode.system,
    this.monthStartDay = 1,
    this.monthlyBudget,
    this.hideAmounts = false,
    this.defaultAccountId,
  });

  final String currency;
  final ThemeMode themeMode;

  /// يوم بداية الشهر المالي (1..28) — مفيد لمن يُصرف راتبه في يوم محدد.
  final int monthStartDay;

  /// الميزانية الشهرية الإجمالية (اختيارية).
  final double? monthlyBudget;

  /// إخفاء الأرصدة في الشاشة الرئيسية.
  final bool hideAmounts;

  final String? defaultAccountId;

  bool get hasBudget => monthlyBudget != null && monthlyBudget! > 0;

  AppSettings copyWith({
    String? currency,
    ThemeMode? themeMode,
    int? monthStartDay,
    double? monthlyBudget,
    bool clearBudget = false,
    bool? hideAmounts,
    String? defaultAccountId,
  }) {
    return AppSettings(
      currency: currency ?? this.currency,
      themeMode: themeMode ?? this.themeMode,
      monthStartDay: monthStartDay ?? this.monthStartDay,
      monthlyBudget: clearBudget ? null : (monthlyBudget ?? this.monthlyBudget),
      hideAmounts: hideAmounts ?? this.hideAmounts,
      defaultAccountId: defaultAccountId ?? this.defaultAccountId,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'currency': currency,
        'themeMode': themeMode.name,
        'monthStartDay': monthStartDay,
        'monthlyBudget': monthlyBudget,
        'hideAmounts': hideAmounts,
        'defaultAccountId': defaultAccountId,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final int day = (json['monthStartDay'] as num?)?.toInt() ?? 1;
    return AppSettings(
      currency: (json['currency'] as String?) ?? 'ج.م',
      themeMode: enumByName(ThemeMode.values, json['themeMode'], ThemeMode.system),
      monthStartDay: day < 1 ? 1 : (day > 28 ? 28 : day),
      monthlyBudget: (json['monthlyBudget'] as num?)?.toDouble(),
      hideAmounts: json['hideAmounts'] == true,
      defaultAccountId: json['defaultAccountId'] as String?,
    );
  }
}

// -----------------------------------------------------------------------------
// data/local_storage.dart
// -----------------------------------------------------------------------------

/// حفظ كل بيانات التطبيق محلياً على الجهاز (بدون إنترنت).
class LocalStorage {
  static const String _key = 'mahfazti.data.v1';

  Future<Map<String, dynamic>?> read() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return null;
  }

  Future<void> writeRaw(String json) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, json);
  }
}

// -----------------------------------------------------------------------------
// data/defaults.dart
// -----------------------------------------------------------------------------

/// البيانات الافتراضية عند أول تشغيل (مناسبة للاستخدام في مصر).
class Defaults {
  Defaults._();

  static const String otherExpenseId = 'exp_other';
  static const String otherIncomeId = 'inc_other';

  static const String cashId = 'acc_cash';
  static const String bankId = 'acc_bank';
  static const String walletId = 'acc_wallet';

  static List<TxCategory> categories() => <TxCategory>[
        // ---------- المصروفات ----------
        const TxCategory(
          id: 'exp_food',
          name: 'طعام وشراب',
          type: TxType.expense,
          iconKey: 'restaurant',
          colorIndex: 0,
          keywords: <String>[
            'أكل', 'غدا', 'غداء', 'فطار', 'فطور', 'عشا', 'عشاء', 'مطعم', 'قهوة', 'كافيه',
            'شاي', 'سندوتش', 'ساندويتش', 'بيتزا', 'برجر', 'كشري', 'فول', 'طعمية', 'حلويات',
            'دليفري', 'طلبات', 'عصير', 'مشروب', 'مشروبات', 'كافتيريا', 'شاورما',
          ],
        ),
        const TxCategory(
          id: 'exp_groceries',
          name: 'سوبر ماركت',
          type: TxType.expense,
          iconKey: 'basket',
          colorIndex: 1,
          keywords: <String>[
            'سوبر', 'سوبرماركت', 'سوبر ماركت', 'ماركت', 'خضار', 'خضروات', 'فاكهة', 'لحمة',
            'لحوم', 'فراخ', 'سمك', 'عيش', 'بقالة', 'تموين', 'منظفات', 'بيض', 'لبن', 'جبنة',
            'رز', 'زيت', 'سكر',
          ],
        ),
        const TxCategory(
          id: 'exp_transport',
          name: 'مواصلات',
          type: TxType.expense,
          iconKey: 'car',
          colorIndex: 2,
          keywords: <String>[
            'مواصلات', 'تاكسي', 'أوبر', 'كريم', 'ديدي', 'مترو', 'أتوبيس', 'ميكروباص',
            'توك توك', 'بنزين', 'سولار', 'جراج', 'ركنة', 'قطر', 'قطار', 'موقف', 'كارتة',
            'غسيل العربية', 'عربية',
          ],
        ),
        const TxCategory(
          id: 'exp_bills',
          name: 'فواتير',
          type: TxType.expense,
          iconKey: 'receipt',
          colorIndex: 3,
          keywords: <String>[
            'فاتورة', 'فواتير', 'كهرباء', 'كهربا', 'مياه', 'ميه', 'غاز', 'نت', 'انترنت',
            'رصيد', 'كارت شحن', 'شحن', 'باقة', 'تليفون', 'موبايل', 'راوتر',
          ],
        ),
        const TxCategory(
          id: 'exp_housing',
          name: 'السكن',
          type: TxType.expense,
          iconKey: 'home',
          colorIndex: 4,
          keywords: <String>[
            'إيجار', 'سكن', 'شقة', 'صيانة', 'سباك', 'كهربائي', 'نجار', 'نقاش', 'عفش',
            'أثاث', 'أجهزة', 'مفروشات', 'بواب', 'زبالة',
          ],
        ),
        const TxCategory(
          id: 'exp_health',
          name: 'صحة وعلاج',
          type: TxType.expense,
          iconKey: 'health',
          colorIndex: 5,
          keywords: <String>[
            'دكتور', 'طبيب', 'دوا', 'دواء', 'أدوية', 'صيدلية', 'تحاليل', 'تحليل', 'أشعة',
            'كشف', 'مستشفى', 'عيادة', 'علاج', 'أسنان', 'نظارة',
          ],
        ),
        const TxCategory(
          id: 'exp_education',
          name: 'تعليم',
          type: TxType.expense,
          iconKey: 'school',
          colorIndex: 6,
          keywords: <String>[
            'كورس', 'دورة', 'كتب', 'كتاب', 'دروس', 'درس', 'مدرسة', 'جامعة', 'سنتر',
            'ملازم', 'مصاريف دراسية',
          ],
        ),
        const TxCategory(
          id: 'exp_shopping',
          name: 'تسوّق وملابس',
          type: TxType.expense,
          iconKey: 'bag',
          colorIndex: 7,
          keywords: <String>[
            'لبس', 'هدوم', 'ملابس', 'جزمة', 'حذاء', 'شنطة', 'تيشيرت', 'بنطلون', 'قميص',
            'فستان', 'إكسسوار', 'ساعة', 'أمازون', 'نون', 'تسوق', 'شوبينج',
          ],
        ),
        const TxCategory(
          id: 'exp_fun',
          name: 'ترفيه',
          type: TxType.expense,
          iconKey: 'celebration',
          colorIndex: 8,
          keywords: <String>[
            'سينما', 'خروجة', 'فسحة', 'رحلة', 'مصيف', 'نادي', 'جيم', 'نتفليكس', 'شاهد',
            'اشتراك', 'ألعاب', 'بلايستيشن', 'حفلة', 'مسرح',
          ],
        ),
        const TxCategory(
          id: 'exp_gifts',
          name: 'هدايا ومناسبات',
          type: TxType.expense,
          iconKey: 'gift',
          colorIndex: 9,
          keywords: <String>['هدية', 'هدايا', 'عيدية', 'مناسبة', 'فرح', 'نقطة', 'عيد ميلاد', 'ورد'],
        ),
        const TxCategory(
          id: 'exp_charity',
          name: 'صدقات وزكاة',
          type: TxType.expense,
          iconKey: 'charity',
          colorIndex: 10,
          keywords: <String>['صدقة', 'زكاة', 'تبرع', 'خير'],
        ),
        const TxCategory(
          id: otherExpenseId,
          name: 'أخرى',
          type: TxType.expense,
          iconKey: 'more',
          colorIndex: 11,
          isSystem: true,
        ),

        // ---------- الدخل ----------
        const TxCategory(
          id: 'inc_salary',
          name: 'الراتب',
          type: TxType.income,
          iconKey: 'salary',
          colorIndex: 13,
          keywords: <String>['مرتب', 'راتب', 'قبض', 'قبضت'],
        ),
        const TxCategory(
          id: 'inc_freelance',
          name: 'عمل حر',
          type: TxType.income,
          iconKey: 'laptop',
          colorIndex: 12,
          keywords: <String>['فريلانس', 'عمل حر', 'شغل حر', 'مشروع', 'عميل', 'استشارة'],
        ),
        const TxCategory(
          id: 'inc_bonus',
          name: 'مكافآت',
          type: TxType.income,
          iconKey: 'trophy',
          colorIndex: 8,
          keywords: <String>['مكافأة', 'مكافاة', 'حافز', 'حوافز', 'بونص', 'عمولة', 'أوفر تايم'],
        ),
        const TxCategory(
          id: 'inc_invest',
          name: 'استثمار',
          type: TxType.income,
          iconKey: 'trending',
          colorIndex: 6,
          keywords: <String>['أرباح', 'فوائد', 'فوايد', 'شهادة', 'شهادات', 'أسهم', 'استثمار', 'عائد'],
        ),
        const TxCategory(
          id: 'inc_gifts',
          name: 'هدايا',
          type: TxType.income,
          iconKey: 'redeem',
          colorIndex: 7,
          keywords: <String>['هدية', 'عيدية'],
        ),
        const TxCategory(
          id: otherIncomeId,
          name: 'دخل آخر',
          type: TxType.income,
          iconKey: 'savings',
          colorIndex: 11,
          isSystem: true,
        ),
      ];

  static List<Account> accounts() => <Account>[
        const Account(
          id: cashId,
          name: 'كاش',
          iconKey: 'cash',
          colorIndex: 13,
          keywords: <String>['كاش', 'نقدي', 'نقدا', 'فلوس'],
        ),
        const Account(
          id: bankId,
          name: 'البنك',
          iconKey: 'bank',
          colorIndex: 14,
          keywords: <String>[
            'بنك', 'فيزا', 'visa', 'كارت', 'بطاقة', 'كريدت', 'ماستر', 'ميزة', 'تحويل بنكي', 'atm',
          ],
        ),
        const Account(
          id: walletId,
          name: 'محفظة إلكترونية',
          iconKey: 'mobile_wallet',
          colorIndex: 15,
          keywords: <String>[
            'فودافون كاش', 'فودافون', 'انستاباي', 'instapay', 'محفظة', 'اتصالات كاش',
            'اورنج كاش', 'وي باي', 'فوري', 'فاليو',
          ],
        ),
      ];

  static List<QuickTemplate> templates() => <QuickTemplate>[
        const QuickTemplate(
          id: 'tpl_transport',
          title: 'مواصلات',
          type: TxType.expense,
          amount: 20,
          categoryId: 'exp_transport',
          accountId: cashId,
        ),
        const QuickTemplate(
          id: 'tpl_coffee',
          title: 'قهوة',
          type: TxType.expense,
          amount: 40,
          categoryId: 'exp_food',
          accountId: cashId,
        ),
        const QuickTemplate(
          id: 'tpl_recharge',
          title: 'شحن رصيد',
          type: TxType.expense,
          amount: 50,
          categoryId: 'exp_bills',
          accountId: walletId,
        ),
      ];
}

// -----------------------------------------------------------------------------
// data/demo_data.dart
// -----------------------------------------------------------------------------

/// بيانات تجريبية واقعية لآخر شهرين ونصف تقريباً لاستعراض مزايا التطبيق.
class DemoData {
  DemoData._();

  static List<WalletTransaction> transactions(DateTime now) {
    final math.Random rnd = math.Random(7);
    final List<WalletTransaction> list = <WalletTransaction>[];
    final DateTime today = DateTime(now.year, now.month, now.day);

    T pick<T>(List<T> items) => items[rnd.nextInt(items.length)];

    double between(int min, int max, {int step = 5}) {
      final int steps = (max - min) ~/ step;
      return (min + rnd.nextInt(steps + 1) * step).toDouble();
    }

    void add(
      TxType type,
      double amount,
      String categoryId,
      String accountId,
      DateTime date,
      String note, {
      String? to,
    }) {
      if (date.isAfter(now)) return;
      list.add(WalletTransaction(
        id: newId(),
        type: type,
        amount: amount,
        categoryId: categoryId,
        accountId: accountId,
        toAccountId: to,
        date: date,
        note: note,
        createdAt: date,
      ));
    }

    for (int back = 0; back < 80; back++) {
      final DateTime day = DateTime(today.year, today.month, today.day - back);
      DateTime at(int hour, int minute) => DateTime(day.year, day.month, day.day, hour, minute);

      if (day.day == 1) {
        add(TxType.income, 18500, 'inc_salary', Defaults.bankId, at(9, 0),
            'مرتب ${AppDates.months[day.month - 1]}');
      }
      if (day.day == 3) {
        add(TxType.expense, 5500, 'exp_housing', Defaults.bankId, at(11, 30), 'إيجار الشقة');
      }
      if (day.day == 5) {
        add(TxType.transfer, 4000, '', Defaults.bankId, at(13, 10), 'سحب من ماكينة ATM',
            to: Defaults.cashId);
      }
      if (day.day == 7) {
        add(TxType.expense, 640, 'exp_bills', Defaults.walletId, at(19, 5), 'فاتورة الكهرباء');
        add(TxType.expense, 450, 'exp_bills', Defaults.walletId, at(19, 12), 'باقة الإنترنت المنزلي');
      }
      if (day.day == 10) {
        add(TxType.expense, 150, 'exp_bills', Defaults.walletId, at(10, 40), 'شحن رصيد الموبايل');
      }
      if (day.day == 18) {
        add(TxType.income, 3500, 'inc_freelance', Defaults.walletId, at(16, 0), 'تصميم شعار لعميل');
      }
      if (day.day == 20) {
        add(TxType.transfer, 2000, '', Defaults.bankId, at(12, 0), 'سحب من ماكينة ATM',
            to: Defaults.cashId);
      }
      if (day.day == 25 && rnd.nextBool()) {
        add(TxType.income, 1200, 'inc_bonus', Defaults.bankId, at(14, 0), 'حافز شهري');
      }

      if (rnd.nextDouble() < 0.8) {
        add(TxType.expense, between(15, 60), 'exp_transport', Defaults.cashId,
            at(8, 15 + rnd.nextInt(40)), pick(<String>['مترو', 'ميكروباص', 'أوبر للشغل', 'تاكسي']));
      }
      if (rnd.nextDouble() < 0.75) {
        add(
          TxType.expense,
          between(40, 260),
          'exp_food',
          pick(<String>[Defaults.cashId, Defaults.walletId]),
          at(13 + rnd.nextInt(8), rnd.nextInt(60)),
          pick(<String>['غدا في الشغل', 'قهوة', 'كشري', 'عشا مع الأصحاب', 'حلويات', 'فطار']),
        );
      }
      if (day.weekday == DateTime.friday) {
        add(TxType.expense, between(650, 1600, step: 50), 'exp_groceries', Defaults.bankId,
            at(18, 30), 'طلبات البيت من السوبر ماركت');
      }
      if (rnd.nextDouble() < 0.07) {
        add(TxType.expense, between(350, 1500, step: 50), 'exp_shopping', Defaults.bankId,
            at(20, 0), pick(<String>['تيشيرت وبنطلون', 'حذاء رياضي', 'شنطة']));
      }
      if (rnd.nextDouble() < 0.09) {
        add(TxType.expense, between(120, 600, step: 10), 'exp_fun', Defaults.cashId, at(21, 0),
            pick(<String>['سينما', 'خروجة مع العائلة', 'اشتراك الجيم']));
      }
      if (rnd.nextDouble() < 0.05) {
        add(TxType.expense, between(150, 700, step: 10), 'exp_health', Defaults.cashId,
            at(17, 30), pick(<String>['صيدلية', 'كشف دكتور']));
      }
      if (day.weekday == DateTime.friday && rnd.nextBool()) {
        add(TxType.expense, between(50, 200, step: 10), 'exp_charity', Defaults.cashId,
            at(12, 45), 'صدقة');
      }
      if (rnd.nextDouble() < 0.03) {
        add(TxType.expense, between(200, 800, step: 50), 'exp_gifts', Defaults.walletId,
            at(19, 0), 'هدية عيد ميلاد');
      }
    }
    return list;
  }

  /// قاعدة متكررة تجريبية: الإيجار الشهري يوم 3.
  static RecurringRule rentRule(DateTime now) {
    DateTime next = DateTime(now.year, now.month, 3, 11, 30);
    if (!next.isAfter(now)) next = DateTime(now.year, now.month + 1, 3, 11, 30);
    return RecurringRule(
      id: newId(),
      type: TxType.expense,
      amount: 5500,
      categoryId: 'exp_housing',
      accountId: Defaults.bankId,
      note: 'إيجار الشقة',
      frequency: RepeatFrequency.monthly,
      nextDate: next,
      anchorDay: 3,
    );
  }
}

// -----------------------------------------------------------------------------
// data/wallet_store.dart
// -----------------------------------------------------------------------------

/// ملخص فترة: إجمالي الدخل والمصروف وعدد العمليات.
class PeriodSummary {
  const PeriodSummary({required this.income, required this.expense, required this.count});

  final double income;
  final double expense;
  final int count;

  double get net => income - expense;
}

/// مخزن الحالة الرئيسي للتطبيق: كل العمليات والحسابات والتصنيفات والإعدادات.
class WalletStore extends ChangeNotifier {
  WalletStore(this._storage);

  final LocalStorage _storage;
  Future<void> _writeQueue = Future<void>.value();

  List<WalletTransaction> _transactions = <WalletTransaction>[];
  List<TxCategory> _categories = <TxCategory>[];
  List<Account> _accounts = <Account>[];
  List<QuickTemplate> _templates = <QuickTemplate>[];
  List<RecurringRule> _recurring = <RecurringRule>[];
  AppSettings _settings = const AppSettings();
  Map<String, double>? _balanceCache;

  // ---------------------------------------------------------------------------
  // القراءة
  // ---------------------------------------------------------------------------

  /// العمليات مرتبة من الأحدث للأقدم.
  UnmodifiableListView<WalletTransaction> get transactions =>
      UnmodifiableListView<WalletTransaction>(_transactions);
  UnmodifiableListView<TxCategory> get categories => UnmodifiableListView<TxCategory>(_categories);
  UnmodifiableListView<Account> get accounts => UnmodifiableListView<Account>(_accounts);
  UnmodifiableListView<QuickTemplate> get templates =>
      UnmodifiableListView<QuickTemplate>(_templates);
  UnmodifiableListView<RecurringRule> get recurring =>
      UnmodifiableListView<RecurringRule>(_recurring);

  AppSettings get settings => _settings;
  String get currency => _settings.currency;
  bool get hideAmounts => _settings.hideAmounts;
  bool get hasTransactions => _transactions.isNotEmpty;

  Period get currentMonth => AppDates.monthPeriod(DateTime.now(), _settings.monthStartDay);

  List<TxCategory> categoriesOf(TxType type) =>
      _categories.where((TxCategory c) => c.type == type).toList();

  TxCategory? categoryById(String? id) {
    if (id == null) return null;
    for (final TxCategory c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Account? accountById(String? id) {
    if (id == null) return null;
    for (final Account a in _accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  String get defaultAccountId {
    final String? id = _settings.defaultAccountId;
    if (id != null && accountById(id) != null) return id;
    return _accounts.isNotEmpty ? _accounts.first.id : '';
  }

  /// أرصدة كل الحسابات (محسوبة مرة واحدة ثم محفوظة مؤقتاً).
  Map<String, double> get balances => _balanceCache ??= _computeBalances();

  double balanceOf(String accountId) => balances[accountId] ?? 0.0;

  double get totalBalance =>
      _accounts.fold<double>(0.0, (double sum, Account a) => sum + balanceOf(a.id));

  Map<String, double> _computeBalances() {
    final Map<String, double> result = <String, double>{
      for (final Account a in _accounts) a.id: a.initialBalance,
    };
    for (final WalletTransaction t in _transactions) {
      switch (t.type) {
        case TxType.income:
          result[t.accountId] = (result[t.accountId] ?? 0.0) + t.amount;
        case TxType.expense:
          result[t.accountId] = (result[t.accountId] ?? 0.0) - t.amount;
        case TxType.transfer:
          result[t.accountId] = (result[t.accountId] ?? 0.0) - t.amount;
          final String? to = t.toAccountId;
          if (to != null) result[to] = (result[to] ?? 0.0) + t.amount;
      }
    }
    return result;
  }

  PeriodSummary summary(Period period) {
    double income = 0.0;
    double expense = 0.0;
    int count = 0;
    for (final WalletTransaction t in _transactions) {
      if (!period.contains(t.date)) continue;
      count++;
      if (t.type == TxType.income) {
        income += t.amount;
      } else if (t.type == TxType.expense) {
        expense += t.amount;
      }
    }
    return PeriodSummary(income: income, expense: expense, count: count);
  }

  double totalOf(Period period, TxType type) {
    double total = 0.0;
    for (final WalletTransaction t in _transactions) {
      if (t.type == type && period.contains(t.date)) total += t.amount;
    }
    return total;
  }

  int countOf(Period period, TxType type) {
    int count = 0;
    for (final WalletTransaction t in _transactions) {
      if (t.type == type && period.contains(t.date)) count++;
    }
    return count;
  }

  Map<String, double> categoryTotals(Period period, TxType type) {
    final Map<String, double> totals = <String, double>{};
    for (final WalletTransaction t in _transactions) {
      if (t.type != type || !period.contains(t.date)) continue;
      totals[t.categoryId] = (totals[t.categoryId] ?? 0.0) + t.amount;
    }
    return totals;
  }

  double spentInCategory(String categoryId, Period period) {
    double total = 0.0;
    for (final WalletTransaction t in _transactions) {
      if (t.type == TxType.expense && t.categoryId == categoryId && period.contains(t.date)) {
        total += t.amount;
      }
    }
    return total;
  }

  /// قيم الرسم البياني: لكل يوم في الأسبوع/الشهر، أو لكل شهر في السنة.
  List<double> seriesFor(Period period, TxType type) {
    if (period.kind == PeriodKind.year) {
      final List<double> months = List<double>.filled(12, 0.0);
      for (final WalletTransaction t in _transactions) {
        if (t.type == type && period.contains(t.date)) months[t.date.month - 1] += t.amount;
      }
      return months;
    }
    final int n = period.dayCount;
    final List<double> days = List<double>.filled(n, 0.0);
    for (final WalletTransaction t in _transactions) {
      if (t.type != type || !period.contains(t.date)) continue;
      final int i = AppDates.daysBetween(period.start, t.date);
      if (i >= 0 && i < n) days[i] += t.amount;
    }
    return days;
  }

  List<WalletTransaction> topTransactions(Period period, TxType type, {int limit = 5}) {
    final List<WalletTransaction> list = _transactions
        .where((WalletTransaction t) => t.type == type && period.contains(t.date))
        .toList()
      ..sort((WalletTransaction a, WalletTransaction b) => b.amount.compareTo(a.amount));
    return list.take(limit).toList();
  }

  int usageOfCategory(String id) =>
      _transactions.where((WalletTransaction t) => t.categoryId == id).length;

  int usageOfAccount(String id) => _transactions
      .where((WalletTransaction t) => t.accountId == id || t.toAccountId == id)
      .length;

  /// التصنيفات مرتبة حسب الأكثر استخداماً (ترتيب ذكي في شاشة التسجيل).
  List<TxCategory> categoriesByUsage(TxType type) {
    final Map<String, int> usage = <String, int>{};
    for (final WalletTransaction t in _transactions) {
      usage[t.categoryId] = (usage[t.categoryId] ?? 0) + 1;
    }
    final List<TxCategory> list = categoriesOf(type);
    final Map<String, int> order = <String, int>{
      for (int i = 0; i < list.length; i++) list[i].id: i,
    };
    list.sort((TxCategory a, TxCategory b) {
      final int byUsage = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
      if (byUsage != 0) return byUsage;
      return order[a.id]!.compareTo(order[b.id]!);
    });
    return list;
  }

  /// آخر الملاحظات المستخدمة مع تصنيف معيّن (اقتراحات سريعة).
  List<String> recentNotes(String? categoryId, {int limit = 6}) {
    if (categoryId == null) return <String>[];
    final List<String> notes = <String>[];
    for (final WalletTransaction t in _transactions) {
      if (t.categoryId != categoryId) continue;
      final String note = t.note.trim();
      if (note.isEmpty || notes.contains(note)) continue;
      notes.add(note);
      if (notes.length >= limit) break;
    }
    return notes;
  }

  /// آخر المبالغ المستخدمة مع تصنيف معيّن.
  List<double> recentAmounts(String? categoryId, {int limit = 5}) {
    if (categoryId == null) return <double>[];
    final List<double> amounts = <double>[];
    for (final WalletTransaction t in _transactions) {
      if (t.categoryId != categoryId || amounts.contains(t.amount)) continue;
      amounts.add(t.amount);
      if (amounts.length >= limit) break;
    }
    return amounts;
  }

  /// البحث في الملاحظة واسم التصنيف والحساب والمبلغ.
  bool matchesQuery(WalletTransaction t, String normalizedQuery) {
    if (normalizedQuery.isEmpty) return true;
    final StringBuffer haystack = StringBuffer()
      ..write(t.note)
      ..write(' ')
      ..write(categoryById(t.categoryId)?.name ?? '')
      ..write(' ')
      ..write(accountById(t.accountId)?.name ?? '')
      ..write(' ')
      ..write(accountById(t.toAccountId)?.name ?? '')
      ..write(' ')
      ..write(Fmt.plain(t.amount));
    return Fmt.normalizeArabic(haystack.toString()).contains(normalizedQuery);
  }

  /// تنبيه الميزانية بعد تسجيل مصروف (عند تجاوز 80% أو 100%).
  String? budgetAlertFor(WalletTransaction tx) {
    if (tx.type != TxType.expense) return null;
    final Period period = currentMonth;
    if (!period.contains(tx.date)) return null;

    final TxCategory? category = categoryById(tx.categoryId);
    final double? categoryBudget = category?.budget;
    if (category != null && categoryBudget != null && categoryBudget > 0) {
      final double after = spentInCategory(category.id, period);
      final double before = after - tx.amount;
      if (after > categoryBudget && before <= categoryBudget) {
        return 'تنبيه: تجاوزت ميزانية «${category.name}» لهذا الشهر';
      }
      if (after >= categoryBudget * 0.8 && before < categoryBudget * 0.8) {
        return 'تنبيه: استهلكت ${Fmt.percent(after / categoryBudget)} من ميزانية «${category.name}»';
      }
    }

    final double? monthly = _settings.monthlyBudget;
    if (monthly != null && monthly > 0) {
      final double after = totalOf(period, TxType.expense);
      final double before = after - tx.amount;
      if (after > monthly && before <= monthly) {
        return 'تنبيه: تجاوزت الميزانية الشهرية';
      }
      if (after >= monthly * 0.8 && before < monthly * 0.8) {
        return 'تنبيه: استهلكت ${Fmt.percent(after / monthly)} من الميزانية الشهرية';
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // التحميل والحفظ
  // ---------------------------------------------------------------------------

  Future<void> load() async {
    Map<String, dynamic>? data;
    try {
      data = await _storage.read();
    } catch (e) {
      debugPrint('Mahfazti: failed to read data: $e');
    }
    if (data == null) {
      _applyDefaults();
    } else {
      try {
        _fromJson(data);
      } catch (e) {
        debugPrint('Mahfazti: invalid saved data, using defaults: $e');
        _applyDefaults();
      }
    }
    final int created = _processRecurring(DateTime.now());
    _sort();
    _balanceCache = null;
    if (data == null || created > 0) _save();
    notifyListeners();
  }

  void _applyDefaults() {
    _transactions = <WalletTransaction>[];
    _categories = List<TxCategory>.of(Defaults.categories());
    _accounts = List<Account>.of(Defaults.accounts());
    _templates = List<QuickTemplate>.of(Defaults.templates());
    _recurring = <RecurringRule>[];
    _settings = const AppSettings();
  }

  List<T> _parseList<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
    final List<T> out = <T>[];
    if (raw is! List) return out;
    for (final Object? item in raw) {
      if (item is! Map) continue;
      try {
        out.add(parse(Map<String, dynamic>.from(item)));
      } catch (e) {
        debugPrint('Mahfazti: skipped invalid item: $e');
      }
    }
    return out;
  }

  void _fromJson(Map<String, dynamic> data) {
    _transactions = _parseList<WalletTransaction>(data['transactions'], WalletTransaction.fromJson);
    _categories = _parseList<TxCategory>(data['categories'], TxCategory.fromJson);
    _accounts = _parseList<Account>(data['accounts'], Account.fromJson);
    _templates = _parseList<QuickTemplate>(data['templates'], QuickTemplate.fromJson);
    _recurring = _parseList<RecurringRule>(data['recurring'], RecurringRule.fromJson);
    final Object? settings = data['settings'];
    try {
      _settings = settings is Map
          ? AppSettings.fromJson(Map<String, dynamic>.from(settings))
          : const AppSettings();
    } catch (e) {
      debugPrint('Mahfazti: invalid settings: $e');
      _settings = const AppSettings();
    }
    _ensureIntegrity();
  }

  void _ensureIntegrity() {
    if (_accounts.isEmpty) _accounts = List<Account>.of(Defaults.accounts());
    if (_categories.isEmpty) _categories = List<TxCategory>.of(Defaults.categories());
    for (final TxCategory system in Defaults.categories().where((TxCategory c) => c.isSystem)) {
      if (categoryById(system.id) == null) _categories.add(system);
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'app': 'mahfazti',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'transactions': _transactions.map((WalletTransaction t) => t.toJson()).toList(),
        'categories': _categories.map((TxCategory c) => c.toJson()).toList(),
        'accounts': _accounts.map((Account a) => a.toJson()).toList(),
        'templates': _templates.map((QuickTemplate t) => t.toJson()).toList(),
        'recurring': _recurring.map((RecurringRule r) => r.toJson()).toList(),
        'settings': _settings.toJson(),
      };

  void _sort() {
    _transactions.sort((WalletTransaction a, WalletTransaction b) {
      final int byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
    });
  }

  void _save() {
    final String snapshot = jsonEncode(toJson());
    _writeQueue = _writeQueue.then((_) async {
      try {
        await _storage.writeRaw(snapshot);
      } catch (e) {
        debugPrint('Mahfazti: failed to save data: $e');
      }
    });
  }

  void _commit() {
    _sort();
    _balanceCache = null;
    _save();
    notifyListeners();
  }

  /// يسجّل العمليات المتكررة التي حلّ موعدها. يعيد عدد العمليات المُنشأة.
  int _processRecurring(DateTime now) {
    int created = 0;
    for (int i = 0; i < _recurring.length; i++) {
      RecurringRule rule = _recurring[i];
      if (!rule.active || rule.frequency == RepeatFrequency.none) continue;
      int guard = 0;
      while (!rule.nextDate.isAfter(now) && guard < 400) {
        _transactions.add(WalletTransaction(
          id: newId(),
          type: rule.type,
          amount: rule.amount,
          categoryId: rule.categoryId,
          accountId: rule.accountId,
          toAccountId: rule.toAccountId,
          date: rule.nextDate,
          note: rule.note,
          recurringId: rule.id,
          createdAt: now,
        ));
        rule = rule.copyWith(nextDate: rule.nextOccurrence(rule.nextDate));
        created++;
        guard++;
      }
      _recurring[i] = rule;
    }
    return created;
  }

  /// يُستدعى عند عودة التطبيق للواجهة.
  int refreshRecurring() {
    final int created = _processRecurring(DateTime.now());
    if (created > 0) _commit();
    return created;
  }

  // ---------------------------------------------------------------------------
  // العمليات
  // ---------------------------------------------------------------------------

  WalletTransaction addTransaction(WalletTransaction tx) {
    _transactions.add(tx);
    _commit();
    return tx;
  }

  void updateTransaction(WalletTransaction tx) {
    final int i = _transactions.indexWhere((WalletTransaction t) => t.id == tx.id);
    if (i < 0) {
      _transactions.add(tx);
    } else {
      _transactions[i] = tx;
    }
    _commit();
  }

  WalletTransaction? deleteTransaction(String id) {
    final int i = _transactions.indexWhere((WalletTransaction t) => t.id == id);
    if (i < 0) return null;
    final WalletTransaction removed = _transactions.removeAt(i);
    _commit();
    return removed;
  }

  void restoreTransaction(WalletTransaction tx) {
    if (_transactions.any((WalletTransaction t) => t.id == tx.id)) return;
    _transactions.add(tx);
    _commit();
  }

  /// تسجيل عملية من اختصار سريع بلمسة واحدة.
  WalletTransaction useTemplate(QuickTemplate template) {
    final DateTime now = DateTime.now();
    final String? categoryName = categoryById(template.categoryId)?.name;
    final String note = template.note.isNotEmpty
        ? template.note
        : (template.title != categoryName ? template.title : '');
    return addTransaction(WalletTransaction(
      id: newId(),
      type: template.type,
      amount: template.amount,
      categoryId: template.categoryId,
      accountId: accountById(template.accountId) != null ? template.accountId : defaultAccountId,
      date: now,
      note: note,
      createdAt: now,
    ));
  }

  // ---------------------------------------------------------------------------
  // التصنيفات
  // ---------------------------------------------------------------------------

  void upsertCategory(TxCategory category) {
    final int i = _categories.indexWhere((TxCategory c) => c.id == category.id);
    if (i < 0) {
      _categories.add(category);
    } else {
      _categories[i] = category;
    }
    _commit();
  }

  /// يحذف التصنيف وينقل عملياته إلى «أخرى». يعيد عدد العمليات المنقولة.
  int deleteCategory(String id) {
    final TxCategory? category = categoryById(id);
    if (category == null || category.isSystem) return 0;
    final String fallback =
        category.type == TxType.income ? Defaults.otherIncomeId : Defaults.otherExpenseId;
    int moved = 0;
    for (int i = 0; i < _transactions.length; i++) {
      if (_transactions[i].categoryId == id) {
        _transactions[i] = _transactions[i].copyWith(categoryId: fallback);
        moved++;
      }
    }
    _templates.removeWhere((QuickTemplate t) => t.categoryId == id);
    _recurring = <RecurringRule>[
      for (final RecurringRule r in _recurring)
        r.categoryId == id ? r.copyWith(categoryId: fallback) : r,
    ];
    _categories.removeWhere((TxCategory c) => c.id == id);
    _commit();
    return moved;
  }

  void setCategoryBudget(String id, double? budget) {
    final TxCategory? category = categoryById(id);
    if (category == null) return;
    upsertCategory(category.copyWith(
      budget: budget,
      clearBudget: budget == null || budget <= 0,
    ));
  }

  // ---------------------------------------------------------------------------
  // الحسابات
  // ---------------------------------------------------------------------------

  void upsertAccount(Account account, {bool makeDefault = false}) {
    final int i = _accounts.indexWhere((Account a) => a.id == account.id);
    if (i < 0) {
      _accounts.add(account);
    } else {
      _accounts[i] = account;
    }
    if (makeDefault) _settings = _settings.copyWith(defaultAccountId: account.id);
    _commit();
  }

  /// يعيد رسالة خطأ إن تعذّر الحذف، أو null عند النجاح.
  String? deleteAccount(String id) {
    if (_accounts.length <= 1) return 'يجب أن يبقى حساب واحد على الأقل';
    if (usageOfAccount(id) > 0) {
      return 'لا يمكن حذف حساب مرتبط بعمليات مسجّلة. احذف عملياته أو انقلها أولاً';
    }
    _accounts.removeWhere((Account a) => a.id == id);
    _templates.removeWhere((QuickTemplate t) => t.accountId == id);
    _recurring.removeWhere((RecurringRule r) => r.accountId == id || r.toAccountId == id);
    _commit();
    return null;
  }

  // ---------------------------------------------------------------------------
  // الاختصارات والعمليات المتكررة
  // ---------------------------------------------------------------------------

  void upsertTemplate(QuickTemplate template) {
    final int i = _templates.indexWhere((QuickTemplate t) => t.id == template.id);
    if (i < 0) {
      _templates.add(template);
    } else {
      _templates[i] = template;
    }
    _commit();
  }

  void deleteTemplate(String id) {
    _templates.removeWhere((QuickTemplate t) => t.id == id);
    _commit();
  }

  void addRecurring(RecurringRule rule) {
    _recurring.add(rule);
    _processRecurring(DateTime.now());
    _commit();
  }

  void setRecurringActive(String id, bool active) {
    final int i = _recurring.indexWhere((RecurringRule r) => r.id == id);
    if (i < 0) return;
    RecurringRule rule = _recurring[i].copyWith(active: active);
    if (active) {
      // عند إعادة التشغيل لا نسجّل المواعيد التي فاتت أثناء الإيقاف.
      final DateTime now = DateTime.now();
      int guard = 0;
      while (!rule.nextDate.isAfter(now) && guard < 400) {
        rule = rule.copyWith(nextDate: rule.nextOccurrence(rule.nextDate));
        guard++;
      }
    }
    _recurring[i] = rule;
    _commit();
  }

  void deleteRecurring(String id) {
    _recurring.removeWhere((RecurringRule r) => r.id == id);
    _commit();
  }

  // ---------------------------------------------------------------------------
  // الإعدادات
  // ---------------------------------------------------------------------------

  void updateSettings(AppSettings settings) {
    _settings = settings;
    _commit();
  }

  void setThemeMode(ThemeMode mode) => updateSettings(_settings.copyWith(themeMode: mode));

  void toggleHideAmounts() => updateSettings(_settings.copyWith(hideAmounts: !_settings.hideAmounts));

  void setCurrency(String currency) => updateSettings(_settings.copyWith(currency: currency));

  void setMonthStartDay(int day) => updateSettings(_settings.copyWith(monthStartDay: day));

  void setMonthlyBudget(double? budget) {
    updateSettings(_settings.copyWith(
      monthlyBudget: budget,
      clearBudget: budget == null || budget <= 0,
    ));
  }

  // ---------------------------------------------------------------------------
  // النسخ الاحتياطي والبيانات
  // ---------------------------------------------------------------------------

  String exportJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  bool importJson(String raw) {
    try {
      final Object? decoded = jsonDecode(raw.trim());
      if (decoded is! Map) return false;
      final Map<String, dynamic> data = Map<String, dynamic>.from(decoded);
      if (data['transactions'] is! List || data['accounts'] is! List) return false;
      _fromJson(data);
      _processRecurring(DateTime.now());
      _commit();
      return true;
    } catch (e) {
      debugPrint('Mahfazti: import failed: $e');
      return false;
    }
  }

  String exportCsv() {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final StringBuffer b = StringBuffer()
      ..writeln('التاريخ,النوع,المبلغ,التصنيف,الحساب,إلى حساب,ملاحظة');
    for (final WalletTransaction t in _transactions) {
      b.writeln(<String>[
        AppDates.isoDateTime(t.date),
        t.type.label,
        t.amount.toStringAsFixed(2),
        esc(categoryById(t.categoryId)?.name ?? ''),
        esc(accountById(t.accountId)?.name ?? ''),
        esc(accountById(t.toAccountId)?.name ?? ''),
        esc(t.note),
      ].join(','));
    }
    return b.toString();
  }

  /// مسح كل البيانات مع الإبقاء على تفضيلات المظهر والعملة.
  void resetAll() {
    final AppSettings keep = _settings;
    _applyDefaults();
    _settings = AppSettings(currency: keep.currency, themeMode: keep.themeMode);
    _commit();
  }

  /// يستبدل البيانات الحالية ببيانات تجريبية لاستعراض التطبيق.
  void loadDemoData() {
    final DateTime now = DateTime.now();
    final AppSettings keep = _settings;
    _applyDefaults();
    _settings = AppSettings(
      currency: keep.currency,
      themeMode: keep.themeMode,
      monthStartDay: keep.monthStartDay,
    );
    _accounts = <Account>[
      for (final Account a in _accounts)
        a.copyWith(
          initialBalance: switch (a.id) {
            Defaults.cashId => 1500.0,
            Defaults.bankId => 8000.0,
            _ => 600.0,
          },
        ),
    ];
    _transactions = DemoData.transactions(now);
    _recurring = <RecurringRule>[DemoData.rentRule(now)];
    _settings = _settings.copyWith(monthlyBudget: 16000);
    const Map<String, double> budgets = <String, double>{
      'exp_food': 3000,
      'exp_transport': 900,
      'exp_shopping': 1500,
      'exp_fun': 1000,
    };
    _categories = <TxCategory>[
      for (final TxCategory c in _categories)
        budgets.containsKey(c.id) ? c.copyWith(budget: budgets[c.id]) : c,
    ];
    _commit();
  }
}

// -----------------------------------------------------------------------------
// data/wallet_scope.dart
// -----------------------------------------------------------------------------

/// يوفّر WalletStore لكل الشاشات ويعيد بناء الواجهة عند أي تغيير.
class WalletScope extends InheritedNotifier<WalletStore> {
  const WalletScope({super.key, required WalletStore store, required super.child})
      : super(notifier: store);

  /// للاستخدام داخل build: يعيد بناء الـ Widget عند تغيّر البيانات.
  static WalletStore of(BuildContext context) {
    final WalletScope? scope = context.dependOnInheritedWidgetOfExactType<WalletScope>();
    assert(scope != null, 'WalletScope غير موجود في شجرة الواجهة');
    return scope!.notifier!;
  }

  /// للاستخدام داخل الأحداث (onTap...) بدون الاشتراك في التحديثات.
  static WalletStore read(BuildContext context) {
    final WalletScope? scope = context.getInheritedWidgetOfExactType<WalletScope>();
    assert(scope != null, 'WalletScope غير موجود في شجرة الواجهة');
    return scope!.notifier!;
  }
}

extension WalletContextX on BuildContext {
  /// داخل build.
  WalletStore get wallet => WalletScope.of(this);

  /// داخل الأحداث.
  WalletStore get walletRead => WalletScope.read(this);
}

// -----------------------------------------------------------------------------
// widgets/common.dart
// -----------------------------------------------------------------------------

/// بطاقة بحواف دائرية وظل خفيف — أساس معظم عناصر الواجهة.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.onTap,
    this.onLongPress,
    this.radius = 22,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final BorderRadius r = BorderRadius.circular(radius);
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: <BoxShadow>[
            BoxShadow(color: palette.shadow, blurRadius: 18, offset: const Offset(0, 6)),
          ],
        ),
        child: Material(
          color: color ?? palette.card,
          borderRadius: r,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: r,
                border: Border.all(color: palette.cardBorder),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// عنوان قسم مع زر جانبي اختياري.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsetsDirectional.fromSTEB(20, 22, 12, 10),
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontFamily: kFontFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// عنوان الصفحات الرئيسية (العمليات، الإحصائيات، المزيد).
class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 13.5, color: palette.textMuted),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// شريط علوي موحّد للصفحات الفرعية.
PreferredSizeWidget buildAppBar(BuildContext context, String title, {List<Widget>? actions}) {
  final AppPalette palette = context.palette;
  return AppBar(
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
    backgroundColor: palette.background,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    elevation: 0,
    centerTitle: false,
    actions: actions,
  );
}

/// تصميم موحّد لحقول الإدخال.
InputDecoration appInputDecoration(
  BuildContext context, {
  String? hint,
  String? label,
  IconData? icon,
  Widget? suffix,
  String? suffixText,
}) {
  final AppPalette palette = context.palette;
  final OutlineInputBorder base = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: palette.cardBorder),
  );
  return InputDecoration(
    hintText: hint,
    labelText: label,
    hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
    prefixIcon: icon == null ? null : Icon(icon, color: palette.textMuted, size: 21),
    suffixIcon: suffix,
    suffixText: suffixText,
    filled: true,
    fillColor: palette.card,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: base,
    enabledBorder: base,
    focusedBorder: base.copyWith(
      borderSide: BorderSide(color: context.colors.primary, width: 1.6),
    ),
  );
}

/// أيقونة التصنيف أو الحساب داخل مربع ملوّن.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
    this.filled = false,
  });

  final IconData icon;
  final Color color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? color : fade(color, context.isDark ? 0.22 : 0.13),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Icon(icon, size: size * 0.52, color: filled ? Colors.white : color),
    );
  }
}

/// شريحة اختيار (حساب، تاريخ، فلتر، اقتراح...).
class SelectChip extends StatelessWidget {
  const SelectChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
    this.color,
    this.dense = false,
    this.enabled = true,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;
  final bool dense;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color accent = color ?? context.colors.primary;
    final Color fg = !enabled
        ? palette.textMuted
        : (selected ? accent : palette.textPrimary);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected ? fade(accent, context.isDark ? 0.22 : 0.12) : palette.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : palette.cardBorder,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 6 : 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 17, color: selected ? accent : palette.textSecondary),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: dense ? 12.5 : 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// شريط تقدّم متحرك (للميزانيات والنِّسب).
class ProgressBar extends StatelessWidget {
  const ProgressBar({
    super.key,
    required this.value,
    required this.color,
    this.height = 8,
    this.background,
  });

  final double value;
  final Color color;
  final double height;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final double target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: ColoredBox(color: background ?? context.palette.chip)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: target),
              duration: const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (BuildContext context, double v, Widget? child) {
                return FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: v,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(height),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// حالة فارغة بأيقونة ورسالة وأزرار.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const <Widget>[],
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color primary = context.colors.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fade(primary, 0.08),
            ),
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(shape: BoxShape.circle, color: fade(primary, 0.12)),
                child: Icon(icon, size: 32, color: primary),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.6, color: palette.textMuted),
          ),
          if (actions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// شريط معلومات/نصيحة.
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.text,
    this.icon = Icons.lightbulb_outline_rounded,
    this.color,
  });

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color c = color ?? context.colors.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fade(c, context.isDark ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fade(c, 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: c, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.65, color: context.palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// مبدّل شرائح متحرك (مصروف/دخل/تحويل — أسبوع/شهر/سنة...).
class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.colorOf,
    this.iconOf,
    this.height = 46,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final Color Function(T value)? colorOf;
  final IconData Function(T value)? iconOf;
  final double height;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final int count = values.length;
    final int index = values.indexOf(selected) < 0 ? 0 : values.indexOf(selected);
    final double x = count <= 1 ? 0.0 : -1.0 + 2.0 * index / (count - 1);
    final Color activeColor = colorOf?.call(selected) ?? context.brand;

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.chip,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: <Widget>[
          AnimatedAlign(
            alignment: AlignmentDirectional(x, 0),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / count,
              heightFactor: 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                decoration: BoxDecoration(
                  color: activeColor,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: fade(activeColor, 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: <Widget>[
              for (final T value in values)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(value),
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (iconOf != null) ...<Widget>[
                            Icon(
                              iconOf!(value),
                              size: 17,
                              color: value == selected ? Colors.white : palette.textSecondary,
                            ),
                            const SizedBox(width: 6),
                          ],
                          AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: TextStyle(
                              fontFamily: kFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: value == selected ? Colors.white : palette.textSecondary,
                            ),
                            child: Text(labelOf(value)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// متصفح الفترات: السابق / الفترة الحالية / التالي.
class PeriodNavigator extends StatelessWidget {
  const PeriodNavigator({
    super.key,
    required this.label,
    required this.onPrevious,
    required this.onNext,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'السابق',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: palette.textPrimary,
                  ),
                ),
                if (subtitle != null)
                  Text(subtitle!, style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'التالي',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

/// زر دائري صغير بأيقونة.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 42,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Widget button = Material(
      color: palette.card,
      shape: CircleBorder(side: BorderSide(color: palette.cardBorder)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: 21, color: palette.textSecondary),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// زر أساسي عريض.
ButtonStyle primaryButtonStyle(Color color, {double height = 54}) {
  return FilledButton.styleFrom(
    backgroundColor: color,
    foregroundColor: Colors.white,
    minimumSize: Size.fromHeight(height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    textStyle: const TextStyle(
      fontFamily: kFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// زر ثانوي بحدود.
ButtonStyle outlineButtonStyle(BuildContext context, {double height = 48}) {
  return OutlinedButton.styleFrom(
    minimumSize: Size(0, height),
    foregroundColor: context.colors.primary,
    side: BorderSide(color: context.palette.cardBorder),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    textStyle: const TextStyle(
      fontFamily: kFontFamily,
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    ),
  );
}

// -----------------------------------------------------------------------------
// widgets/sheets.dart
// -----------------------------------------------------------------------------

/// خيار داخل قائمة الاختيارات السفلية.
class SheetOption<T> {
  const SheetOption({
    required this.value,
    required this.label,
    this.icon,
    this.subtitle,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final bool destructive;
}

/// قائمة اختيارات من أسفل الشاشة. تعيد القيمة المختارة أو null.
Future<T?> showOptionsSheet<T>(
  BuildContext context, {
  required String title,
  required List<SheetOption<T>> options,
  T? selected,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final AppPalette palette = sheetContext.palette;
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                title,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: palette.textPrimary),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 12),
                children: <Widget>[
                  for (final SheetOption<T> option in options)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      leading: option.icon == null
                          ? null
                          : Icon(
                              option.icon,
                              color: option.destructive ? AppColors.expense : palette.textSecondary,
                            ),
                      title: Text(
                        option.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: option.destructive ? palette.expenseText : palette.textPrimary,
                        ),
                      ),
                      subtitle: option.subtitle == null
                          ? null
                          : Text(option.subtitle!, style: TextStyle(color: palette.textMuted, fontSize: 12.5)),
                      trailing: option.value == selected && selected != null
                          ? Icon(Icons.check_circle_rounded, color: sheetContext.colors.primary)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(option.value),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// نافذة تأكيد. تعيد true عند الموافقة.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'تأكيد',
  bool destructive = false,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final AppPalette palette = dialogContext.palette;
      return AlertDialog(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        content: Text(message, style: TextStyle(height: 1.6, color: palette.textSecondary)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: destructive ? AppColors.expense : dialogContext.brand,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// فلتر حقول المبالغ: يسمح بالأرقام العربية والإنجليزية والعلامة العشرية.
List<TextInputFormatter> amountInputFormatters({bool allowNegative = false}) {
  return <TextInputFormatter>[
    FilteringTextInputFormatter.allow(
      RegExp(allowNegative ? r'[0-9٠-٩۰-۹.,٫\-]' : r'[0-9٠-٩۰-۹.,٫]'),
    ),
  ];
}

/// نافذة إدخال مبلغ (للميزانيات). تعيد:
/// null = إلغاء، 0 = إزالة الميزانية، أكبر من 0 = القيمة الجديدة.
Future<double?> showBudgetDialog(
  BuildContext context, {
  required String title,
  String? message,
  double? initial,
  required String currency,
}) {
  return showDialog<double>(
    context: context,
    builder: (BuildContext dialogContext) => _BudgetDialog(
      title: title,
      message: message,
      initial: initial,
      currency: currency,
    ),
  );
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({
    required this.title,
    required this.currency,
    this.message,
    this.initial,
  });

  final String title;
  final String? message;
  final double? initial;
  final String currency;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    final double? initial = widget.initial;
    _controller = TextEditingController(
      text: initial != null && initial > 0 ? Fmt.plain(initial) : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String text = _controller.text.trim();
    if (text.isEmpty) {
      Navigator.of(context).pop(0.0);
      return;
    }
    final double? value = Fmt.parseAmount(text);
    if (value == null || value < 0) {
      setState(() => _error = 'اكتب مبلغاً صحيحاً');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return AlertDialog(
      backgroundColor: palette.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.message != null) ...<Widget>[
            Text(widget.message!, style: TextStyle(color: palette.textSecondary, height: 1.6)),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInputFormatters(),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            decoration: appInputDecoration(
              context,
              hint: 'بدون ميزانية',
              icon: Icons.savings_rounded,
              suffixText: widget.currency,
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: palette.expenseText, fontSize: 12.5)),
          ],
        ],
      ),
      actions: <Widget>[
        if ((widget.initial ?? 0) > 0)
          TextButton(
            onPressed: () => Navigator.of(context).pop(0.0),
            style: TextButton.styleFrom(foregroundColor: palette.expenseText),
            child: const Text('إزالة'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('حفظ')),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// widgets/amount_keypad.dart
// -----------------------------------------------------------------------------

/// لوحة أرقام بحاسبة مدمجة لإدخال المبلغ (تدعم + − × ÷).
/// اضغط مطولاً على زر المسح لمسح المبلغ كاملاً.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.onKey,
    required this.onClear,
    required this.accent,
  });

  final ValueChanged<String> onKey;
  final VoidCallback onClear;
  final Color accent;

  static const List<List<String>> _rows = <List<String>>[
    <String>['7', '8', '9', '÷'],
    <String>['4', '5', '6', '×'],
    <String>['1', '2', '3', '-'],
    <String>['.', '0', 'back', '+'],
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final List<String> row in _rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: <Widget>[
                    for (final String key in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _KeypadButton(
                            keyLabel: key,
                            accent: accent,
                            onKey: onKey,
                            onClear: onClear,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
    required this.keyLabel,
    required this.accent,
    required this.onKey,
    required this.onClear,
  });

  final String keyLabel;
  final Color accent;
  final ValueChanged<String> onKey;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final bool isOperator = Calculator.isOperator(keyLabel);
    final bool isBack = keyLabel == 'back';
    final Color background = isOperator
        ? fade(accent, context.isDark ? 0.22 : 0.12)
        : palette.keypadKey;
    final Color foreground = isOperator ? accent : palette.textPrimary;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          HapticFeedback.selectionClick();
          onKey(keyLabel);
        },
        onLongPress: isBack
            ? () {
                HapticFeedback.mediumImpact();
                onClear();
              }
            : null,
        child: SizedBox(
          height: 52,
          child: Center(
            child: isBack
                ? Icon(Icons.backspace_outlined, color: foreground, size: 22)
                : Text(
                    Calculator.displaySymbol(keyLabel),
                    style: TextStyle(
                      fontFamily: kFontFamily,
                      fontSize: isOperator ? 26 : 24,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// widgets/charts.dart
// -----------------------------------------------------------------------------

/// شريحة في الرسم الدائري.
class DonutSlice {
  const DonutSlice({required this.value, required this.color});

  final double value;
  final Color color;
}

/// رسم دائري (Donut) تفاعلي: اضغط على أي جزء لإبرازه.
class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.slices,
    required this.center,
    this.selectedIndex,
    this.onSelect,
    this.size = 210,
    this.thickness = 26,
  });

  final List<DonutSlice> slices;
  final Widget center;
  final int? selectedIndex;
  final ValueChanged<int?>? onSelect;
  final double size;
  final double thickness;

  double get _radius => (size - thickness - 12) / 2;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final String signature = slices.map((DonutSlice s) => s.value.toStringAsFixed(1)).join('|');
    return SizedBox(
      width: size,
      height: size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (TapUpDetails details) => onSelect?.call(_hitTest(details.localPosition)),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            TweenAnimationBuilder<double>(
              key: ValueKey<String>(signature),
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 750),
              curve: Curves.easeOutCubic,
              builder: (BuildContext context, double t, Widget? child) {
                return CustomPaint(
                  size: Size.square(size),
                  painter: _DonutPainter(
                    slices: slices,
                    progress: t,
                    thickness: thickness,
                    radius: _radius,
                    selectedIndex: selectedIndex,
                    trackColor: palette.chip,
                  ),
                );
              },
            ),
            Padding(
              padding: EdgeInsets.all(thickness + 14),
              child: center,
            ),
          ],
        ),
      ),
    );
  }

  int? _hitTest(Offset position) {
    final double total = slices.fold<double>(0.0, (double s, DonutSlice e) => s + e.value);
    if (total <= 0) return null;
    final Offset vector = position - Offset(size / 2, size / 2);
    final double distance = vector.distance;
    if (distance < _radius - thickness / 2 - 12 || distance > _radius + thickness / 2 + 12) {
      return null;
    }
    double angle = math.atan2(vector.dy, vector.dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;
    double start = 0.0;
    for (int i = 0; i < slices.length; i++) {
      final double sweep = slices[i].value / total * 2 * math.pi;
      if (angle >= start && angle < start + sweep) return i;
      start += sweep;
    }
    return null;
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.slices,
    required this.progress,
    required this.thickness,
    required this.radius,
    required this.selectedIndex,
    required this.trackColor,
  });

  final List<DonutSlice> slices;
  final double progress;
  final double thickness;
  final double radius;
  final int? selectedIndex;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    final Paint track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..color = trackColor;
    canvas.drawCircle(center, radius, track);

    final double total = slices.fold<double>(0.0, (double s, DonutSlice e) => s + e.value);
    if (total <= 0) return;
    final int nonZero = slices.where((DonutSlice s) => s.value > 0).length;
    final double gap = nonZero > 1 ? 0.035 : 0.0;
    final double limit = 2 * math.pi * progress;

    double start = 0.0;
    for (int i = 0; i < slices.length; i++) {
      final double sweep = slices[i].value / total * 2 * math.pi;
      if (sweep <= 0) continue;
      final double from = start + gap / 2;
      final double to = math.min(start + sweep - gap / 2, limit);
      if (to > from) {
        final bool selected = selectedIndex == i;
        final bool dimmed = selectedIndex != null && !selected;
        final Paint paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected ? thickness + 8 : thickness
          ..color = dimmed ? fade(slices[i].color, 0.3) : slices[i].color;
        canvas.drawArc(rect, -math.pi / 2 + from, to - from, false, paint);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

/// رسم أعمدة تفاعلي مع خط المتوسط وتلميح للقيمة المختارة.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.color,
    this.selectedIndex,
    this.onSelect,
    this.height = 200,
    this.average,
    this.formatValue,
  });

  final List<double> values;
  final List<String> labels;
  final Color color;
  final int? selectedIndex;
  final ValueChanged<int?>? onSelect;
  final double height;
  final double? average;
  final String Function(double value)? formatValue;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final bool rtl = Directionality.of(context) == TextDirection.rtl;
    final TextStyle labelStyle = TextStyle(
      fontFamily: kFontFamily,
      fontSize: 10.5,
      fontWeight: FontWeight.w500,
      color: palette.textMuted,
    );
    const TextStyle tipStyle = TextStyle(
      fontFamily: kFontFamily,
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      color: Colors.white,
    );
    final double sum = values.fold<double>(0.0, (double a, double b) => a + b);
    final String signature = '${values.length}:${sum.toStringAsFixed(1)}';

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;

        int? indexAt(double dx) {
          if (values.isEmpty || width <= 0) return null;
          final double slot = width / values.length;
          int i = (dx / slot).floor();
          if (i < 0) i = 0;
          if (i > values.length - 1) i = values.length - 1;
          return rtl ? values.length - 1 - i : i;
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (TapDownDetails d) => onSelect?.call(indexAt(d.localPosition.dx)),
          onHorizontalDragUpdate: (DragUpdateDetails d) =>
              onSelect?.call(indexAt(d.localPosition.dx)),
          child: TweenAnimationBuilder<double>(
            key: ValueKey<String>(signature),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double t, Widget? child) {
              return CustomPaint(
                size: Size(width, height),
                painter: _BarPainter(
                  values: values,
                  labels: labels,
                  color: color,
                  progress: t,
                  selectedIndex: selectedIndex,
                  rtl: rtl,
                  average: average,
                  gridColor: palette.divider,
                  trackColor: palette.chip,
                  labelStyle: labelStyle,
                  tipStyle: tipStyle,
                  formatValue: formatValue ?? ((double v) => Fmt.number(v)),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.values,
    required this.labels,
    required this.color,
    required this.progress,
    required this.selectedIndex,
    required this.rtl,
    required this.average,
    required this.gridColor,
    required this.trackColor,
    required this.labelStyle,
    required this.tipStyle,
    required this.formatValue,
  });

  final List<double> values;
  final List<String> labels;
  final Color color;
  final double progress;
  final int? selectedIndex;
  final bool rtl;
  final double? average;
  final Color gridColor;
  final Color trackColor;
  final TextStyle labelStyle;
  final TextStyle tipStyle;
  final String Function(double value) formatValue;

  static const double _labelArea = 22.0;
  static const double _topPad = 34.0;

  double _slotStart(int i, double slot, double width) => rtl ? width - (i + 1) * slot : i * slot;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final double chartH = size.height - _labelArea - _topPad;
    final double maxV = values.fold<double>(0.0, (double a, double b) => a > b ? a : b);
    final double scale = maxV <= 0 ? 1.0 : maxV * 1.08;
    final int n = values.length;
    final double slot = size.width / n;
    final double barW = math.min(slot * 0.62, 22.0);
    final double baseY = _topPad + chartH;

    canvas.drawLine(
      Offset(0, baseY),
      Offset(size.width, baseY),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1,
    );

    final double? avg = average;
    if (avg != null && avg > 0 && maxV > 0) {
      final double y = baseY - (avg / scale) * chartH;
      final Paint dash = Paint()
        ..color = fade(color, 0.6)
        ..strokeWidth = 1.3;
      double x = 0.0;
      while (x < size.width) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 6, size.width), y), dash);
        x += 11;
      }
    }

    for (int i = 0; i < n; i++) {
      final double cx = _slotStart(i, slot, size.width) + slot / 2;
      final double left = cx - barW / 2;
      final Radius round = Radius.circular(barW / 2);

      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, _topPad, barW, chartH), round),
        Paint()..color = fade(trackColor, 0.55),
      );

      final double v = values[i];
      if (v > 0) {
        final double h = math.max(3.0, (v / scale) * chartH * progress);
        final bool selected = selectedIndex == i;
        final bool dimmed = selectedIndex != null && !selected;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(left, baseY - h, barW, h),
            topLeft: round,
            topRight: round,
            bottomLeft: Radius.circular(barW / 4),
            bottomRight: Radius.circular(barW / 4),
          ),
          Paint()..color = dimmed ? fade(color, 0.35) : color,
        );
      }

      final String label = i < labels.length ? labels[i] : '';
      if (label.isNotEmpty) {
        _drawCentered(
          canvas,
          label,
          Offset(cx, baseY + 5),
          selectedIndex == i ? labelStyle.copyWith(color: color, fontWeight: FontWeight.w700) : labelStyle,
        );
      }
    }

    final int? sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < n) {
      final double cx = _slotStart(sel, slot, size.width) + slot / 2;
      final double v = values[sel];
      final double h = v > 0 ? math.max(3.0, (v / scale) * chartH * progress) : 0.0;
      final TextPainter tp = TextPainter(
        text: TextSpan(text: formatValue(v), style: tipStyle),
        textDirection: TextDirection.rtl,
      )..layout();
      final double w = tp.width + 16;
      final double bubbleH = tp.height + 8;
      final double maxLeft = math.max(0.0, size.width - w);
      final double bubbleLeft = (cx - w / 2).clamp(0.0, maxLeft).toDouble();
      final double bubbleTop = math.max(0.0, baseY - h - bubbleH - 6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(bubbleLeft, bubbleTop, w, bubbleH),
          const Radius.circular(9),
        ),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(bubbleLeft + 8, bubbleTop + 4));
      tp.dispose();
    }
  }

  void _drawCentered(Canvas canvas, String text, Offset topCenter, TextStyle style) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout();
    tp.paint(canvas, Offset(topCenter.dx - tp.width / 2, topCenter.dy));
    tp.dispose();
  }

  @override
  bool shouldRepaint(covariant _BarPainter oldDelegate) => true;
}

// -----------------------------------------------------------------------------
// widgets/pickers.dart
// -----------------------------------------------------------------------------

/// شبكة أفقية لاختيار التصنيف (صفّان قابلان للتمرير).
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.onAdd,
  });

  final List<TxCategory> categories;
  final String? selectedId;
  final ValueChanged<TxCategory> onSelected;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final int itemCount = categories.length + (onAdd != null ? 1 : 0);
    final int rows = itemCount > 5 ? 2 : 1;
    return SizedBox(
      height: rows * 102.0,
      child: GridView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        physics: const BouncingScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: rows,
          mainAxisExtent: 80,
          mainAxisSpacing: 4,
        ),
        itemCount: itemCount,
        itemBuilder: (BuildContext context, int i) {
          if (i >= categories.length) {
            return _GridTile(
              icon: Icons.add_rounded,
              label: 'تصنيف جديد',
              color: context.palette.textMuted,
              selected: false,
              dashed: true,
              onTap: onAdd!,
            );
          }
          final TxCategory c = categories[i];
          return _GridTile(
            icon: c.icon,
            label: c.name,
            color: c.color,
            selected: c.id == selectedId,
            onTap: () => onSelected(c),
          );
        },
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.dashed = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final bool dashed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: selected
                    ? color
                    : (dashed ? palette.chip : fade(color, context.isDark ? 0.22 : 0.13)),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? fade(color, 0.5) : (dashed ? palette.cardBorder : Colors.transparent),
                  width: selected ? 3 : 1,
                ),
                boxShadow: selected
                    ? <BoxShadow>[
                        BoxShadow(color: fade(color, 0.4), blurRadius: 12, offset: const Offset(0, 5)),
                      ]
                    : null,
              ),
              child: Icon(icon, color: selected ? Colors.white : color, size: 25),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.25,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? palette.textPrimary : palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// صف أفقي لاختيار الحساب.
class AccountChips extends StatelessWidget {
  const AccountChips({
    super.key,
    required this.accounts,
    required this.selectedId,
    required this.onSelected,
    this.disabledId,
    this.balances,
    this.currency,
  });

  final List<Account> accounts;
  final String? selectedId;
  final ValueChanged<Account> onSelected;
  final String? disabledId;
  final Map<String, double>? balances;
  final String? currency;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: accounts.length,
        separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int i) {
          final Account a = accounts[i];
          final double? balance = balances?[a.id];
          final String label = balance != null && currency != null
              ? '${a.name}  ${Fmt.money(balance, currency!)}'
              : a.name;
          return SelectChip(
            label: label,
            icon: a.icon,
            color: a.color,
            selected: a.id == selectedId,
            enabled: a.id != disabledId,
            onTap: () => onSelected(a),
          );
        },
      ),
    );
  }
}

/// شبكة اختيار أيقونة.
class IconPickerGrid extends StatelessWidget {
  const IconPickerGrid({
    super.key,
    required this.keys,
    required this.selected,
    required this.color,
    required this.onSelected,
  });

  final List<String> keys;
  final String selected;
  final Color color;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final String key in keys)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onSelected(key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: key == selected ? color : palette.chip,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                AppIcons.of(key),
                size: 22,
                color: key == selected ? Colors.white : palette.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

/// شبكة اختيار لون.
class ColorPickerRow extends StatelessWidget {
  const ColorPickerRow({super.key, required this.selected, required this.onSelected});

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: <Widget>[
        for (int i = 0; i < AppSwatches.all.length; i++)
          GestureDetector(
            onTap: () => onSelected(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppSwatches.all[i],
                shape: BoxShape.circle,
                border: Border.all(
                  color: i == selected ? context.palette.textPrimary : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: i == selected
                  ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                  : null,
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// widgets/transaction_tile.dart
// -----------------------------------------------------------------------------

/// عنصر عملية واحدة في القوائم.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.tx,
    this.onTap,
    this.onLongPress,
    this.showDate = false,
  });

  final WalletTransaction tx;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// عرض التاريخ بدل الوقت (في القوائم غير المجمّعة بالأيام).
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final bool isTransfer = tx.type == TxType.transfer;
    final TxCategory? category = isTransfer ? null : store.categoryById(tx.categoryId);
    final Account? account = store.accountById(tx.accountId);
    final Account? toAccount = isTransfer ? store.accountById(tx.toAccountId) : null;

    final Color color = isTransfer ? AppColors.transfer : (category?.color ?? palette.textMuted);
    final IconData icon =
        isTransfer ? Icons.swap_horiz_rounded : (category?.icon ?? Icons.help_outline_rounded);
    final String categoryName = category?.name ?? 'غير مصنّف';
    final String title = tx.note.isNotEmpty
        ? tx.note
        : (isTransfer ? 'تحويل بين الحسابات' : categoryName);

    final List<String> subtitleParts = <String>[
      if (!isTransfer && tx.note.isNotEmpty) categoryName,
      if (isTransfer)
        '${account?.name ?? '—'} إلى ${toAccount?.name ?? '—'}'
      else
        account?.name ?? '—',
    ];

    final String amountText = isTransfer
        ? Fmt.money(tx.amount, store.currency)
        : Fmt.signedMoney(tx.amount, store.currency, positive: tx.type == TxType.income);
    final Color amountColor = switch (tx.type) {
      TxType.income => palette.incomeText,
      TxType.expense => palette.textPrimary,
      TxType.transfer => AppColors.transfer,
    };

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: <Widget>[
            CategoryAvatar(icon: icon, color: color, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitleParts.join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  amountText,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (tx.recurringId != null) ...<Widget>[
                      Icon(Icons.repeat_rounded, size: 13, color: palette.textMuted),
                      const SizedBox(width: 3),
                    ],
                    Text(
                      showDate ? AppDates.dayMonth(tx.date) : AppDates.time(tx.date),
                      style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// widgets/balance_card.dart
// -----------------------------------------------------------------------------

/// بطاقة الرصيد الرئيسية بتدرّج لازوردي وزخارف ذهبية.
class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.balance,
    required this.income,
    required this.expense,
    required this.periodLabel,
    required this.currency,
    required this.hidden,
    required this.onToggleHidden,
  });

  final double balance;
  final double income;
  final double expense;
  final String periodLabel;
  final String currency;
  final bool hidden;
  final VoidCallback onToggleHidden;

  String _amount(double value) => hidden ? '••••••' : Fmt.money(value, currency);

  @override
  Widget build(BuildContext context) {
    const BorderRadius radius = BorderRadius.all(Radius.circular(28));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: const LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: <Color>[AppColors.lapisLight, AppColors.lapis, AppColors.lapisDeep],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: fade(AppColors.lapis, 0.35),
              blurRadius: 26,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(child: CustomPaint(painter: _CardPatternPainter())),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'إجمالي الرصيد',
                          style: TextStyle(
                            color: fade(Colors.white, 0.75),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onToggleHidden,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                              size: 18,
                              color: fade(Colors.white, 0.75),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: fade(Colors.white, 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: fade(AppColors.goldSoft, 0.35)),
                          ),
                          child: Text(
                            periodLabel,
                            style: const TextStyle(
                              color: AppColors.goldSoft,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        _amount(balance),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _FlowPill(
                            label: 'الدخل هذا الشهر',
                            value: _amount(income),
                            icon: Icons.south_west_rounded,
                            color: const Color(0xFF6CE9A6),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _FlowPill(
                            label: 'المصروف هذا الشهر',
                            value: _amount(expense),
                            icon: Icons.north_east_rounded,
                            color: const Color(0xFFFDA29B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlowPill extends StatelessWidget {
  const _FlowPill({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: fade(Colors.white, 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: fade(Colors.white, 0.12)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: fade(color, 0.22), shape: BoxShape.circle),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fade(Colors.white, 0.7), fontSize: 11),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// زخارف خفيفة: دوائر متداخلة ولمسة ذهبية.
class _CardPatternPainter extends CustomPainter {
  const _CardPatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0x1FFFFFFF);
    final Offset origin = Offset(size.width * 0.06, size.height * 0.02);
    for (double r = 36; r < size.width * 0.75; r += 30) {
      canvas.drawCircle(origin, r, ring);
    }
    canvas.drawCircle(
      Offset(size.width * 0.02, size.height * 1.02),
      74,
      Paint()..color = const Color(0x2EE2A93B),
    );
    canvas.drawCircle(
      Offset(size.width * 0.97, size.height * 0.12),
      46,
      Paint()..color = const Color(0x14FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// -----------------------------------------------------------------------------
// widgets/editors.dart
// -----------------------------------------------------------------------------

/// هيكل موحّد لنوافذ التحرير السفلية.
class _EditorSheet extends StatelessWidget {
  const _EditorSheet({
    required this.title,
    required this.children,
    required this.onSave,
    this.onDelete,
    this.saveLabel = 'حفظ',
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 12, 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'حذف',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.expense),
                  ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: FilledButton(
                style: primaryButtonStyle(context.brand),
                onPressed: onSave,
                child: Text(saveLabel),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 16, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: context.palette.textSecondary,
        ),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) {
    final String? message = text;
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        message,
        style: TextStyle(color: context.palette.expenseText, fontWeight: FontWeight.w600),
      ),
    );
  }
}

List<String> _splitKeywords(String text) => text
    .split(RegExp(r'[،,]'))
    .map((String e) => e.trim())
    .where((String e) => e.isNotEmpty)
    .toList();

// =============================================================================
// محرر التصنيف
// =============================================================================

/// يفتح محرر التصنيف ويعيد التصنيف بعد حفظه (أو null).
Future<TxCategory?> showCategoryEditor(
  BuildContext context, {
  TxCategory? category,
  TxType type = TxType.expense,
}) {
  return showModalBottomSheet<TxCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) => _CategoryEditor(category: category, initialType: type),
  );
}

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({required this.category, required this.initialType});

  final TxCategory? category;
  final TxType initialType;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  late final TextEditingController _name;
  late final TextEditingController _keywords;
  late final TextEditingController _budget;
  late TxType _type;
  late String _icon;
  late int _color;
  String? _error;

  @override
  void initState() {
    super.initState();
    final TxCategory? c = widget.category;
    final double? budget = c?.budget;
    _name = TextEditingController(text: c?.name ?? '');
    _keywords = TextEditingController(text: c?.keywords.join('، ') ?? '');
    _budget = TextEditingController(text: budget != null && budget > 0 ? Fmt.plain(budget) : '');
    _type = c?.type ?? (widget.initialType == TxType.income ? TxType.income : TxType.expense);
    _icon = c?.iconKey ?? 'category';
    _color = c?.colorIndex ?? 2;
  }

  @override
  void dispose() {
    _name.dispose();
    _keywords.dispose();
    _budget.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم التصنيف');
      return;
    }
    final WalletStore store = context.walletRead;
    final double? budget = _type == TxType.expense ? Fmt.parseAmount(_budget.text) : null;
    final TxCategory base = widget.category ??
        TxCategory(id: newId(), name: name, type: _type, iconKey: _icon, colorIndex: _color);
    final TxCategory result = base.copyWith(
      name: name,
      type: widget.category == null ? _type : null,
      iconKey: _icon,
      colorIndex: _color,
      keywords: _splitKeywords(_keywords.text),
      budget: budget,
      clearBudget: budget == null || budget <= 0,
    );
    store.upsertCategory(result);
    Navigator.of(context).pop(result);
  }

  Future<void> _delete() async {
    final TxCategory? c = widget.category;
    if (c == null) return;
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final int usage = store.usageOfCategory(c.id);
    final bool ok = await confirmDialog(
      context,
      title: 'حذف التصنيف',
      message: usage > 0
          ? 'سيتم نقل $usage عملية مسجّلة في «${c.name}» إلى تصنيف «أخرى». هل تريد المتابعة؟'
          : 'هل تريد حذف تصنيف «${c.name}»؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    store.deleteCategory(c.id);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, content: Text('تم حذف تصنيف «${c.name}»')));
  }

  @override
  Widget build(BuildContext context) {
    final TxCategory? c = widget.category;
    final Color color = AppSwatches.at(_color);
    return _EditorSheet(
      title: c == null ? 'تصنيف جديد' : 'تعديل التصنيف',
      onSave: _save,
      onDelete: c != null && !c.isSystem ? _delete : null,
      children: <Widget>[
        Row(
          children: <Widget>[
            CategoryAvatar(icon: AppIcons.of(_icon), color: color, size: 56, filled: true),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _name,
                autofocus: c == null,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() => _error = null),
                decoration: appInputDecoration(context, hint: 'اسم التصنيف'),
              ),
            ),
          ],
        ),
        _ErrorText(_error),
        if (c == null) ...<Widget>[
          const _Label('النوع'),
          SegmentedTabs<TxType>(
            values: const <TxType>[TxType.expense, TxType.income],
            selected: _type,
            labelOf: (TxType t) => t.label,
            colorOf: (TxType t) => t.color,
            onChanged: (TxType t) => setState(() => _type = t),
          ),
        ],
        const _Label('الأيقونة'),
        IconPickerGrid(
          keys: AppIcons.categoryKeys,
          selected: _icon,
          color: color,
          onSelected: (String k) => setState(() => _icon = k),
        ),
        const _Label('اللون'),
        ColorPickerRow(selected: _color, onSelected: (int i) => setState(() => _color = i)),
        const _Label('كلمات التعرّف التلقائي'),
        TextField(
          controller: _keywords,
          minLines: 1,
          maxLines: 3,
          decoration: appInputDecoration(
            context,
            hint: 'مثلاً: قهوة، كافيه، مشروبات',
            icon: Icons.auto_awesome_rounded,
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
          child: Text(
            'افصل بينها بفاصلة. يستخدمها «الإدخال الذكي» لاختيار هذا التصنيف تلقائياً.',
            style: TextStyle(fontSize: 12, color: context.palette.textMuted, height: 1.5),
          ),
        ),
        if (_type == TxType.expense) ...<Widget>[
          const _Label('الميزانية الشهرية (اختياري)'),
          TextField(
            controller: _budget,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInputFormatters(),
            decoration: appInputDecoration(
              context,
              hint: 'بدون حد',
              icon: Icons.savings_rounded,
              suffixText: context.wallet.currency,
            ),
          ),
        ],
      ],
    );
  }
}

// =============================================================================
// محرر الحساب
// =============================================================================

Future<void> showAccountEditor(BuildContext context, {Account? account}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) => _AccountEditor(account: account),
  );
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({required this.account});

  final Account? account;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final TextEditingController _name;
  late final TextEditingController _balance;
  late final TextEditingController _keywords;
  late String _icon;
  late int _color;
  bool _makeDefault = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final Account? a = widget.account;
    _name = TextEditingController(text: a?.name ?? '');
    _balance = TextEditingController(
      text: a != null && a.initialBalance != 0 ? Fmt.plain(a.initialBalance) : '',
    );
    _keywords = TextEditingController(text: a?.keywords.join('، ') ?? '');
    _icon = a?.iconKey ?? 'wallet';
    _color = a?.colorIndex ?? 14;
    if (a != null) _makeDefault = WalletScope.read(context).defaultAccountId == a.id;
  }

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    _keywords.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسم الحساب');
      return;
    }
    final String balanceText = _balance.text.trim();
    final double? balance = balanceText.isEmpty ? 0.0 : Fmt.parseAmount(balanceText);
    if (balance == null) {
      setState(() => _error = 'الرصيد الافتتاحي غير صحيح');
      return;
    }
    final WalletStore store = context.walletRead;
    final Account base = widget.account ??
        Account(id: newId(), name: name, iconKey: _icon, colorIndex: _color);
    store.upsertAccount(
      base.copyWith(
        name: name,
        iconKey: _icon,
        colorIndex: _color,
        initialBalance: balance,
        keywords: _splitKeywords(_keywords.text),
      ),
      makeDefault: _makeDefault,
    );
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final Account? a = widget.account;
    if (a == null) return;
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool ok = await confirmDialog(
      context,
      title: 'حذف الحساب',
      message: 'هل تريد حذف حساب «${a.name}»؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final String? error = store.deleteAccount(a.id);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, content: Text('تم حذف حساب «${a.name}»')));
  }

  @override
  Widget build(BuildContext context) {
    final Account? a = widget.account;
    final Color color = AppSwatches.at(_color);
    return _EditorSheet(
      title: a == null ? 'حساب جديد' : 'تعديل الحساب',
      onSave: _save,
      onDelete: a == null ? null : _delete,
      children: <Widget>[
        Row(
          children: <Widget>[
            CategoryAvatar(icon: AppIcons.of(_icon), color: color, size: 56, filled: true),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _name,
                autofocus: a == null,
                onChanged: (_) => setState(() => _error = null),
                decoration: appInputDecoration(context, hint: 'اسم الحساب (مثلاً: بنك مصر)'),
              ),
            ),
          ],
        ),
        _ErrorText(_error),
        const _Label('الرصيد الافتتاحي'),
        TextField(
          controller: _balance,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          inputFormatters: amountInputFormatters(allowNegative: true),
          decoration: appInputDecoration(
            context,
            hint: '0',
            icon: Icons.account_balance_wallet_rounded,
            suffixText: context.wallet.currency,
          ),
        ),
        const _Label('الأيقونة'),
        IconPickerGrid(
          keys: AppIcons.accountKeys,
          selected: _icon,
          color: color,
          onSelected: (String k) => setState(() => _icon = k),
        ),
        const _Label('اللون'),
        ColorPickerRow(selected: _color, onSelected: (int i) => setState(() => _color = i)),
        const _Label('كلمات التعرّف التلقائي'),
        TextField(
          controller: _keywords,
          decoration: appInputDecoration(
            context,
            hint: 'مثلاً: فيزا، كارت، بنك مصر',
            icon: Icons.auto_awesome_rounded,
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 4),
          value: _makeDefault,
          onChanged: (bool v) => setState(() => _makeDefault = v),
          title: const Text('الحساب الافتراضي', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('يُختار تلقائياً عند تسجيل أي عملية جديدة'),
        ),
      ],
    );
  }
}

// =============================================================================
// محرر الاختصار السريع
// =============================================================================

Future<void> showTemplateEditor(BuildContext context, {QuickTemplate? template}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) => _TemplateEditor(template: template),
  );
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({required this.template});

  final QuickTemplate? template;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late TxType _type;
  String? _categoryId;
  late String _accountId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final WalletStore store = WalletScope.read(context);
    final QuickTemplate? t = widget.template;
    _title = TextEditingController(text: t?.title ?? '');
    _amount = TextEditingController(text: t != null ? Fmt.plain(t.amount) : '');
    _type = t?.type ?? TxType.expense;
    _categoryId = t?.categoryId;
    _accountId = store.accountById(t?.accountId)?.id ?? store.defaultAccountId;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final WalletStore store = context.walletRead;
    final double? amount = Fmt.parseAmount(_amount.text);
    final String? categoryId = _categoryId;
    final TxCategory? category = store.categoryById(categoryId);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغاً صحيحاً');
      return;
    }
    if (categoryId == null || category == null || category.type != _type) {
      setState(() => _error = 'اختر التصنيف');
      return;
    }
    final String title = _title.text.trim().isEmpty ? category.name : _title.text.trim();
    store.upsertTemplate(QuickTemplate(
      id: widget.template?.id ?? newId(),
      title: title,
      type: _type,
      amount: amount,
      categoryId: categoryId,
      accountId: _accountId,
      note: widget.template?.note ?? '',
    ));
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final QuickTemplate? t = widget.template;
    if (t == null) return;
    final WalletStore store = context.walletRead;
    final bool ok = await confirmDialog(
      context,
      title: 'حذف الاختصار',
      message: 'هل تريد حذف اختصار «${t.title}»؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    store.deleteTemplate(t.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final QuickTemplate? t = widget.template;
    final List<TxCategory> categories = store.categoriesByUsage(_type);
    return _EditorSheet(
      title: t == null ? 'اختصار سريع جديد' : 'تعديل الاختصار',
      onSave: _save,
      onDelete: t == null ? null : _delete,
      children: <Widget>[
        SegmentedTabs<TxType>(
          values: const <TxType>[TxType.expense, TxType.income],
          selected: _type,
          labelOf: (TxType v) => v.label,
          colorOf: (TxType v) => v.color,
          iconOf: (TxType v) => v.icon,
          onChanged: (TxType v) => setState(() {
            _type = v;
            _categoryId = null;
          }),
        ),
        const _Label('الاسم'),
        TextField(
          controller: _title,
          decoration: appInputDecoration(context, hint: 'مثلاً: قهوة الصباح', icon: Icons.bolt_rounded),
        ),
        const _Label('المبلغ'),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: amountInputFormatters(),
          onChanged: (_) => setState(() => _error = null),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          decoration: appInputDecoration(
            context,
            hint: '0',
            icon: Icons.payments_rounded,
            suffixText: store.currency,
          ),
        ),
        const _Label('التصنيف'),
        CategoryGrid(
          categories: categories,
          selectedId: _categoryId,
          onSelected: (TxCategory c) => setState(() {
            _categoryId = c.id;
            _error = null;
          }),
        ),
        const _Label('الحساب'),
        AccountChips(
          accounts: store.accounts,
          selectedId: _accountId,
          onSelected: (Account a) => setState(() => _accountId = a.id),
        ),
        _ErrorText(_error),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// widgets/transaction_actions.dart
// -----------------------------------------------------------------------------

/// حذف عملية مع إمكانية التراجع.
void deleteWithUndo(BuildContext context, WalletTransaction tx) {
  final WalletStore store = context.walletRead;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final WalletTransaction? removed = store.deleteTransaction(tx.id);
  if (removed == null) return;
  HapticFeedback.mediumImpact();
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
    content: const Text('تم حذف العملية'),
    action: SnackBarAction(label: 'تراجع', onPressed: () => store.restoreTransaction(removed)),
  ));
}

/// تسجيل عملية من اختصار سريع مع رسالة تأكيد وزر تراجع.
void useTemplateWithFeedback(BuildContext context, QuickTemplate template) {
  final WalletStore store = context.walletRead;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  HapticFeedback.lightImpact();
  final WalletTransaction tx = store.useTemplate(template);
  final String? alert = store.budgetAlertFor(tx);
  final String message =
      'تم تسجيل «${template.title}» بقيمة ${Fmt.money(template.amount, store.currency)}';
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
    content: Text(alert == null ? message : '$message\n$alert'),
    action: SnackBarAction(label: 'تراجع', onPressed: () => store.deleteTransaction(tx.id)),
  ));
}

/// قائمة خيارات العملية (ضغطة مطوّلة): تعديل، تكرار، حفظ كاختصار، حذف.
Future<void> showTransactionActions(BuildContext context, WalletTransaction tx) async {
  final WalletStore store = context.walletRead;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String? action = await showOptionsSheet<String>(
    context,
    title: 'خيارات العملية',
    options: <SheetOption<String>>[
      const SheetOption<String>(value: 'edit', label: 'تعديل', icon: Icons.edit_rounded),
      const SheetOption<String>(
        value: 'duplicate',
        label: 'تسجيلها مرة أخرى الآن',
        subtitle: 'نسخة من العملية بتاريخ اليوم',
        icon: Icons.content_copy_rounded,
      ),
      if (tx.type != TxType.transfer)
        const SheetOption<String>(
          value: 'template',
          label: 'حفظ كاختصار سريع',
          icon: Icons.bolt_rounded,
        ),
      const SheetOption<String>(
        value: 'delete',
        label: 'حذف',
        icon: Icons.delete_outline_rounded,
        destructive: true,
      ),
    ],
  );
  if (action == null || !context.mounted) return;

  switch (action) {
    case 'edit':
      await openTransactionEditor(context, existing: tx);
    case 'duplicate':
      final DateTime now = DateTime.now();
      final WalletTransaction copy = store.addTransaction(
        tx.copyWith(id: newId(), date: now, createdAt: now),
      );
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
        content: Text('تم تسجيل نسخة بقيمة ${Fmt.money(copy.amount, store.currency)}'),
        action: SnackBarAction(label: 'تراجع', onPressed: () => store.deleteTransaction(copy.id)),
      ));
    case 'template':
      final TxCategory? category = store.categoryById(tx.categoryId);
      store.upsertTemplate(QuickTemplate(
        id: newId(),
        title: tx.note.isNotEmpty ? tx.note : (category?.name ?? 'اختصار'),
        type: tx.type,
        amount: tx.amount,
        categoryId: tx.categoryId,
        accountId: tx.accountId,
      ));
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(duration: kSnackDuration, persist: false, content: Text('تمت إضافة الاختصار إلى الشاشة الرئيسية')),
      );
    case 'delete':
      deleteWithUndo(context, tx);
  }
}

// -----------------------------------------------------------------------------
// widgets/smart_entry_bar.dart
// -----------------------------------------------------------------------------

/// الإدخال الذكي: اكتب جملة قصيرة ويتم التسجيل فوراً.
/// أمثلة: «قهوة 35» — «بنزين ٣٠٠ فيزا» — «+5000 مرتب» — «إيجار 5.5 ألف امبارح»
class SmartEntryBar extends StatefulWidget {
  const SmartEntryBar({super.key});

  @override
  State<SmartEntryBar> createState() => _SmartEntryBarState();
}

class _SmartEntryBarState extends State<SmartEntryBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  static const List<String> _examples = <String>[
    'قهوة 35',
    'بنزين 300 فيزا',
    'غداء 120 امبارح',
    '+5000 مرتب',
    '+3500 عمل حر فودافون كاش',
    'إيجار 5.5 ألف',
  ];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String text = _controller.text.trim();
    if (text.isEmpty) return;
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final SmartEntryResult r = SmartParser.parse(
      text,
      categories: store.categories,
      accounts: store.accounts,
    );
    final double? amount = r.amount;
    if (amount == null || amount <= 0) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, 
        content: Text('اكتب المبلغ مع الوصف، مثلاً: «غداء 85» أو «+5000 مرتب»'),
      ));
      return;
    }

    _controller.clear();
    _focus.unfocus();

    final String accountId = r.account?.id ?? store.defaultAccountId;
    if (r.category == null) {
      // لم نتعرف على التصنيف: نفتح شاشة التسجيل بالبيانات المفهومة.
      openTransactionEditor(
        context,
        initialType: r.type,
        initialAmount: amount,
        initialNote: r.note,
        initialAccountId: accountId,
        initialDate: r.date,
      );
      return;
    }

    HapticFeedback.mediumImpact();
    final WalletTransaction tx = store.addTransaction(WalletTransaction(
      id: newId(),
      type: r.type,
      amount: amount,
      categoryId: r.category!.id,
      accountId: accountId,
      date: r.date,
      note: r.note,
      createdAt: DateTime.now(),
    ));
    final Account? account = store.accountById(accountId);
    final String? alert = store.budgetAlertFor(tx);
    final String day =
        AppDates.sameDay(r.date, DateTime.now()) ? '' : ' بتاريخ ${AppDates.relativeDay(r.date)}';
    final String message = 'تم تسجيل ${tx.type.label} ${Fmt.money(amount, store.currency)} '
        'في «${r.category!.name}» من ${account?.name ?? ''}$day';
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(persist: false, 
      content: Text(alert == null ? message : '$message\n$alert'),
      duration: alert == null ? kSnackDuration : const Duration(seconds: 4),
      action: SnackBarAction(
        label: 'تراجع',
        onPressed: () => store.deleteTransaction(tx.id),
      ),
    ));
  }

  void _showExamples() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        final AppPalette palette = sheetContext.palette;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'الإدخال الذكي',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: palette.textPrimary),
                ),
                const SizedBox(height: 8),
                Text(
                  'اكتب المبلغ مع كلمة تصف العملية، وسيتعرّف التطبيق تلقائياً على التصنيف '
                  'والحساب (مثل: فيزا، كاش، فودافون كاش) واليوم (أمس). '
                  'ابدأ بعلامة + لتسجيل دخل، واكتب «ألف» بعد الرقم للآلاف.',
                  style: TextStyle(fontSize: 13.5, height: 1.7, color: palette.textSecondary),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final String e in _examples)
                      SelectChip(
                        label: e,
                        icon: Icons.north_west_rounded,
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          _controller.text = e;
                          _controller.selection = TextSelection.collapsed(offset: e.length);
                          _focus.requestFocus();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// معاينة فورية لما سيُسجَّل أثناء الكتابة.
  String? _previewText(WalletStore store) {
    final String text = _controller.text.trim();
    if (text.isEmpty) return null;
    final SmartEntryResult r = SmartParser.parse(
      text,
      categories: store.categories,
      accounts: store.accounts,
    );
    final double? amount = r.amount;
    if (amount == null || amount <= 0) return 'اكتب المبلغ مع الوصف';
    final String account = (r.account ?? store.accountById(store.defaultAccountId))?.name ?? '';
    final String category = r.category?.name ?? 'ستختار التصنيف في الخطوة التالية';
    return 'سيُسجَّل ${r.type.label} ${Fmt.money(amount, store.currency)} • $category • '
        '$account • ${AppDates.relativeDay(r.date)}';
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final bool focused = _focus.hasFocus;
    final String? preview = _previewText(context.wallet);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildField(palette, focused),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: preview == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 6, 0),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.check_circle_rounded, size: 16, color: palette.incomeText),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.incomeText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildField(AppPalette palette, bool focused) {
    return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 6, 4),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: focused ? AppColors.gold : palette.cardBorder,
            width: focused ? 1.6 : 1,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(color: palette.shadow, blurRadius: 16, offset: const Offset(0, 6)),
          ],
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.auto_awesome_rounded, color: AppColors.gold, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                textInputAction: TextInputAction.send,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 15, color: palette.textPrimary),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  hintText: 'سجّل بسرعة: «قهوة 35» أو «+5000 مرتب»',
                  hintStyle: TextStyle(color: palette.textMuted, fontSize: 13.5),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            IconButton(
              tooltip: 'أمثلة وطريقة الاستخدام',
              onPressed: _showExamples,
              icon: Icon(Icons.help_outline_rounded, color: palette.textMuted, size: 21),
            ),
            Material(
              color: AppColors.lapis,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _submit,
                child: const SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 21),
                ),
              ),
            ),
          ],
        ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/add_transaction_screen.dart
// -----------------------------------------------------------------------------

/// نتيجة شاشة التسجيل (لعرض رسالة التأكيد مع زر التراجع).
class EditorResult {
  const EditorResult({required this.message, this.undo, this.alert});

  final String message;
  final VoidCallback? undo;
  final String? alert;
}

/// يفتح شاشة تسجيل/تعديل عملية ثم يعرض رسالة النتيجة مع زر «تراجع».
Future<void> openTransactionEditor(
  BuildContext context, {
  WalletTransaction? existing,
  TxType initialType = TxType.expense,
  double? initialAmount,
  String? initialNote,
  String? initialCategoryId,
  String? initialAccountId,
  DateTime? initialDate,
  RepeatFrequency initialRepeat = RepeatFrequency.none,
}) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final EditorResult? result = await showAdaptivePage<EditorResult>(
    context,
    width: 600,
    builder: (BuildContext context) => AddTransactionScreen(
        existing: existing,
        initialType: initialType,
        initialAmount: initialAmount,
        initialNote: initialNote,
        initialCategoryId: initialCategoryId,
        initialAccountId: initialAccountId,
        initialDate: initialDate,
        initialRepeat: initialRepeat,
      ),
  );
  if (result == null) return;
  final VoidCallback? undo = result.undo;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(persist: false, 
      content: Text(result.alert == null ? result.message : '${result.message}\n${result.alert}'),
      duration: result.alert == null ? kSnackDuration : const Duration(seconds: 4),
      action: undo == null ? null : SnackBarAction(label: 'تراجع', onPressed: undo),
    ),
  );
}

/// شاشة تسجيل عملية: نوع العملية، لوحة أرقام بحاسبة، تصنيفات مرتبة ذكياً،
/// اقتراحات للمبالغ والملاحظات، تاريخ سريع، تكرار تلقائي، وحفظ كاختصار.
class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({
    super.key,
    this.existing,
    this.initialType = TxType.expense,
    this.initialAmount,
    this.initialNote,
    this.initialCategoryId,
    this.initialAccountId,
    this.initialDate,
    this.initialRepeat = RepeatFrequency.none,
  });

  final WalletTransaction? existing;
  final TxType initialType;
  final double? initialAmount;
  final String? initialNote;
  final String? initialCategoryId;
  final String? initialAccountId;
  final DateTime? initialDate;
  final RepeatFrequency initialRepeat;

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  late TxType _type;
  String _expr = '';
  String? _expenseCategoryId;
  String? _incomeCategoryId;
  late String _accountId;
  String? _toAccountId;
  late DateTime _date;
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocus = FocusNode();
  RepeatFrequency _repeat = RepeatFrequency.none;
  bool _saveAsTemplate = false;
  bool _keypadOpen = true;
  String? _error;
  int _savedInSession = 0;
  late List<TxCategory> _expenseCategories;
  late List<TxCategory> _incomeCategories;

  bool get _editing => widget.existing != null;

  String? get _categoryId => _type == TxType.income ? _incomeCategoryId : _expenseCategoryId;

  @override
  void initState() {
    super.initState();
    final WalletStore store = WalletScope.read(context);
    _expenseCategories = store.categoriesByUsage(TxType.expense);
    _incomeCategories = store.categoriesByUsage(TxType.income);

    final WalletTransaction? existing = widget.existing;
    if (existing != null) {
      _type = existing.type;
      _expr = Fmt.plain(existing.amount);
      if (existing.type == TxType.income) {
        _incomeCategoryId = existing.categoryId;
      } else if (existing.type == TxType.expense) {
        _expenseCategoryId = existing.categoryId;
      }
      _accountId = existing.accountId;
      _toAccountId = existing.toAccountId;
      _date = existing.date;
      _noteController.text = existing.note;
    } else {
      _type = widget.initialType;
      final double? amount = widget.initialAmount;
      if (amount != null && amount > 0) _expr = Fmt.plain(amount);
      final TxCategory? category = store.categoryById(widget.initialCategoryId);
      if (category != null) {
        if (category.type == TxType.income) {
          _incomeCategoryId = category.id;
        } else {
          _expenseCategoryId = category.id;
        }
      }
      _accountId = store.accountById(widget.initialAccountId)?.id ?? store.defaultAccountId;
      _toAccountId = _otherAccount(store, _accountId);
      _date = widget.initialDate ?? DateTime.now();
      _noteController.text = widget.initialNote ?? '';
      _repeat = widget.initialRepeat;
    }
    _noteFocus.addListener(_onFocusChanged);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    _noteFocus.removeListener(_onFocusChanged);
    _noteFocus.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  // لوحة مفاتيح الكمبيوتر (ويندوز): الأرقام والعمليات والمسح تعمل كأزرار لوحة المبلغ،
  // وDelete يمسح المبلغ، وEnter يحفظ. لا تعمل أثناء الكتابة في حقل نصي،
  // ولا حين تكون نافذة أو قائمة أخرى مفتوحة فوق هذه الشاشة.
  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyUpEvent || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null && focused.findAncestorStateOfType<EditableTextState>() != null) return false;
    final LogicalKeyboardKey k = event.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _save();
      return true;
    }
    if (k == LogicalKeyboardKey.delete) {
      _clearAmount();
      return true;
    }
    final String? key = _keypadKeyFor(event);
    if (key == null) return false;
    _keypadOpen = true;
    _onKey(key);
    return true;
  }

  static const String _westernDigits = '0123456789';
  static const String _easternDigits = '٠١٢٣٤٥٦٧٨٩';

  static String? _keypadKeyFor(KeyEvent event) {
    final LogicalKeyboardKey k = event.logicalKey;
    if (k == LogicalKeyboardKey.backspace) return 'back';
    if (k == LogicalKeyboardKey.numpadAdd) return '+';
    if (k == LogicalKeyboardKey.numpadSubtract) return '-';
    if (k == LogicalKeyboardKey.numpadMultiply) return '×';
    if (k == LogicalKeyboardKey.numpadDivide) return '÷';
    if (k == LogicalKeyboardKey.numpadDecimal) return '.';
    final String? ch = event.character;
    if (ch == null || ch.length != 1) return null;
    if (_westernDigits.contains(ch)) return ch;
    final int eastern = _easternDigits.indexOf(ch);
    if (eastern >= 0) return _westernDigits[eastern];
    switch (ch) {
      case '.':
      case ',':
      case '٫':
        return '.';
      case '+':
        return '+';
      case '-':
        return '-';
      case '*':
      case '×':
        return '×';
      case '/':
      case '÷':
        return '÷';
    }
    return null;
  }

  String? _otherAccount(WalletStore store, String id) {
    for (final Account a in store.accounts) {
      if (a.id != id) return a.id;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // الأحداث
  // ---------------------------------------------------------------------------

  void _onKey(String key) {
    setState(() {
      _expr = Calculator.input(_expr, key);
      _error = null;
    });
  }

  void _clearAmount() => setState(() => _expr = '');

  void _openKeypad() {
    FocusScope.of(context).unfocus();
    setState(() => _keypadOpen = true);
  }

  void _setType(TxType type) {
    if (type == _type) return;
    HapticFeedback.selectionClick();
    final WalletStore store = context.walletRead;
    setState(() {
      _type = type;
      _error = null;
      if (type == TxType.transfer && (_toAccountId == null || _toAccountId == _accountId)) {
        _toAccountId = _otherAccount(store, _accountId);
      }
    });
  }

  void _selectCategory(TxCategory category) {
    HapticFeedback.selectionClick();
    setState(() {
      if (category.type == TxType.income) {
        _incomeCategoryId = category.id;
      } else {
        _expenseCategoryId = category.id;
      }
      _error = null;
    });
  }

  Future<void> _addCategory() async {
    final TxType type = _type == TxType.income ? TxType.income : TxType.expense;
    final TxCategory? created = await showCategoryEditor(context, type: type);
    if (created == null || !mounted) return;
    setState(() {
      if (created.type == TxType.income) {
        _incomeCategories = <TxCategory>[created, ..._incomeCategories];
        _incomeCategoryId = created.id;
      } else {
        _expenseCategories = <TxCategory>[created, ..._expenseCategories];
        _expenseCategoryId = created.id;
      }
    });
  }

  void _setDay(int daysAgo) {
    final DateTime now = DateTime.now();
    setState(() {
      _date = DateTime(now.year, now.month, now.day - daysAgo, _date.hour, _date.minute);
    });
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: tr('اختر تاريخ العملية'),
      cancelText: tr('إلغاء'),
      confirmText: tr('تم'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute);
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
      helpText: tr('اختر الوقت'),
      cancelText: tr('إلغاء'),
      confirmText: tr('تم'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime(_date.year, _date.month, _date.day, picked.hour, picked.minute);
    });
  }

  Future<void> _pickRepeat() async {
    final RepeatFrequency? picked = await showOptionsSheet<RepeatFrequency>(
      context,
      title: 'التكرار التلقائي',
      selected: _repeat,
      options: <SheetOption<RepeatFrequency>>[
        for (final RepeatFrequency f in RepeatFrequency.values)
          SheetOption<RepeatFrequency>(
            value: f,
            label: f.label,
            icon: f == RepeatFrequency.none ? Icons.block_rounded : Icons.repeat_rounded,
            subtitle: f == RepeatFrequency.none ? null : 'تُسجَّل تلقائياً في موعدها عند فتح التطبيق',
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _repeat = picked);
  }

  void _fail(String message) {
    HapticFeedback.heavyImpact();
    setState(() => _error = message);
  }

  void _save({bool addAnother = false}) {
    final WalletStore store = context.walletRead;
    final double? value = Calculator.evaluate(_expr);
    if (value == null || value <= 0) {
      _fail('أدخل مبلغاً صحيحاً أكبر من صفر');
      return;
    }
    final double amount = (value * 100).roundToDouble() / 100;
    final String? categoryId = _categoryId;
    if (_type != TxType.transfer && categoryId == null) {
      _fail('اختر التصنيف أولاً');
      return;
    }
    if (_type == TxType.transfer && (_toAccountId == null || _toAccountId == _accountId)) {
      _fail('اختر حسابين مختلفين للتحويل');
      return;
    }

    final WalletTransaction? existing = widget.existing;
    final String? ruleId =
        existing == null && _repeat != RepeatFrequency.none ? newId() : null;
    final WalletTransaction tx = WalletTransaction(
      id: existing?.id ?? newId(),
      type: _type,
      amount: amount,
      categoryId: _type == TxType.transfer ? '' : categoryId!,
      accountId: _accountId,
      toAccountId: _type == TxType.transfer ? _toAccountId : null,
      date: _date,
      note: _noteController.text.trim(),
      recurringId: existing?.recurringId ?? ruleId,
      createdAt: existing?.createdAt ?? DateTime.now(),
    );

    HapticFeedback.mediumImpact();

    if (existing != null) {
      store.updateTransaction(tx);
      Navigator.of(context).pop(EditorResult(
        message: 'تم حفظ التعديلات',
        undo: () => store.updateTransaction(existing),
      ));
      return;
    }

    store.addTransaction(tx);
    if (ruleId != null) {
      store.addRecurring(RecurringRule.fromTransaction(tx, _repeat, id: ruleId));
    }
    String? templateId;
    if (_saveAsTemplate && _type != TxType.transfer) {
      templateId = newId();
      final String title = tx.note.isNotEmpty ? tx.note : (store.categoryById(tx.categoryId)?.name ?? 'اختصار');
      store.upsertTemplate(QuickTemplate(
        id: templateId,
        title: title,
        type: tx.type,
        amount: tx.amount,
        categoryId: tx.categoryId,
        accountId: tx.accountId,
      ));
    }
    final String? alert = store.budgetAlertFor(tx);
    final String? createdTemplateId = templateId;
    void undo() {
      store.deleteTransaction(tx.id);
      if (ruleId != null) store.deleteRecurring(ruleId);
      if (createdTemplateId != null) store.deleteTemplate(createdTemplateId);
    }

    final String amountText = Fmt.money(tx.amount, store.currency);
    if (addAnother) {
      _savedInSession++;
      setState(() {
        _expr = '';
        _noteController.clear();
        _repeat = RepeatFrequency.none;
        _saveAsTemplate = false;
        _error = null;
        _keypadOpen = true;
      });
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(persist: false, 
        content: Text(alert ?? 'تم حفظ $amountText — سجّل العملية التالية'),
        duration: kSnackDuration,
        action: SnackBarAction(label: 'تراجع', onPressed: undo),
      ));
      return;
    }

    Navigator.of(context).pop(EditorResult(
      message: _savedInSession > 0
          ? 'تم حفظ ${_savedInSession + 1} عمليات'
          : 'تم حفظ ${tx.type.label} بقيمة $amountText',
      alert: alert,
      undo: undo,
    ));
  }

  Future<void> _delete() async {
    final WalletTransaction? existing = widget.existing;
    if (existing == null) return;
    final bool ok = await confirmDialog(
      context,
      title: 'حذف العملية',
      message: 'هل تريد حذف هذه العملية؟ يمكنك التراجع مباشرة بعد الحذف.',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final WalletStore store = context.walletRead;
    store.deleteTransaction(existing.id);
    Navigator.of(context).pop(EditorResult(
      message: 'تم حذف العملية',
      undo: () => store.restoreTransaction(existing),
    ));
  }

  // ---------------------------------------------------------------------------
  // الواجهة
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final Color accent = _type.color;
    final double? value = Calculator.evaluate(_expr);
    final bool keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bool showKeypad = _keypadOpen && !_noteFocus.hasFocus && !keyboardOpen;

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _buildHeader(palette),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedTabs<TxType>(
                values: TxType.values,
                selected: _type,
                labelOf: (TxType t) => t.label,
                colorOf: (TxType t) => t.color,
                iconOf: (TxType t) => t.icon,
                onChanged: _setType,
              ),
            ),
            _AmountDisplay(
              expr: _expr,
              value: value,
              color: accent,
              currency: store.currency,
              active: showKeypad,
              onTap: _openKeypad,
            ),
            Expanded(
              child: NotificationListener<UserScrollNotification>(
                onNotification: (UserScrollNotification n) {
                  if (n.direction == ScrollDirection.reverse && _keypadOpen) {
                    setState(() => _keypadOpen = false);
                  }
                  return false;
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: _buildForm(store, palette),
                ),
              ),
            ),
            _buildBottomPanel(palette, accent, showKeypad),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'إغلاق',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
          Expanded(
            child: Text(
              _editing ? 'تعديل العملية' : 'عملية جديدة',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.textPrimary),
            ),
          ),
          if (_editing)
            IconButton(
              tooltip: 'حذف العملية',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded, color: AppColors.expense),
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }

  List<Widget> _buildForm(WalletStore store, AppPalette palette) {
    final List<Widget> children = <Widget>[];
    final String? categoryId = _categoryId;

    // اقتراحات المبالغ السابقة لنفس التصنيف
    if (_type != TxType.transfer) {
      final List<double> amounts = store.recentAmounts(categoryId);
      if (amounts.isNotEmpty) {
        children.add(_Section(
          title: 'مبالغ سابقة لهذا التصنيف',
          child: SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: amounts.length,
              separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int i) => SelectChip(
                label: Fmt.money(amounts[i], store.currency),
                dense: true,
                icon: Icons.history_rounded,
                color: _type.color,
                selected: Calculator.evaluate(_expr) == amounts[i],
                onTap: () => setState(() {
                  _expr = Fmt.plain(amounts[i]);
                  _error = null;
                }),
              ),
            ),
          ),
        ));
      }
    }

    if (_type == TxType.transfer) {
      children.add(_Section(
        title: 'من حساب',
        child: AccountChips(
          accounts: store.accounts,
          selectedId: _accountId,
          balances: store.balances,
          currency: store.currency,
          onSelected: (Account a) => setState(() {
            _accountId = a.id;
            if (_toAccountId == a.id) _toAccountId = _otherAccount(store, a.id);
          }),
        ),
      ));
      children.add(Align(
        alignment: Alignment.center,
        child: IconButton(
          tooltip: 'تبديل الحسابين',
          onPressed: _toAccountId == null
              ? null
              : () => setState(() {
                    final String from = _accountId;
                    _accountId = _toAccountId!;
                    _toAccountId = from;
                  }),
          icon: const Icon(Icons.swap_vert_rounded, color: AppColors.transfer),
        ),
      ));
      children.add(_Section(
        title: 'إلى حساب',
        topPadding: 0,
        child: AccountChips(
          accounts: store.accounts,
          selectedId: _toAccountId,
          disabledId: _accountId,
          balances: store.balances,
          currency: store.currency,
          onSelected: (Account a) => setState(() => _toAccountId = a.id),
        ),
      ));
    } else {
      children.add(_Section(
        title: 'التصنيف',
        child: CategoryGrid(
          categories: _type == TxType.income ? _incomeCategories : _expenseCategories,
          selectedId: categoryId,
          onSelected: _selectCategory,
          onAdd: _addCategory,
        ),
      ));
      children.add(_Section(
        title: _type == TxType.income ? 'استلمت في حساب' : 'دفعت من حساب',
        child: AccountChips(
          accounts: store.accounts,
          selectedId: _accountId,
          onSelected: (Account a) => setState(() => _accountId = a.id),
        ),
      ));
    }

    // التاريخ والوقت
    final DateTime now = DateTime.now();
    final bool isToday = AppDates.sameDay(_date, now);
    final bool isYesterday = AppDates.daysBetween(_date, now) == 1;
    children.add(_Section(
      title: 'التاريخ',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          SelectChip(
            label: 'اليوم',
            icon: Icons.today_rounded,
            selected: isToday,
            onTap: () => _setDay(0),
          ),
          SelectChip(
            label: 'أمس',
            icon: Icons.history_rounded,
            selected: isYesterday,
            onTap: () => _setDay(1),
          ),
          SelectChip(
            label: isToday || isYesterday ? 'تاريخ آخر' : AppDates.dayMonthYear(_date),
            icon: Icons.date_range_rounded,
            selected: !isToday && !isYesterday,
            onTap: _pickDate,
          ),
          SelectChip(
            label: AppDates.time(_date),
            icon: Icons.schedule_rounded,
            onTap: _pickTime,
          ),
        ],
      ),
    ));

    // الملاحظة مع اقتراحات من السجل
    final List<String> notes = _type == TxType.transfer ? <String>[] : store.recentNotes(categoryId);
    children.add(_Section(
      title: 'ملاحظة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _noteController,
            focusNode: _noteFocus,
            textInputAction: TextInputAction.done,
            maxLength: 80,
            onSubmitted: (_) => _noteFocus.unfocus(),
            decoration: appInputDecoration(
              context,
              hint: _type == TxType.income ? 'مثلاً: مرتب شهر ديسمبر' : 'مثلاً: غداء مع فريق العمل',
              icon: Icons.notes_rounded,
            ).copyWith(counterText: ''),
          ),
          if (notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final String note in notes)
                  SelectChip(
                    label: note,
                    dense: true,
                    selected: _noteController.text.trim() == note,
                    onTap: () => setState(() {
                      _noteController.text = note;
                      _noteController.selection = TextSelection.collapsed(offset: note.length);
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
    ));

    // خيارات إضافية (للعمليات الجديدة فقط)
    if (!_editing) {
      children.add(_Section(
        title: 'خيارات إضافية',
        child: AppCard(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          radius: 18,
          child: Column(
            children: <Widget>[
              _OptionRow(
                icon: Icons.repeat_rounded,
                title: 'التكرار التلقائي',
                subtitle: _repeat == RepeatFrequency.none
                    ? 'للإيجار والاشتراكات والمرتب'
                    : 'ستُسجَّل ${_repeat.label} تلقائياً',
                trailing: Text(
                  _repeat.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _repeat == RepeatFrequency.none ? palette.textMuted : context.colors.primary,
                  ),
                ),
                onTap: _pickRepeat,
              ),
              if (_type != TxType.transfer) ...<Widget>[
                Divider(height: 1, color: palette.divider),
                _OptionRow(
                  icon: Icons.bolt_rounded,
                  title: 'حفظ كاختصار سريع',
                  subtitle: 'لتسجيلها لاحقاً بلمسة واحدة من الرئيسية',
                  trailing: Switch(
                    value: _saveAsTemplate,
                    onChanged: (bool v) => setState(() => _saveAsTemplate = v),
                  ),
                  onTap: () => setState(() => _saveAsTemplate = !_saveAsTemplate),
                ),
              ],
            ],
          ),
        ),
      ));
    }
    return children;
  }

  Widget _buildBottomPanel(AppPalette palette, Color accent, bool showKeypad) {
    return Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        boxShadow: <BoxShadow>[
          BoxShadow(color: palette.shadow, blurRadius: 20, offset: const Offset(0, -6)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(height: 10),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: showKeypad
                ? AmountKeypad(onKey: _onKey, onClear: _clearAmount, accent: accent)
                : const SizedBox(width: double.infinity),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _error == null
                ? const SizedBox(height: 4)
                : Padding(
                    key: ValueKey<String>(_error!),
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.expense),
                        const SizedBox(width: 6),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: palette.expenseText,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: <Widget>[
                _SquareButton(
                  tooltip: showKeypad ? 'إخفاء لوحة الأرقام' : 'إظهار لوحة الأرقام',
                  icon: showKeypad ? Icons.keyboard_arrow_down_rounded : Icons.dialpad_rounded,
                  color: palette.textSecondary,
                  background: palette.chip,
                  width: 48,
                  onTap: () {
                    if (showKeypad) {
                      setState(() => _keypadOpen = false);
                    } else {
                      _openKeypad();
                    }
                  },
                ),
                const SizedBox(width: 10),
                if (!_editing) ...<Widget>[
                  _SquareButton(
                    tooltip: 'حفظ وإضافة عملية أخرى',
                    icon: Icons.playlist_add_rounded,
                    color: accent,
                    background: fade(accent, context.isDark ? 0.2 : 0.1),
                    onTap: () => _save(addAnother: true),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    style: primaryButtonStyle(accent),
                    onPressed: () => _save(),
                    icon: const Icon(Icons.check_rounded),
                    label: Text(_editing ? 'حفظ التعديلات' : 'حفظ ال${_type.label}'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// عرض المبلغ الكبير مع التعبير الحسابي.
class _AmountDisplay extends StatelessWidget {
  const _AmountDisplay({
    required this.expr,
    required this.value,
    required this.color,
    required this.currency,
    required this.active,
    required this.onTap,
  });

  final String expr;
  final double? value;
  final Color color;
  final String currency;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final bool hasOperator = Calculator.hasOperator(expr);
    final double? v = value;
    final bool invalid = v == null || v < 0;
    final String big;
    if (expr.isEmpty) {
      big = '0';
    } else if (hasOperator) {
      big = v == null ? '—' : Fmt.number(v);
    } else {
      big = Calculator.prettyNumber(expr);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 22,
              child: AnimatedOpacity(
                opacity: hasOperator ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 150),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    Calculator.prettyExpression(expr),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: palette.textMuted),
                  ),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        big,
                        style: TextStyle(
                          fontSize: 46,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: expr.isEmpty ? palette.textMuted : (invalid ? AppColors.expense : color),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  currency,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: palette.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              height: 3,
              width: active ? 64 : 28,
              decoration: BoxDecoration(
                color: active ? color : palette.divider,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// قسم بعنوان داخل نموذج التسجيل.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.topPadding = 18});

  final String title;
  final Widget child;
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: context.palette.textSecondary,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// سطر خيار داخل بطاقة الخيارات الإضافية.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: fade(context.colors.primary, context.isDark ? 0.2 : 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: context.colors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: palette.textMuted)),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// زر مربع صغير بأيقونة.
class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.background,
    required this.onTap,
    this.width = 56,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final Color background;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: SizedBox(width: width, height: 54, child: Icon(icon, color: color, size: 26)),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/dashboard_screen.dart
// -----------------------------------------------------------------------------

/// الشاشة الرئيسية.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onSeeAll});

  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final Period period = store.currentMonth;
    final PeriodSummary summary = store.summary(period);
    final List<WalletTransaction> recent = store.transactions.take(6).toList();

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: <Widget>[
          const SliverToBoxAdapter(child: _Header()),
          SliverToBoxAdapter(
            child: BalanceCard(
              balance: store.totalBalance,
              income: summary.income,
              expense: summary.expense,
              periodLabel: AppDates.periodLabel(period, store.settings.monthStartDay),
              currency: store.currency,
              hidden: store.hideAmounts,
              onToggleHidden: store.toggleHideAmounts,
            ),
          ),
          const SliverToBoxAdapter(child: SmartEntryBar()),
          const SliverToBoxAdapter(child: _TemplatesStrip()),
          SliverToBoxAdapter(child: _BudgetCard(period: period, spent: summary.expense)),
          const SliverToBoxAdapter(child: _AccountsStrip()),
          SliverToBoxAdapter(
            child: SectionHeader(
              title: 'آخر العمليات',
              actionLabel: recent.isEmpty ? null : 'عرض الكل',
              onAction: onSeeAll,
            ),
          ),
          SliverToBoxAdapter(
            child: recent.isEmpty
                ? const _EmptyRecent()
                : AppCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: <Widget>[
                        for (int i = 0; i < recent.length; i++) ...<Widget>[
                          if (i > 0)
                            Divider(height: 1, indent: 72, color: context.palette.divider),
                          TransactionTile(
                            tx: recent[i],
                            showDate: !AppDates.sameDay(recent[i].date, DateTime.now()),
                            onTap: () => openTransactionEditor(context, existing: recent[i]),
                            onLongPress: () => showTransactionActions(context, recent[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final DateTime now = DateTime.now();
    final bool dark = context.isDark;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 14, 8),
      child: Row(
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFFF6D58E), AppColors.gold],
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(color: fade(AppColors.gold, 0.35), blurRadius: 12, offset: const Offset(0, 5)),
              ],
            ),
            child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF3B2A00)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${AppDates.greeting(now)} • ${AppDates.weekday(now)} ${AppDates.dayMonth(now)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                ),
                Text(
                  'Private',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: palette.textPrimary),
                ),
              ],
            ),
          ),
          CircleIconButton(
            icon: store.hideAmounts ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            tooltip: store.hideAmounts ? 'إظهار الأرصدة' : 'إخفاء الأرصدة',
            onTap: store.toggleHideAmounts,
          ),
          const SizedBox(width: 8),
          CircleIconButton(
            icon: dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            tooltip: dark ? 'الوضع الفاتح' : 'الوضع الداكن',
            onTap: () => store.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
          ),
        ],
      ),
    );
  }
}

/// شريط الاختصارات السريعة: تسجيل بلمسة واحدة.
class _TemplatesStrip extends StatelessWidget {
  const _TemplatesStrip();

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final List<QuickTemplate> templates = store.templates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(
          title: 'اختصارات سريعة',
          actionLabel: 'إدارة',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (BuildContext context) => const TemplatesScreen()),
          ),
        ),
        SizedBox(
          height: 116,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: templates.length + 1,
            separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int i) {
              if (i == templates.length) return const _AddTemplateCard();
              return _TemplateCard(template: templates[i]);
            },
          ),
        ),
      ],
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template});

  final QuickTemplate template;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final TxCategory? category = store.categoryById(template.categoryId);
    final Color color = category?.color ?? AppColors.lapis;
    return SizedBox(
      width: 126,
      child: Material(
        color: palette.card,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => useTemplateWithFeedback(context, template),
          onLongPress: () => showTemplateEditor(context, template: template),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: palette.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CategoryAvatar(
                      icon: category?.icon ?? AppIcons.of('bolt'),
                      color: color,
                      size: 36,
                    ),
                    const Spacer(),
                    Icon(Icons.bolt_rounded, size: 17, color: fade(AppColors.gold, 0.9)),
                  ],
                ),
                const Spacer(),
                Text(
                  template.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  Fmt.money(template.amount, store.currency),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: template.type == TxType.income ? palette.incomeText : palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddTemplateCard extends StatelessWidget {
  const _AddTemplateCard();

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return SizedBox(
      width: 110,
      child: Material(
        color: palette.chip,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => showTemplateEditor(context),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(Icons.add_circle_outline_rounded, color: context.colors.primary, size: 28),
              const SizedBox(height: 8),
              Text(
                'اختصار جديد',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: palette.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بطاقة الميزانية الشهرية مع المتاح يومياً.
class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.period, required this.spent});

  final Period period;
  final double spent;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final double? budget = store.settings.monthlyBudget;
    void openBudgets() => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (BuildContext context) => const BudgetsScreen()),
        );

    if (budget == null || budget <= 0) {
      return AppCard(
        margin: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        onTap: openBudgets,
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: fade(AppColors.gold, 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.savings_rounded, color: AppColors.gold),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'حدّد ميزانية شهرية',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: palette.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'تابع إنفاقك واعرف المبلغ المتاح لك يومياً حتى نهاية الشهر',
                    style: TextStyle(fontSize: 12.5, color: palette.textMuted, height: 1.5),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: palette.textMuted),
          ],
        ),
      );
    }

    final double ratio = spent / budget;
    final double remaining = budget - spent;
    final int daysLeft = math.max(1, AppDates.daysBetween(DateTime.now(), period.end));
    final double perDay = remaining > 0 ? remaining / daysLeft : 0.0;
    final Color color = ratio >= 1
        ? AppColors.expense
        : (ratio >= 0.8 ? AppColors.warning : AppColors.income);
    final Color textColor = ratio >= 1
        ? palette.expenseText
        : (ratio >= 0.8 ? palette.warningText : palette.incomeText);
    final String currency = store.currency;

    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      onTap: openBudgets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.savings_rounded, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ميزانية الشهر',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: palette.textPrimary),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: fade(color, 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  Fmt.percent(ratio),
                  style: TextStyle(color: textColor, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ProgressBar(value: ratio, color: color, height: 10),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(child: _MiniStat(label: 'المصروف', value: Fmt.money(spent, currency))),
              Expanded(
                child: _MiniStat(
                  label: remaining >= 0 ? 'المتبقي' : 'تجاوزت بمقدار',
                  value: Fmt.money(remaining.abs(), currency),
                  color: remaining >= 0 ? null : palette.expenseText,
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: 'متاح يومياً',
                  value: Fmt.money(perDay, currency),
                  color: remaining > 0 ? palette.incomeText : palette.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color ?? palette.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

/// شريط الحسابات والأرصدة.
class _AccountsStrip extends StatelessWidget {
  const _AccountsStrip();

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final List<Account> accounts = store.accounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(
          title: 'حساباتي',
          actionLabel: 'إدارة',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (BuildContext context) => const AccountsScreen()),
          ),
        ),
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: accounts.length,
            separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 10),
            itemBuilder: (BuildContext context, int i) {
              final Account a = accounts[i];
              final double balance = store.balanceOf(a.id);
              return SizedBox(
                width: 168,
                child: Material(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => TransactionsScreen(accountId: a.id),
                      ),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.cardBorder),
                      ),
                      child: Row(
                        children: <Widget>[
                          CategoryAvatar(icon: a.icon, color: a.color, size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  a.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    store.hideAmounts ? '••••' : Fmt.money(balance, store.currency),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: balance < 0 ? palette.expenseText : palette.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyRecent extends StatelessWidget {
  const _EmptyRecent();

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.receipt_long_rounded,
      title: 'لا توجد عمليات بعد',
      message: 'ابدأ بتسجيل أول مصروف لك، أو جرّب التطبيق ببيانات تجريبية لتشاهد كل المزايا.',
      actions: <Widget>[
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.lapis,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 46),
          ),
          onPressed: () => openTransactionEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('تسجيل عملية'),
        ),
        OutlinedButton.icon(
          style: outlineButtonStyle(context, height: 46),
          onPressed: () => context.walletRead.loadDemoData(),
          icon: const Icon(Icons.science_rounded),
          label: const Text('بيانات تجريبية'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// screens/transactions_screen.dart
// -----------------------------------------------------------------------------

/// سجل العمليات: بحث، فلترة حسب النوع والتصنيف والحساب، وتنقّل بين الشهور.
/// عند تمرير [accountId] تعمل كصفحة تفاصيل حساب.
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key, this.accountId});

  final String? accountId;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _DayGroup {
  _DayGroup(this.day);

  final DateTime day;
  final List<WalletTransaction> items = <WalletTransaction>[];
  double income = 0.0;
  double expense = 0.0;
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  TxType? _type;
  final Set<String> _categories = <String>{};
  final Set<String> _accounts = <String>{};

  /// null = كل الفترات.
  Period? _period;

  bool get _standalone => widget.accountId != null;

  @override
  void initState() {
    super.initState();
    final WalletStore store = WalletScope.read(context);
    final String? accountId = widget.accountId;
    if (accountId != null) {
      _accounts.add(accountId);
      _period = null;
    } else {
      _period = store.currentMonth;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  int get _activeFilters => _categories.length + (_standalone ? 0 : _accounts.length);

  bool _matches(WalletTransaction t, WalletStore store, String q) {
    final Period? period = _period;
    if (_type != null && t.type != _type) return false;
    if (q.isEmpty && period != null && !period.contains(t.date)) return false;
    if (_categories.isNotEmpty && !_categories.contains(t.categoryId)) return false;
    if (_accounts.isNotEmpty &&
        !_accounts.contains(t.accountId) &&
        !_accounts.contains(t.toAccountId)) {
      return false;
    }
    return store.matchesQuery(t, q);
  }

  List<_DayGroup> _group(List<WalletTransaction> list) {
    final List<_DayGroup> groups = <_DayGroup>[];
    for (final WalletTransaction t in list) {
      if (groups.isEmpty || !AppDates.sameDay(groups.last.day, t.date)) {
        groups.add(_DayGroup(AppDates.dateOnly(t.date)));
      }
      final _DayGroup g = groups.last;
      g.items.add(t);
      if (t.type == TxType.income) {
        g.income += t.amount;
      } else if (t.type == TxType.expense) {
        g.expense += t.amount;
      }
    }
    return groups;
  }

  Future<void> _openFilters() async {
    final WalletStore store = context.walletRead;
    final Set<String> categories = Set<String>.of(_categories);
    final Set<String> accounts = Set<String>.of(_accounts);
    final bool? apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final AppPalette palette = context.palette;
            Widget chipsFor(List<TxCategory> list) {
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final TxCategory c in list)
                    SelectChip(
                      label: c.name,
                      icon: c.icon,
                      color: c.color,
                      dense: true,
                      selected: categories.contains(c.id),
                      onTap: () => setSheetState(() {
                        if (!categories.remove(c.id)) categories.add(c.id);
                      }),
                    ),
                ],
              );
            }

            TextStyle head() => TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: palette.textSecondary,
                );

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
                  child: Text(
                    'فلترة العمليات',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: palette.textPrimary),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('تصنيفات المصروفات', style: head()),
                        const SizedBox(height: 10),
                        chipsFor(store.categoriesOf(TxType.expense)),
                        const SizedBox(height: 18),
                        Text('تصنيفات الدخل', style: head()),
                        const SizedBox(height: 10),
                        chipsFor(store.categoriesOf(TxType.income)),
                        if (!_standalone) ...<Widget>[
                          const SizedBox(height: 18),
                          Text('الحسابات', style: head()),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              for (final Account a in store.accounts)
                                SelectChip(
                                  label: a.name,
                                  icon: a.icon,
                                  color: a.color,
                                  dense: true,
                                  selected: accounts.contains(a.id),
                                  onTap: () => setSheetState(() {
                                    if (!accounts.remove(a.id)) accounts.add(a.id);
                                  }),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            style: outlineButtonStyle(context, height: 52),
                            onPressed: () => setSheetState(() {
                              categories.clear();
                              if (!_standalone) accounts.clear();
                            }),
                            child: const Text('إعادة تعيين'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            style: primaryButtonStyle(context.brand, height: 52),
                            onPressed: () => Navigator.of(sheetContext).pop(true),
                            child: const Text('تطبيق'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    if (apply != true || !mounted) return;
    setState(() {
      _categories
        ..clear()
        ..addAll(categories);
      _accounts
        ..clear()
        ..addAll(accounts);
    });
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final int startDay = store.settings.monthStartDay;
    final String q = Fmt.normalizeArabic(_query.trim());
    final List<WalletTransaction> list =
        store.transactions.where((WalletTransaction t) => _matches(t, store, q)).toList();

    double income = 0.0;
    double expense = 0.0;
    for (final WalletTransaction t in list) {
      if (t.type == TxType.income) {
        income += t.amount;
      } else if (t.type == TxType.expense) {
        expense += t.amount;
      }
    }
    final List<_DayGroup> groups = _group(list);
    final Period? period = _period;

    final Widget filterButton = Badge(
      isLabelVisible: _activeFilters > 0,
      label: Text('$_activeFilters'),
      backgroundColor: AppColors.gold,
      textColor: const Color(0xFF2B1D00),
      child: CircleIconButton(icon: Icons.tune_rounded, tooltip: 'فلترة', onTap: _openFilters),
    );

    final Widget content = CustomScrollView(
      slivers: <Widget>[
        if (!_standalone)
          SliverToBoxAdapter(
            child: PageTitle(
              title: 'العمليات',
              subtitle: 'كل ما سجّلته من مصروفات ودخل وتحويلات',
              trailing: filterButton,
            ),
          ),
        if (_standalone) SliverToBoxAdapter(child: _AccountHeader(accountId: widget.accountId!)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _search,
              onChanged: (String v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: appInputDecoration(
                context,
                hint: 'ابحث بالملاحظة أو التصنيف أو المبلغ…',
                icon: Icons.search_rounded,
                suffix: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'مسح البحث',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 58,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              children: <Widget>[
                SelectChip(
                  label: 'الكل',
                  selected: _type == null,
                  onTap: () => setState(() => _type = null),
                ),
                for (final TxType t in TxType.values) ...<Widget>[
                  const SizedBox(width: 8),
                  SelectChip(
                    label: t.pluralLabel,
                    icon: t.icon,
                    color: t.color,
                    selected: _type == t,
                    onTap: () => setState(() => _type = _type == t ? null : t),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (q.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: period == null
                        ? Container(
                            height: 52,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: palette.card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: palette.cardBorder),
                            ),
                            child: Text(
                              'كل الفترات',
                              style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary),
                            ),
                          )
                        : PeriodNavigator(
                            label: AppDates.periodLabel(period, startDay),
                            onPrevious: () => setState(
                              () => _period = AppDates.shiftPeriod(period, -1, startDay),
                            ),
                            onNext: () => setState(
                              () => _period = AppDates.shiftPeriod(period, 1, startDay),
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  SelectChip(
                    label: period == null ? 'هذا الشهر' : 'الكل',
                    icon: period == null ? Icons.today_rounded : Icons.all_inclusive_rounded,
                    onTap: () => setState(() => _period = period == null ? store.currentMonth : null),
                  ),
                ],
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                'نتائج البحث في كل الفترات: ${list.length}',
                style: TextStyle(color: palette.textMuted, fontSize: 13),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: <Widget>[
                Expanded(child: _SummaryBox(label: 'الدخل', value: income, color: AppColors.income)),
                const SizedBox(width: 8),
                Expanded(child: _SummaryBox(label: 'المصروف', value: expense, color: AppColors.expense)),
                const SizedBox(width: 8),
                Expanded(
                  child: _SummaryBox(
                    label: 'الصافي',
                    value: income - expense,
                    color: income - expense >= 0 ? AppColors.lapisLight : AppColors.expense,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (groups.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: q.isEmpty ? Icons.inbox_rounded : Icons.search_off_rounded,
              title: q.isEmpty ? 'لا توجد عمليات في هذه الفترة' : 'لا توجد نتائج',
              message: q.isEmpty
                  ? 'جرّب فترة أخرى أو غيّر الفلاتر، أو سجّل عملية جديدة.'
                  : 'جرّب كلمة أخرى أو ابحث بالمبلغ.',
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int i) => _DayGroupView(group: groups[i]),
              childCount: groups.length,
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );

    if (_standalone) {
      final Account? account = store.accountById(widget.accountId);
      return Scaffold(
        appBar: buildAppBar(
          context,
          account?.name ?? 'الحساب',
          actions: <Widget>[
            Padding(padding: const EdgeInsetsDirectional.only(end: 12), child: filterButton),
          ],
        ),
        body: content,
      );
    }
    return SafeArea(bottom: false, child: content);
  }
}

class _AccountHeader extends StatelessWidget {
  const _AccountHeader({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final Account? account = store.accountById(accountId);
    if (account == null) return const SizedBox.shrink();
    final double balance = store.balanceOf(accountId);
    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: <Widget>[
          CategoryAvatar(icon: account.icon, color: account.color, size: 52, filled: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('الرصيد الحالي', style: TextStyle(color: palette.textMuted, fontSize: 13)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    Fmt.money(balance, store.currency),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: balance < 0 ? palette.expenseText : palette.textPrimary,
                    ),
                  ),
                ),
                Text(
                  'الرصيد الافتتاحي: ${Fmt.money(account.initialBalance, store.currency)}',
                  style: TextStyle(color: palette.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryBox extends StatelessWidget {
  const _SummaryBox({required this.label, required this.value, required this.color});

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final String currency = context.wallet.currency;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 12, color: palette.textMuted)),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              Fmt.money(value, currency),
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: palette.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayGroupView extends StatelessWidget {
  const _DayGroupView({required this.group});

  final _DayGroup group;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final String currency = context.wallet.currency;
    final String relative = AppDates.relativeDay(group.day);
    final bool isNamedDay = relative == 'اليوم' || relative == 'أمس';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: relative,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: palette.textPrimary),
                      children: <InlineSpan>[
                        if (isNamedDay)
                          TextSpan(
                            text: '  ${AppDates.dayMonth(group.day)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w400,
                              fontSize: 12.5,
                              color: palette.textMuted,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (group.income > 0)
                  Text(
                    Fmt.signedMoney(group.income, currency, positive: true),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: palette.incomeText,
                    ),
                  ),
                if (group.income > 0 && group.expense > 0) const SizedBox(width: 10),
                if (group.expense > 0)
                  Text(
                    Fmt.signedMoney(group.expense, currency, positive: false),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: palette.expenseText,
                    ),
                  ),
              ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: palette.cardBorder),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: <Widget>[
                    for (int i = 0; i < group.items.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, indent: 72, color: palette.divider),
                      _SwipeToDelete(tx: group.items[i]),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipeToDelete extends StatelessWidget {
  const _SwipeToDelete({required this.tx});

  final WalletTransaction tx;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey<String>('tx-${tx.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppColors.expense,
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.delete_outline_rounded, color: Colors.white),
            SizedBox(width: 6),
            Text('حذف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
      onDismissed: (DismissDirection direction) => deleteWithUndo(context, tx),
      child: TransactionTile(
        tx: tx,
        onTap: () => openTransactionEditor(context, existing: tx),
        onLongPress: () => showTransactionActions(context, tx),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/stats_screen.dart
// -----------------------------------------------------------------------------

/// الإحصائيات: توزيع حسب التصنيف، الإنفاق اليومي، مقارنة بالفترة السابقة، وأكبر العمليات.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  PeriodKind _kind = PeriodKind.month;
  int _offset = 0;
  TxType _type = TxType.expense;
  int? _slice;
  int? _bar;

  void _resetSelection() {
    _slice = null;
    _bar = null;
  }

  String _kindLabel(PeriodKind k) => switch (k) {
        PeriodKind.week => 'أسبوع',
        PeriodKind.month => 'شهر',
        PeriodKind.year => 'سنة',
      };

  List<String> _labelsFor(Period p, int count) {
    if (p.kind == PeriodKind.year) {
      return <String>[for (int i = 1; i <= count; i++) '$i'];
    }
    final List<String> labels = <String>[];
    for (int i = 0; i < count; i++) {
      final DateTime d = DateTime(p.start.year, p.start.month, p.start.day + i);
      if (p.kind == PeriodKind.week) {
        labels.add(AppDates.weekdayInitials[d.weekday - 1]);
      } else {
        labels.add((i == 0 || d.day % 5 == 0) ? '${d.day}' : '');
      }
    }
    return labels;
  }

  String _barLabel(Period p, int index) {
    if (p.kind == PeriodKind.year) return AppDates.months[index];
    final DateTime d = DateTime(p.start.year, p.start.month, p.start.day + index);
    return '${AppDates.weekday(d)} ${AppDates.dayMonth(d)}';
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final String currency = store.currency;
    final int startDay = store.settings.monthStartDay;
    final DateTime now = DateTime.now();

    final Period base = AppDates.periodOf(_kind, now, startDay);
    final Period period = _offset == 0 ? base : AppDates.shiftPeriod(base, _offset, startDay);
    final Period previous = AppDates.shiftPeriod(period, -1, startDay);

    final Map<String, double> totals = store.categoryTotals(period, _type);
    final List<MapEntry<String, double>> entries = totals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));
    final double total = entries.fold<double>(0.0, (double s, MapEntry<String, double> e) => s + e.value);
    final double previousTotal = store.totalOf(previous, _type);
    final int count = store.countOf(period, _type);
    final List<double> series = store.seriesFor(period, _type);
    final List<String> labels = _labelsFor(period, series.length);

    // المتوسط: يومي للأسبوع/الشهر، وشهري للسنة.
    final bool yearly = period.kind == PeriodKind.year;
    int elapsed;
    if (period.contains(now)) {
      elapsed = yearly ? now.month : AppDates.daysBetween(period.start, now) + 1;
    } else if (now.isBefore(period.start)) {
      elapsed = 0;
    } else {
      elapsed = yearly ? 12 : period.dayCount;
    }
    final double average = elapsed > 0 ? total / elapsed : 0.0;

    final Color accent = _type.color;
    final List<WalletTransaction> top = store.topTransactions(period, _type, limit: 5);
    final int? slice = (_slice != null && _slice! < entries.length) ? _slice : null;
    final int? bar = (_bar != null && _bar! < series.length) ? _bar : null;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: <Widget>[
          const PageTitle(title: 'الإحصائيات', subtitle: 'افهم أين تذهب أموالك'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SegmentedTabs<PeriodKind>(
              values: PeriodKind.values,
              selected: _kind,
              labelOf: _kindLabel,
              onChanged: (PeriodKind k) => setState(() {
                _kind = k;
                _offset = 0;
                _resetSelection();
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: PeriodNavigator(
              label: AppDates.periodLabel(period, startDay),
              subtitle: _offset == 0 ? 'الفترة الحالية' : null,
              onPrevious: () => setState(() {
                _offset--;
                _resetSelection();
              }),
              onNext: () => setState(() {
                _offset++;
                _resetSelection();
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SegmentedTabs<TxType>(
              values: const <TxType>[TxType.expense, TxType.income],
              selected: _type,
              labelOf: (TxType t) => t.pluralLabel,
              colorOf: (TxType t) => t.color,
              iconOf: (TxType t) => t.icon,
              onChanged: (TxType t) => setState(() {
                _type = t;
                _resetSelection();
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _StatTile(
                    label: 'الإجمالي',
                    value: Fmt.money(total, currency),
                    icon: _type.icon,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    label: yearly ? 'متوسط شهري' : 'متوسط يومي',
                    value: Fmt.money(average, currency),
                    icon: Icons.equalizer_rounded,
                    color: AppColors.lapisLight,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    label: 'عدد العمليات',
                    value: '$count',
                    icon: Icons.receipt_long_rounded,
                    color: AppColors.gold,
                  ),
                ),
              ],
            ),
          ),
          _Insight(
            type: _type,
            total: total,
            previousTotal: previousTotal,
            topCategory: entries.isEmpty ? null : store.categoryById(entries.first.key),
            topShare: entries.isEmpty || total <= 0 ? 0.0 : entries.first.value / total,
          ),
          const SectionHeader(title: 'التوزيع حسب التصنيف'),
          if (entries.isEmpty)
            AppCard(
              child: EmptyState(
                icon: Icons.pie_chart_outline_rounded,
                title: 'لا توجد ${_type.pluralLabel} في هذه الفترة',
                message: 'عند تسجيل العمليات ستظهر هنا نسبة كل تصنيف.',
              ),
            )
          else
            AppCard(
              child: Column(
                children: <Widget>[
                  DonutChart(
                    slices: <DonutSlice>[
                      for (final MapEntry<String, double> e in entries)
                        DonutSlice(
                          value: e.value,
                          color: store.categoryById(e.key)?.color ?? palette.textMuted,
                        ),
                    ],
                    selectedIndex: slice,
                    onSelect: (int? i) => setState(() => _slice = i == _slice ? null : i),
                    center: _DonutCenter(
                      title: slice == null
                          ? 'الإجمالي'
                          : (store.categoryById(entries[slice].key)?.name ?? 'غير مصنّف'),
                      value: Fmt.money(slice == null ? total : entries[slice].value, currency),
                      share: slice == null || total <= 0 ? null : entries[slice].value / total,
                    ),
                  ),
                  const SizedBox(height: 18),
                  for (int i = 0; i < entries.length; i++)
                    _LegendRow(
                      category: store.categoryById(entries[i].key),
                      value: entries[i].value,
                      share: total <= 0 ? 0.0 : entries[i].value / total,
                      currency: currency,
                      selected: slice == i,
                      onTap: () => setState(() => _slice = _slice == i ? null : i),
                    ),
                ],
              ),
            ),
          SectionHeader(
            title: yearly
                ? (_type == TxType.expense ? 'الإنفاق الشهري' : 'الدخل الشهري')
                : (_type == TxType.expense ? 'الإنفاق اليومي' : 'الدخل اليومي'),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  bar == null
                      ? 'اضغط على أي عمود لعرض تفاصيله'
                      : '${_barLabel(period, bar)}: ${Fmt.money(series[bar], currency)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: bar == null ? FontWeight.w500 : FontWeight.w700,
                    color: bar == null ? palette.textMuted : accent,
                  ),
                ),
                const SizedBox(height: 10),
                BarChart(
                  values: series,
                  labels: labels,
                  color: accent,
                  average: average > 0 ? average : null,
                  selectedIndex: bar,
                  onSelect: (int? i) => setState(() => _bar = i),
                  formatValue: (double v) => Fmt.compact(v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Container(width: 16, height: 2, color: fade(accent, 0.6)),
                    const SizedBox(width: 6),
                    Text(
                      'الخط المتقطع = ${yearly ? 'المتوسط الشهري' : 'المتوسط اليومي'}',
                      style: TextStyle(fontSize: 11.5, color: palette.textMuted),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (top.isNotEmpty) ...<Widget>[
            SectionHeader(title: _type == TxType.expense ? 'أكبر المصروفات' : 'أكبر مصادر الدخل'),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: <Widget>[
                  for (int i = 0; i < top.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, indent: 72, color: palette.divider),
                    TransactionTile(
                      tx: top[i],
                      showDate: true,
                      onTap: () => openTransactionEditor(context, existing: top[i]),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: fade(color, context.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(height: 10),
          Text(label, style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Insight extends StatelessWidget {
  const _Insight({
    required this.type,
    required this.total,
    required this.previousTotal,
    required this.topCategory,
    required this.topShare,
  });

  final TxType type;
  final double total;
  final double previousTotal;
  final TxCategory? topCategory;
  final double topShare;

  @override
  Widget build(BuildContext context) {
    if (total <= 0 && previousTotal <= 0) return const SizedBox.shrink();
    final bool isExpense = type == TxType.expense;
    final List<Widget> lines = <Widget>[];

    if (previousTotal > 0) {
      final double change = (total - previousTotal) / previousTotal;
      final bool up = change > 0;
      final bool good = isExpense ? !up : up;
      final String pct = Fmt.percent(change.abs());
      final String text = isExpense
          ? (up
              ? 'إنفاقك أعلى بنسبة $pct مقارنة بالفترة السابقة'
              : 'أحسنت! إنفاقك أقل بنسبة $pct من الفترة السابقة')
          : (up
              ? 'دخلك أعلى بنسبة $pct مقارنة بالفترة السابقة'
              : 'دخلك أقل بنسبة $pct من الفترة السابقة');
      lines.add(_InsightLine(
        icon: up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
        color: good ? AppColors.income : AppColors.expense,
        text: text,
      ));
    }

    final TxCategory? category = topCategory;
    if (category != null && total > 0) {
      lines.add(_InsightLine(
        icon: Icons.insights_rounded,
        color: category.color,
        text: isExpense
            ? 'أكثر بند إنفاقاً: «${category.name}» بنسبة ${Fmt.percent(topShare)}'
            : 'أكبر مصدر دخل: «${category.name}» بنسبة ${Fmt.percent(topShare)}',
      ));
    }
    if (lines.isEmpty) return const SizedBox.shrink();

    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Column(children: lines),
    );
  }
}

class _InsightLine extends StatelessWidget {
  const _InsightLine({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: fade(color, 0.14), shape: BoxShape.circle),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.5, height: 1.5, color: context.palette.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutCenter extends StatelessWidget {
  const _DonutCenter({required this.title, required this.value, this.share});

  final String title;
  final String value;
  final double? share;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final double? s = share;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: palette.textMuted),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: palette.textPrimary),
          ),
        ),
        if (s != null)
          Text(
            Fmt.percent(s),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.colors.primary),
          ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.category,
    required this.value,
    required this.share,
    required this.currency,
    required this.selected,
    required this.onTap,
  });

  final TxCategory? category;
  final double value;
  final double share;
  final String currency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final TxCategory? c = category;
    final Color color = c?.color ?? palette.textMuted;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? fade(color, context.isDark ? 0.18 : 0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: <Widget>[
            CategoryAvatar(icon: c?.icon ?? Icons.help_outline_rounded, color: color, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          c?.name ?? 'غير مصنّف',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary),
                        ),
                      ),
                      Text(
                        Fmt.money(value, currency),
                        style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(child: ProgressBar(value: share, color: color, height: 6)),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 38,
                        child: Text(
                          Fmt.percent(share),
                          textAlign: TextAlign.end,
                          style: TextStyle(fontSize: 12, color: palette.textMuted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/settings_screen.dart
// -----------------------------------------------------------------------------

/// صفحة "المزيد": إدارة البيانات والتفضيلات والنسخ الاحتياطي.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const List<SheetOption<String>> _currencies = <SheetOption<String>>[
    SheetOption<String>(value: 'ج.م', label: 'الجنيه المصري', subtitle: 'ج.م'),
    SheetOption<String>(value: 'جنيه', label: 'الجنيه المصري (جنيه)', subtitle: 'جنيه'),
    SheetOption<String>(value: 'EGP', label: 'Egyptian Pound', subtitle: 'EGP'),
    SheetOption<String>(value: 'ر.س', label: 'الريال السعودي', subtitle: 'ر.س'),
    SheetOption<String>(value: 'د.إ', label: 'الدرهم الإماراتي', subtitle: 'د.إ'),
    SheetOption<String>(value: 'د.ك', label: 'الدينار الكويتي', subtitle: 'د.ك'),
    SheetOption<String>(value: 'ر.ق', label: 'الريال القطري', subtitle: 'ر.ق'),
    SheetOption<String>(value: '\$', label: 'الدولار الأمريكي', subtitle: '\$'),
    SheetOption<String>(value: '€', label: 'اليورو', subtitle: '€'),
  ];

  String _themeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.system => 'حسب النظام',
        ThemeMode.light => 'فاتح',
        ThemeMode.dark => 'داكن',
      };

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext context) => page));
  }

  Future<void> _pickTheme(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ThemeMode? mode = await showOptionsSheet<ThemeMode>(
      context,
      title: 'المظهر',
      selected: store.settings.themeMode,
      options: const <SheetOption<ThemeMode>>[
        SheetOption<ThemeMode>(value: ThemeMode.system, label: 'حسب النظام', icon: Icons.brightness_auto_rounded),
        SheetOption<ThemeMode>(value: ThemeMode.light, label: 'فاتح', icon: Icons.light_mode_rounded),
        SheetOption<ThemeMode>(value: ThemeMode.dark, label: 'داكن', icon: Icons.dark_mode_rounded),
      ],
    );
    if (mode != null) store.setThemeMode(mode);
  }

  Future<void> _pickCurrency(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final String? currency = await showOptionsSheet<String>(
      context,
      title: 'العملة',
      selected: store.currency,
      options: _currencies,
    );
    if (currency != null) store.setCurrency(currency);
  }

  Future<void> _pickStartDay(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final int? day = await showOptionsSheet<int>(
      context,
      title: 'بداية الشهر المالي',
      selected: store.settings.monthStartDay,
      options: <SheetOption<int>>[
        for (int d = 1; d <= 28; d++)
          SheetOption<int>(
            value: d,
            label: d == 1 ? 'يوم 1 (بداية الشهر)' : 'يوم $d من كل شهر',
          ),
      ],
    );
    if (day != null) store.setMonthStartDay(day);
  }

  Future<void> _export(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final Map<String, dynamic> backup = store.toJson()..['workspace'] = context.workspace.toBackup();
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(backup)));
    messenger.showSnackBar(const SnackBar(persist: false, 
      content: Text('تم نسخ نسخة احتياطية كاملة إلى الحافظة. احفظها في ملاحظاتك أو أرسلها لنفسك.'),
      duration: Duration(seconds: 5),
    ));
  }

  Future<void> _exportCsv(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: store.exportCsv()));
    messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, 
      content: Text('تم نسخ العمليات بصيغة CSV. الصقها في Excel أو Google Sheets.'),
    ));
  }

  Future<void> _import(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String text = data?.text?.trim() ?? '';
    if (!context.mounted) return;
    if (text.isEmpty) {
      messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, 
        content: Text('الحافظة فارغة. انسخ نص النسخة الاحتياطية أولاً ثم أعد المحاولة.'),
      ));
      return;
    }
    final bool ok = await confirmDialog(
      context,
      title: 'استعادة نسخة احتياطية',
      message: 'سيتم استبدال كل بياناتك الحالية بالنسخة الموجودة في الحافظة. هل تريد المتابعة؟',
      confirmLabel: 'استعادة',
      destructive: true,
    );
    if (!ok) return;
    final bool success = store.importJson(text);
    if (success && context.mounted) {
      try {
        final Object? decoded = jsonDecode(text);
        if (decoded is Map) context.workspace.restoreBackup(decoded['workspace']);
      } catch (_) {}
    }
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
      content: Text(
        success ? 'تمت استعادة البيانات بنجاح' : 'النص الموجود في الحافظة ليس نسخة احتياطية صالحة',
      ),
    ));
  }

  Future<void> _demo(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    if (store.hasTransactions) {
      final bool ok = await confirmDialog(
        context,
        title: 'تحميل بيانات تجريبية',
        message: 'سيتم استبدال بياناتك الحالية ببيانات تجريبية. يُنصح بأخذ نسخة احتياطية أولاً.',
        confirmLabel: 'تحميل',
        destructive: true,
      );
      if (!ok) return;
    }
    store.loadDemoData();
    messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, content: Text('تم تحميل بيانات تجريبية لآخر شهرين')));
  }

  Future<void> _reset(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool ok = await confirmDialog(
      context,
      title: 'مسح كل البيانات',
      message: 'سيتم حذف كل العمليات والحسابات والتصنيفات المخصّصة نهائياً. لا يمكن التراجع عن هذه الخطوة.',
      confirmLabel: 'مسح نهائي',
      destructive: true,
    );
    if (!ok) return;
    store.resetAll();
    messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, content: Text('تم مسح كل البيانات')));
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppSettings s = store.settings;
    final AppPalette palette = context.palette;
    // البرنامج (كمبيوتر وهاتف) أصبح للشركات والملاحظات فقط، فتُخفى إعدادات المحفظة الشخصية.
    const bool desk = true;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: <Widget>[
          const PageTitle(title: 'الإعدادات', subtitle: 'التفضيلات والأمان والنسخ الاحتياطي'),
          if (!desk)
            _SettingsGroup(
              title: 'مساحة العمل',
              children: <Widget>[
                _SettingsTile(
                  icon: Icons.lightbulb_rounded,
                  color: AppSwatches.at(8),
                  title: 'الملاحظات',
                  subtitle: 'دوّن أفكارك وقوائمك كما في Google Keep',
                  onTap: () => _push(context, const MobileSectionPage(child: NotesPage())),
                ),
                _SettingsTile(
                  icon: Icons.task_alt_rounded,
                  color: AppSwatches.at(14),
                  title: 'المهام',
                  subtitle: 'قوائم مهام بمواعيد ومهام فرعية',
                  onTap: () => _push(context, const MobileSectionPage(child: TasksPage())),
                ),
                _SettingsTile(
                  icon: Icons.business_center_rounded,
                  color: AppSwatches.at(13),
                  title: 'الشركات',
                  subtitle: 'إيرادات ومصروفات كل شركة ببنودها',
                  onTap: () => _push(context, const MobileSectionPage(child: CompaniesPage())),
                ),
              ],
            ),
          if (!desk)
          _SettingsGroup(
            title: 'إدارة البيانات',
            children: <Widget>[
              _SettingsTile(
                icon: Icons.account_balance_wallet_rounded,
                color: AppSwatches.at(14),
                title: 'الحسابات والمحافظ',
                subtitle: '${store.accounts.length} حسابات • كاش، بنك، محفظة إلكترونية',
                onTap: () => _push(context, const AccountsScreen()),
              ),
              _SettingsTile(
                icon: Icons.category_rounded,
                color: AppSwatches.at(3),
                title: 'التصنيفات',
                subtitle: 'أضف تصنيفاتك وكلمات التعرّف التلقائي',
                onTap: () => _push(context, const CategoriesScreen()),
              ),
              _SettingsTile(
                icon: Icons.bolt_rounded,
                color: AppSwatches.at(8),
                title: 'الاختصارات السريعة',
                subtitle: '${store.templates.length} اختصارات للتسجيل بلمسة واحدة',
                onTap: () => _push(context, const TemplatesScreen()),
              ),
              _SettingsTile(
                icon: Icons.autorenew_rounded,
                color: AppSwatches.at(4),
                title: 'العمليات المتكررة',
                subtitle: 'الإيجار والاشتراكات والمرتب تلقائياً',
                onTap: () => _push(context, const RecurringScreen()),
              ),
              _SettingsTile(
                icon: Icons.savings_rounded,
                color: AppSwatches.at(10),
                title: 'الميزانيات',
                subtitle: s.hasBudget ? 'الميزانية الشهرية مفعّلة' : 'حدّد حداً شهرياً لإنفاقك',
                onTap: () => _push(context, const BudgetsScreen()),
              ),
            ],
          ),
          _SettingsGroup(
            title: 'التفضيلات',
            children: <Widget>[
              _SettingsTile(
                icon: Icons.palette_rounded,
                color: AppSwatches.at(7),
                title: 'المظهر',
                value: _themeLabel(s.themeMode),
                onTap: () => _pickTheme(context),
              ),
              _SettingsTile(
                icon: Icons.translate_rounded,
                color: AppSwatches.at(15),
                title: 'اللغة',
                value: isEnglish ? 'English' : 'العربية',
                onTap: () => appLanguage.setEnglish(!isEnglish),
              ),
              _SettingsTile(
                icon: Icons.monetization_on_rounded,
                color: AppSwatches.at(13),
                title: 'العملة',
                value: s.currency,
                onTap: () => _pickCurrency(context),
              ),
              if (!desk)
              _SettingsTile(
                icon: Icons.date_range_rounded,
                color: AppSwatches.at(2),
                title: 'بداية الشهر المالي',
                subtitle: 'مفيد إذا كان راتبك يُصرف في يوم محدد',
                value: 'يوم ${s.monthStartDay}',
                onTap: () => _pickStartDay(context),
              ),
              _SettingsTile(
                icon: Icons.visibility_off_rounded,
                color: AppSwatches.at(11),
                title: 'إخفاء الأرصدة',
                subtitle: desk ? 'إخفاء المبالغ في الشركات' : 'إخفاء المبالغ في الشاشة الرئيسية',
                trailing: Switch(
                  value: s.hideAmounts,
                  onChanged: (_) => store.toggleHideAmounts(),
                ),
                onTap: store.toggleHideAmounts,
              ),
            ],
          ),
          const SyncSettingsGroup(),
          const LockSettingsGroup(),
          const BackgroundSettingsGroup(),
          _SettingsGroup(
            title: 'النسخ الاحتياطي والبيانات',
            children: <Widget>[
              _SettingsTile(
                icon: Icons.backup_rounded,
                color: AppSwatches.at(14),
                title: 'أخذ نسخة احتياطية',
                subtitle: 'نسخ كل البيانات إلى الحافظة',
                onTap: () => _export(context),
              ),
              _SettingsTile(
                icon: Icons.restore_rounded,
                color: AppSwatches.at(12),
                title: 'استعادة نسخة احتياطية',
                subtitle: 'لصق نسخة محفوظة من الحافظة',
                onTap: () => _import(context),
              ),
              if (!desk)
              _SettingsTile(
                icon: Icons.table_chart_rounded,
                color: AppSwatches.at(13),
                title: 'تصدير العمليات (CSV)',
                subtitle: 'لفتحها في Excel أو Google Sheets',
                onTap: () => _exportCsv(context),
              ),
              if (!desk)
              _SettingsTile(
                icon: Icons.science_rounded,
                color: AppSwatches.at(3),
                title: 'تحميل بيانات تجريبية',
                subtitle: 'لاستعراض مزايا التطبيق',
                onTap: () => _demo(context),
              ),
              if (!desk)
              _SettingsTile(
                icon: Icons.delete_forever_rounded,
                color: AppColors.expense,
                title: 'مسح كل البيانات',
                destructive: true,
                onTap: () => _reset(context),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: <Widget>[
                const Icon(Icons.account_balance_wallet_rounded, color: AppColors.gold),
                const SizedBox(height: 6),
                Text(
                  'Private',
                  style: TextStyle(color: palette.textMuted, fontSize: 12.5),
                ),
                Text(
                  'بياناتك محفوظة على جهازك فقط',
                  style: TextStyle(color: palette.textMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, bottom: 8),
            child: Text(
              title,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.textMuted),
            ),
          ),
          AppCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (int i = 0; i < children.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, indent: 64, color: palette.divider),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: fade(color, context.isDark ? 0.22 : 0.13),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: destructive ? palette.expenseText : palette.textPrimary,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: palette.textMuted, height: 1.4),
                    ),
                ],
              ),
            ),
            if (value != null) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                value!,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.textSecondary),
              ),
            ],
            if (trailing != null)
              trailing!
            else if (onTap != null)
              Icon(Icons.chevron_right_rounded, color: palette.textMuted),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/accounts_screen.dart
// -----------------------------------------------------------------------------

/// إدارة الحسابات والمحافظ.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final String currency = store.currency;
    return Scaffold(
      appBar: buildAppBar(context, 'الحسابات والمحافظ'),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.lapis,
        foregroundColor: Colors.white,
        onPressed: () => showAccountEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('حساب جديد', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 100),
        children: <Widget>[
          AppCard(
            color: AppColors.lapis,
            child: Row(
              children: <Widget>[
                const Icon(Icons.account_balance_rounded, color: AppColors.goldSoft, size: 30),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'إجمالي الأرصدة',
                        style: TextStyle(color: fade(Colors.white, 0.75), fontSize: 13),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          store.hideAmounts ? '••••••' : Fmt.money(store.totalBalance, currency),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final Account a in store.accounts)
            AppCard(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => TransactionsScreen(accountId: a.id),
                ),
              ),
              onLongPress: () => showAccountEditor(context, account: a),
              child: Row(
                children: <Widget>[
                  CategoryAvatar(icon: a.icon, color: a.color, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                a.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15.5,
                                  color: palette.textPrimary,
                                ),
                              ),
                            ),
                            if (store.defaultAccountId == a.id) ...<Widget>[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: fade(AppColors.gold, 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  'افتراضي',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFB7791F),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          '${store.usageOfAccount(a.id)} عملية',
                          style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    store.hideAmounts ? '••••' : Fmt.money(store.balanceOf(a.id), currency),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: store.balanceOf(a.id) < 0 ? palette.expenseText : palette.textPrimary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'تعديل',
                    onPressed: () => showAccountEditor(context, account: a),
                    icon: Icon(Icons.edit_rounded, size: 20, color: palette.textMuted),
                  ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: InfoBanner(
              text: 'اضغط على الحساب لعرض عملياته، وعلى أيقونة القلم لتعديله. '
                  'لنقل مبلغ بين حساباتك (مثل السحب من البنك) استخدم «تحويل» عند التسجيل.',
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/categories_screen.dart
// -----------------------------------------------------------------------------

/// إدارة تصنيفات المصروفات والدخل.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  TxType _type = TxType.expense;

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final List<TxCategory> categories = store.categoriesOf(_type);
    return Scaffold(
      appBar: buildAppBar(context, 'التصنيفات'),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.lapis,
        foregroundColor: Colors.white,
        onPressed: () => showCategoryEditor(context, type: _type),
        icon: const Icon(Icons.add_rounded),
        label: const Text('تصنيف جديد', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedTabs<TxType>(
              values: const <TxType>[TxType.expense, TxType.income],
              selected: _type,
              labelOf: (TxType t) => t.pluralLabel,
              colorOf: (TxType t) => t.color,
              iconOf: (TxType t) => t.icon,
              onChanged: (TxType t) => setState(() => _type = t),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(top: 4, bottom: 100),
              itemCount: categories.length,
              itemBuilder: (BuildContext context, int i) {
                final TxCategory c = categories[i];
                final int usage = store.usageOfCategory(c.id);
                final double? budget = c.budget;
                final List<String> details = <String>[
                  '$usage عملية',
                  if (budget != null && budget > 0) 'ميزانية ${Fmt.money(budget, store.currency)}',
                  if (c.keywords.isNotEmpty) '${c.keywords.length} كلمة تعرّف',
                ];
                return AppCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => showCategoryEditor(context, category: c),
                  child: Row(
                    children: <Widget>[
                      CategoryAvatar(icon: c.icon, color: c.color, size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              c.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: palette.textPrimary,
                              ),
                            ),
                            Text(
                              details.join(' • '),
                              style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (c.isSystem)
                        Icon(Icons.lock_outline_rounded, size: 18, color: palette.textMuted)
                      else
                        Icon(Icons.chevron_right_rounded, color: palette.textMuted),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/templates_screen.dart
// -----------------------------------------------------------------------------

/// إدارة الاختصارات السريعة.
class TemplatesScreen extends StatelessWidget {
  const TemplatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final List<QuickTemplate> templates = store.templates;
    return Scaffold(
      appBar: buildAppBar(context, 'الاختصارات السريعة'),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.lapis,
        foregroundColor: Colors.white,
        onPressed: () => showTemplateEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('اختصار جديد', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 100),
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: InfoBanner(
              icon: Icons.bolt_rounded,
              color: AppColors.gold,
              text: 'الاختصارات تسجّل مصروفاتك المتكررة بلمسة واحدة من الشاشة الرئيسية. '
                  'اضغط مطولاً على أي اختصار هناك لتعديله.',
            ),
          ),
          if (templates.isEmpty)
            const EmptyState(
              icon: Icons.bolt_rounded,
              title: 'لا توجد اختصارات',
              message: 'أضف اختصاراً لأي مصروف يتكرر كثيراً مثل القهوة أو المواصلات.',
            ),
          for (final QuickTemplate t in templates)
            Builder(
              builder: (BuildContext context) {
                final TxCategory? category = store.categoryById(t.categoryId);
                final String accountName = store.accountById(t.accountId)?.name ?? '';
                return AppCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => showTemplateEditor(context, template: t),
                  child: Row(
                    children: <Widget>[
                      CategoryAvatar(
                        icon: category?.icon ?? Icons.bolt_rounded,
                        color: category?.color ?? AppColors.gold,
                        size: 46,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              t.title,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: palette.textPrimary,
                              ),
                            ),
                            Text(
                              '${category?.name ?? 'غير مصنّف'} • $accountName',
                              style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        Fmt.money(t.amount, store.currency),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: t.type == TxType.income ? palette.incomeText : palette.textPrimary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'تسجيل الآن',
                        onPressed: () => useTemplateWithFeedback(context, t),
                        icon: Icon(Icons.play_circle_fill_rounded, color: context.colors.primary),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/recurring_screen.dart
// -----------------------------------------------------------------------------

/// العمليات المتكررة (إيجار، اشتراكات، مرتب...).
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key});

  Future<void> _options(BuildContext context, RecurringRule rule) async {
    final WalletStore store = context.walletRead;
    final String? action = await showOptionsSheet<String>(
      context,
      title: 'خيارات العملية المتكررة',
      options: <SheetOption<String>>[
        SheetOption<String>(
          value: 'toggle',
          label: rule.active ? 'إيقاف مؤقت' : 'استئناف',
          icon: rule.active ? Icons.pause_rounded : Icons.play_arrow_rounded,
        ),
        const SheetOption<String>(
          value: 'delete',
          label: 'حذف التكرار',
          subtitle: 'العمليات المسجّلة سابقاً لن تُحذف',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
    );
    if (action == 'toggle') store.setRecurringActive(rule.id, !rule.active);
    if (action == 'delete') store.deleteRecurring(rule.id);
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final List<RecurringRule> rules = List<RecurringRule>.of(store.recurring)
      ..sort((RecurringRule a, RecurringRule b) => a.nextDate.compareTo(b.nextDate));

    return Scaffold(
      appBar: buildAppBar(context, 'العمليات المتكررة'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          const InfoBanner(
            icon: Icons.autorenew_rounded,
            text: 'تُسجَّل العمليات المتكررة تلقائياً في موعدها عند فتح التطبيق. '
                'لإضافة عملية متكررة اختر «التكرار التلقائي» أثناء تسجيل أي عملية.',
          ),
          const SizedBox(height: 14),
          if (rules.isEmpty)
            const EmptyState(
              icon: Icons.autorenew_rounded,
              title: 'لا توجد عمليات متكررة',
              message: 'أضف الإيجار أو اشتراك الإنترنت أو المرتب ليُسجَّل تلقائياً كل شهر.',
            ),
          for (final RecurringRule r in rules)
            Builder(
              builder: (BuildContext context) {
                final bool transfer = r.type == TxType.transfer;
                final TxCategory? category = transfer ? null : store.categoryById(r.categoryId);
                final String title = r.note.isNotEmpty
                    ? r.note
                    : (transfer ? 'تحويل بين الحسابات' : (category?.name ?? 'عملية متكررة'));
                return AppCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => _options(context, r),
                  child: Opacity(
                    opacity: r.active ? 1.0 : 0.55,
                    child: Row(
                      children: <Widget>[
                        CategoryAvatar(
                          icon: transfer ? Icons.swap_horiz_rounded : (category?.icon ?? Icons.autorenew_rounded),
                          color: transfer ? AppColors.transfer : (category?.color ?? palette.textMuted),
                          size: 46,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary),
                              ),
                              Text(
                                r.active
                                    ? '${r.frequency.label} • القادمة: ${AppDates.relativeDay(r.nextDate)}'
                                    : '${r.frequency.label} • متوقفة مؤقتاً',
                                style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            Text(
                              Fmt.money(r.amount, store.currency),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: r.type == TxType.income ? palette.incomeText : palette.textPrimary,
                              ),
                            ),
                            Switch(
                              value: r.active,
                              onChanged: (bool v) => store.setRecurringActive(r.id, v),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            style: primaryButtonStyle(context.brand),
            onPressed: () => openTransactionEditor(context, initialRepeat: RepeatFrequency.monthly),
            icon: const Icon(Icons.add_rounded),
            label: const Text('عملية متكررة جديدة'),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/budgets_screen.dart
// -----------------------------------------------------------------------------

/// الميزانية الشهرية الإجمالية وميزانيات التصنيفات.
class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  Color _colorFor(double ratio) {
    if (ratio >= 1) return AppColors.expense;
    if (ratio >= 0.8) return AppColors.warning;
    return AppColors.income;
  }

  Color _textColorFor(double ratio, AppPalette palette) {
    if (ratio >= 1) return palette.expenseText;
    if (ratio >= 0.8) return palette.warningText;
    return palette.incomeText;
  }

  Future<void> _editMonthly(BuildContext context) async {
    final WalletStore store = context.walletRead;
    final double? value = await showBudgetDialog(
      context,
      title: 'الميزانية الشهرية',
      message: 'الحد الأقصى لإجمالي مصروفاتك في الشهر. اتركه فارغاً لإزالة الميزانية.',
      initial: store.settings.monthlyBudget,
      currency: store.currency,
    );
    if (value == null) return;
    store.setMonthlyBudget(value > 0 ? value : null);
  }

  Future<void> _editCategory(BuildContext context, TxCategory category) async {
    final WalletStore store = context.walletRead;
    final double? value = await showBudgetDialog(
      context,
      title: 'ميزانية «${category.name}»',
      message: 'سننبهك عند استهلاك 80% من هذه الميزانية وعند تجاوزها.',
      initial: category.budget,
      currency: store.currency,
    );
    if (value == null) return;
    store.setCategoryBudget(category.id, value > 0 ? value : null);
  }

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.wallet;
    final AppPalette palette = context.palette;
    final String currency = store.currency;
    final Period period = store.currentMonth;
    final double spent = store.totalOf(period, TxType.expense);
    final double budget = store.settings.monthlyBudget ?? 0.0;
    final bool hasBudget = budget > 0;
    final int daysLeft = math.max(1, AppDates.daysBetween(DateTime.now(), period.end));

    return Scaffold(
      appBar: buildAppBar(context, 'الميزانيات'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: <Widget>[
          AppCard(
            onTap: () => _editMonthly(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'الميزانية الشهرية',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: palette.textPrimary),
                          ),
                          Text(
                            AppDates.periodLabel(period, store.settings.monthStartDay),
                            style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      style: outlineButtonStyle(context, height: 40),
                      onPressed: () => _editMonthly(context),
                      icon: Icon(hasBudget ? Icons.edit_rounded : Icons.add_rounded, size: 18),
                      label: Text(hasBudget ? 'تعديل' : 'تحديد'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (hasBudget) ...<Widget>[
                  ProgressBar(value: spent / budget, color: _colorFor(spent / budget), height: 12),
                  const SizedBox(height: 12),
                  Text(
                    'أنفقت ${Fmt.money(spent, currency)} من ${Fmt.money(budget, currency)}',
                    style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    budget - spent >= 0
                        ? 'المتبقي ${Fmt.money(budget - spent, currency)} • '
                            'يمكنك إنفاق ${Fmt.money((budget - spent) / daysLeft, currency)} يومياً '
                            'لمدة $daysLeft يوم'
                        : 'تجاوزت الميزانية بمقدار ${Fmt.money(spent - budget, currency)}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: budget - spent >= 0 ? palette.textMuted : palette.expenseText,
                    ),
                  ),
                ] else
                  Text(
                    'لم تحدد ميزانية بعد. حدّد مبلغاً شهرياً وسنحسب لك المتاح يومياً وننبهك قبل تجاوزه.',
                    style: TextStyle(fontSize: 13, height: 1.6, color: palette.textMuted),
                  ),
              ],
            ),
          ),
          const SectionHeader(title: 'ميزانيات التصنيفات'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'اضغط على أي تصنيف لتحديد حد شهري له.',
              style: TextStyle(fontSize: 13, color: palette.textMuted),
            ),
          ),
          for (final TxCategory c in store.categoriesOf(TxType.expense))
            Builder(
              builder: (BuildContext context) {
                final double used = store.spentInCategory(c.id, period);
                final double limit = c.budget ?? 0.0;
                final bool hasLimit = limit > 0;
                final double ratio = hasLimit ? used / limit : 0.0;
                return AppCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => _editCategory(context, c),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          CategoryAvatar(icon: c.icon, color: c.color, size: 40),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  c.name,
                                  style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary),
                                ),
                                Text(
                                  hasLimit
                                      ? '${Fmt.money(used, currency)} من ${Fmt.money(limit, currency)}'
                                      : 'أنفقت ${Fmt.money(used, currency)} • بدون حد',
                                  style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                                ),
                              ],
                            ),
                          ),
                          if (hasLimit)
                            Text(
                              Fmt.percent(ratio),
                              style: TextStyle(fontWeight: FontWeight.w700, color: _textColorFor(ratio, palette)),
                            )
                          else
                            Icon(Icons.add_circle_outline_rounded, color: context.colors.primary),
                        ],
                      ),
                      if (hasLimit) ...<Widget>[
                        const SizedBox(height: 10),
                        ProgressBar(value: ratio, color: _colorFor(ratio), height: 7),
                      ],
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// screens/home_shell.dart
// -----------------------------------------------------------------------------

/// الهيكل الرئيسي: شريط تنقل سفلي وزر إضافة عائم في المنتصف.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // تسجيل العمليات المتكررة التي حلّ موعدها أثناء غلق التطبيق.
      WalletScope.read(context).refreshRecurring();
    }
  }

  void _select(int index) {
    if (index == _index) return;
    HapticFeedback.selectionClick();
    setState(() => _index = index);
  }

  Future<void> _quickMenu() async {
    HapticFeedback.mediumImpact();
    final TxType? type = await showOptionsSheet<TxType>(
      context,
      title: 'ماذا تريد أن تسجّل؟',
      options: <SheetOption<TxType>>[
        const SheetOption<TxType>(
          value: TxType.expense,
          label: 'مصروف جديد',
          subtitle: 'شراء، فاتورة، مواصلات...',
          icon: Icons.north_east_rounded,
        ),
        const SheetOption<TxType>(
          value: TxType.income,
          label: 'دخل جديد',
          subtitle: 'مرتب، عمل حر، مكافأة...',
          icon: Icons.south_west_rounded,
        ),
        const SheetOption<TxType>(
          value: TxType.transfer,
          label: 'تحويل بين حساباتك',
          subtitle: 'سحب من البنك، شحن المحفظة...',
          icon: Icons.swap_horiz_rounded,
        ),
      ],
    );
    if (type == null || !mounted) return;
    await openTransactionEditor(context, initialType: type);
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = context.isDark;
    final AppPalette palette = context.palette;
    final List<Widget> pages = <Widget>[
      DashboardScreen(onSeeAll: () => _select(1)),
      const TransactionsScreen(),
      const StatsScreen(),
      const SettingsScreen(),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: palette.card,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        extendBody: true,
        body: IndexedStack(index: _index, children: pages),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: _AddButton(
          onTap: () {
            HapticFeedback.lightImpact();
            openTransactionEditor(context);
          },
          onLongPress: _quickMenu,
        ),
        bottomNavigationBar: BottomAppBar(
          shape: const CircularNotchedRectangle(),
          notchMargin: 8,
          height: 70,
          padding: EdgeInsets.zero,
          color: palette.card,
          surfaceTintColor: Colors.transparent,
          elevation: 10,
          child: Row(
            children: <Widget>[
              _NavItem(
                icon: Icons.home_rounded,
                label: 'الرئيسية',
                selected: _index == 0,
                onTap: () => _select(0),
              ),
              _NavItem(
                icon: Icons.receipt_long_rounded,
                label: 'العمليات',
                selected: _index == 1,
                onTap: () => _select(1),
              ),
              const SizedBox(width: 76),
              _NavItem(
                icon: Icons.pie_chart_rounded,
                label: 'الإحصائيات',
                selected: _index == 2,
                onTap: () => _select(2),
              ),
              _NavItem(
                icon: Icons.grid_view_rounded,
                label: 'المزيد',
                selected: _index == 3,
                onTap: () => _select(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color color = selected ? context.colors.primary : palette.textMuted;
    return Expanded(
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: selected ? fade(context.colors.primary, context.isDark ? 0.2 : 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 23),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// زر الإضافة: ضغطة = مصروف جديد، ضغطة مطوّلة = قائمة (مصروف/دخل/تحويل).
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap, required this.onLongPress});

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'تسجيل عملية (اضغط مطولاً للمزيد)',
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[AppColors.lapisLight, AppColors.lapisDeep],
          ),
          border: Border.all(color: fade(AppColors.gold, 0.85), width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(color: fade(AppColors.lapis, 0.45), blurRadius: 18, offset: const Offset(0, 8)),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            onLongPress: onLongPress,
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 32),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// app.dart
// -----------------------------------------------------------------------------

/// جذر التطبيق: اللغة العربية واتجاه من اليمين لليسار والمظهر الفاتح/الداكن.
/// واجهة التطبيق مصممة للهاتف: على الشاشات العريضة (ويندوز والمتصفح) تُعرض في عمود بعرض الهاتف
/// في منتصف النافذة، ومعها النوافذ المنبثقة والرسائل. على الهاتف لا يتغير شيء.
class PhoneWidth extends StatelessWidget {
  const PhoneWidth({super.key, required this.child});

  final Widget child;

  static const double maxWidth = 560;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    if (media.size.width <= maxWidth + 120) return child;
    final Color background = Theme.of(context).scaffoldBackgroundColor;
    final Color gutter = Color.alphaBlend(
      Theme.of(context).brightness == Brightness.dark
          ? Colors.black.withValues(alpha: 0.35)
          : Colors.black.withValues(alpha: 0.06),
      background,
    );
    return ColoredBox(
      color: gutter,
      child: Center(
        child: SizedBox(
          width: maxWidth,
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: ClipRect(child: ColoredBox(color: background, child: child)),
          ),
        ),
      ),
    );
  }
}

class MahfaztiApp extends StatelessWidget {
  const MahfaztiApp({super.key, required this.store, required this.workspace});

  final WalletStore store;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    return WorkspaceScope(
      workspace: workspace,
      child: WalletScope(
      store: store,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[store, appLanguage]),
        builder: (BuildContext context, Widget? child) {
          return MaterialApp(
            title: 'Private',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: store.settings.themeMode,
            locale: appLanguage.locale,
            supportedLocales: const <Locale>[Locale('ar', 'EG'), Locale('en', 'US')],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            // لوحة الأرقام على الآيفون ليس بها زر «تم»، لذلك يُغلق الضغط على أي مساحة فارغة لوحة المفاتيح.
            builder: (BuildContext appContext, Widget? app) => GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: LockGate(child: app ?? const SizedBox.shrink()),
            ),
            // تغيير اللغة يعيد بناء الواجهة كلها بنصوصها واتجاهها الجديد.
            home: KeyedSubtree(key: ValueKey<String>(appLanguage.code), child: child!),
          );
        },
        child: const AppRoot(),
      ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// main.dart
// -----------------------------------------------------------------------------

/// نقطة البداية: تحميل البيانات المحفوظة ثم تشغيل التطبيق.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final WalletStore store = WalletStore(LocalStorage());
  final Workspace workspace = Workspace();
  await Future.wait(<Future<void>>[store.load(), workspace.load(), appLanguage.load(), appLock.load(), appBackgrounds.load()]);
  await appSync.init(workspace);
  runApp(MahfaztiApp(store: store, workspace: workspace));
}
