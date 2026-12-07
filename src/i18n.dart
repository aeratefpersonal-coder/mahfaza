part of '../main.dart';

// -----------------------------------------------------------------------------
// i18n/i18n.dart — تحويل لغة الواجهة (عربي / English)
// النصوص في الكود مكتوبة بالعربية كما هي، وعند اختيار الإنجليزية تُترجم وقت العرض
// من القاموس في i18n_en.dart. لذلك تُعرَّف هنا نسخ من Text وInputDecoration وTooltip
// وIconButton وPopupMenuButton وSnackBarAction تترجم نصوصها، وتحلّ محل نسخ Flutter
// داخل التطبيق كله دون تعديل كل شاشة.
// -----------------------------------------------------------------------------

/// لغة الواجهة المختارة، محفوظة على الجهاز.
class AppLanguage extends ChangeNotifier {
  static const String _key = 'hesabati.language';

  bool _english = false;

  bool get english => _english;
  String get code => _english ? 'en' : 'ar';
  Locale get locale => _english ? const Locale('en', 'US') : const Locale('ar', 'EG');

  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _english = prefs.getString(_key) == 'en';
    } catch (e) {
      debugPrint('Hesabati: failed to read language: $e');
    }
  }

  Future<void> setEnglish(bool value) async {
    if (value == _english) return;
    _english = value;
    notifyListeners();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value ? 'en' : 'ar');
    } catch (e) {
      debugPrint('Hesabati: failed to save language: $e');
    }
  }
}

final AppLanguage appLanguage = AppLanguage();

bool get isEnglish => appLanguage.english;

List<MapEntry<RegExp, String>>? _compiledPatterns;

List<MapEntry<RegExp, String>> get _patterns => _compiledPatterns ??= <MapEntry<RegExp, String>>[
      for (final List<String> p in _kEnPatterns)
        MapEntry<RegExp, String>(
          RegExp(
            '^${p[0].split(RegExp(r'\{\d\}')).map(RegExp.escape).join('(.+?)')}\$',
            dotAll: true,
          ),
          p[1],
        ),
    ];

List<int> _placeholderOrder(String template) =>
    RegExp(r'\{(\d)\}').allMatches(template).map((Match m) => int.parse(m.group(1)!)).toList();

/// يترجم نصاً عربياً إلى الإنجليزية إن كانت الإنجليزية مختارة، وإلا يعيده كما هو.
String tr(String text) => isEnglish ? _toEnglish(text, 0) : text;

String? trn(String? text) => text == null ? null : tr(text);

final RegExp _arabicLetters = RegExp('[؀-ۿ]');

String _toEnglish(String text, int depth) {
  if (text.isEmpty || !_arabicLetters.hasMatch(text)) return text;
  final String? exact = _kEnPlain[text] ?? _kEnPlain[text.trim()];
  if (exact != null) return exact;
  // نص من سطرين: كل سطر وحده.
  if (text.contains('\n') && depth < 3) {
    return text.split('\n').map((String line) => _toEnglish(line, depth + 1)).join('\n');
  }
  if (depth < 4) {
    for (final MapEntry<RegExp, String> p in _patterns) {
      final Match? m = p.key.firstMatch(text);
      if (m == null) continue;
      final List<int> order = _placeholderOrder(_kEnPatterns[_patterns.indexOf(p)][0]);
      String result = p.value;
      for (int i = 0; i < order.length; i++) {
        result = result.replaceAll('{${order[i]}}', _toEnglish(m.group(i + 1) ?? '', depth + 1));
      }
      return result;
    }
  }
  // كلمات معروفة داخل نص مركّب (تواريخ، عملات، وحدات).
  String result = text;
  for (final List<String> t in _kEnTokens) {
    if (result.contains(t[0])) result = result.replaceAll(t[0], t[1]);
  }
  return result;
}

InlineSpan _trSpan(InlineSpan span) {
  if (!isEnglish || span is! TextSpan) return span;
  return TextSpan(
    text: trn(span.text),
    style: span.style,
    recognizer: span.recognizer,
    semanticsLabel: trn(span.semanticsLabel),
    children: span.children?.map(_trSpan).toList(),
  );
}

// -----------------------------------------------------------------------------
// عناصر تترجم نصوصها تلقائياً (تحلّ محل عناصر Flutter بنفس الاسم داخل التطبيق)
// -----------------------------------------------------------------------------

class Text extends StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    if (data == null) {
      return m.Text.rich(
        _trSpan(textSpan!),
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: trn(semanticsLabel),
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }
    return m.Text(
      tr(data!),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: trn(semanticsLabel),
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

class InputDecoration extends m.InputDecoration {
  const InputDecoration({
    super.icon,
    super.label,
    super.labelText,
    super.labelStyle,
    super.floatingLabelStyle,
    super.helperText,
    super.helperStyle,
    super.helperMaxLines,
    super.hintText,
    super.hintStyle,
    super.hintMaxLines,
    super.errorText,
    super.errorStyle,
    super.errorMaxLines,
    super.floatingLabelBehavior,
    super.isCollapsed,
    super.isDense,
    super.contentPadding,
    super.prefixIcon,
    super.prefixIconConstraints,
    super.prefix,
    super.prefixText,
    super.prefixStyle,
    super.prefixIconColor,
    super.suffixIcon,
    super.suffix,
    super.suffixText,
    super.suffixStyle,
    super.suffixIconColor,
    super.suffixIconConstraints,
    super.counterText,
    super.counterStyle,
    super.filled,
    super.fillColor,
    super.focusColor,
    super.hoverColor,
    super.errorBorder,
    super.focusedBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.enabledBorder,
    super.border,
    super.enabled,
    super.alignLabelWithHint,
    super.constraints,
  });

  @override
  String? get labelText => trn(super.labelText);
  @override
  String? get hintText => trn(super.hintText);
  @override
  String? get helperText => trn(super.helperText);
  @override
  String? get errorText => trn(super.errorText);
  @override
  String? get prefixText => trn(super.prefixText);
  @override
  String? get suffixText => trn(super.suffixText);
}

class Tooltip extends m.Tooltip {
  const Tooltip({
    super.key,
    super.message,
    super.waitDuration,
    super.showDuration,
    super.preferBelow,
    super.verticalOffset,
    super.child,
  });

  @override
  String? get message => trn(super.message);
}

class IconButton extends m.IconButton {
  const IconButton({
    super.key,
    super.iconSize,
    super.visualDensity,
    super.padding,
    super.alignment,
    super.splashRadius,
    super.color,
    super.focusColor,
    super.hoverColor,
    super.highlightColor,
    super.splashColor,
    super.disabledColor,
    required super.onPressed,
    super.mouseCursor,
    super.focusNode,
    super.autofocus,
    super.tooltip,
    super.enableFeedback,
    super.constraints,
    super.style,
    super.isSelected,
    super.selectedIcon,
    required super.icon,
  });

  const IconButton.filled({
    super.key,
    super.iconSize,
    super.visualDensity,
    super.padding,
    super.alignment,
    super.splashRadius,
    super.color,
    super.focusColor,
    super.hoverColor,
    super.highlightColor,
    super.splashColor,
    super.disabledColor,
    required super.onPressed,
    super.mouseCursor,
    super.focusNode,
    super.autofocus,
    super.tooltip,
    super.enableFeedback,
    super.constraints,
    super.style,
    super.isSelected,
    super.selectedIcon,
    required super.icon,
  }) : super.filled();

  @override
  String? get tooltip => trn(super.tooltip);
}

class PopupMenuButton<T> extends m.PopupMenuButton<T> {
  const PopupMenuButton({
    super.key,
    required super.itemBuilder,
    super.initialValue,
    super.onOpened,
    super.onSelected,
    super.onCanceled,
    super.tooltip,
    super.elevation,
    super.padding,
    super.child,
    super.icon,
    super.iconSize,
    super.offset,
    super.enabled,
    super.shape,
    super.color,
    super.position,
  });

  @override
  String? get tooltip => trn(super.tooltip);
}

class SnackBarAction extends m.SnackBarAction {
  const SnackBarAction({
    super.key,
    super.textColor,
    required super.label,
    required super.onPressed,
  });

  @override
  String get label => tr(super.label);
}

// -----------------------------------------------------------------------------
// مفتاحا اللغة والمظهر في الشريط الجانبي
// -----------------------------------------------------------------------------

/// زر من خيارين متجاورين (مثل: عربي | English، فاتح | داكن).
class DualToggle extends StatelessWidget {
  const DualToggle({
    super.key,
    required this.first,
    required this.second,
    required this.firstIcon,
    required this.secondIcon,
    required this.secondSelected,
    required this.onChanged,
    this.translate = true,
  });

  final String first;
  final String second;
  final IconData firstIcon;
  final IconData secondIcon;
  final bool secondSelected;
  final ValueChanged<bool> onChanged;

  /// أسماء اللغات تُعرض كما هي في الوضعين.
  final bool translate;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color accent = context.brand;
    Widget half(String label, IconData icon, bool selected, bool value) => Expanded(
          child: Material(
            color: selected ? fade(accent, context.isDark ? 0.28 : 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: selected ? null : () => onChanged(value),
              child: SizedBox(
                height: 34,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(icon, size: 16, color: selected ? accent : palette.textMuted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: m.Text(
                        translate ? tr(label) : label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? accent : palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: palette.chip,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: palette.cardBorder),
      ),
      child: Row(
        children: <Widget>[
          half(first, firstIcon, !secondSelected, false),
          const SizedBox(width: 3),
          half(second, secondIcon, secondSelected, true),
        ],
      ),
    );
  }
}
