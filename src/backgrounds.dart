part of '../main.dart';

// -----------------------------------------------------------------------------
// desktop/backgrounds.dart — خلفيات الأقسام
// لكل قسم (الشركات، الملاحظات، الإعدادات) وللشريط الجانبي صورة خلفية مستقلة
// يختارها المستخدم من الكمبيوتر. تُنسخ الصورة إلى مجلد بيانات البرنامج حتى لا تختفي
// إذا نُقل الملف الأصلي، ويُوضع فوقها غطاء بلون المظهر يتحكم المستخدم في درجته
// ليبقى الكلام واضحاً.
// -----------------------------------------------------------------------------

class SectionBackground {
  const SectionBackground({this.path, this.visibility = 0.45, this.blur = 0});

  factory SectionBackground.fromJson(Map<String, dynamic> json) => SectionBackground(
        path: json['path'] is String ? json['path'] as String : null,
        visibility: jsonDouble(json['visibility'], 0.45).clamp(0.05, 1.0),
        blur: jsonDouble(json['blur']).clamp(0.0, 20.0),
      );

  /// مسار نسخة الصورة داخل مجلد بيانات البرنامج.
  final String? path;

  /// مدى ظهور الصورة: 1 = كاملة، والقيم الأقل تغطيها بلون المظهر لوضوح الكلام.
  final double visibility;

  /// تمويه الصورة (0 = بدون).
  final double blur;

  bool get hasImage => path != null;

  SectionBackground copyWith({String? path, bool clearPath = false, double? visibility, double? blur}) =>
      SectionBackground(
        path: clearPath ? null : (path ?? this.path),
        visibility: visibility ?? this.visibility,
        blur: blur ?? this.blur,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'path': path, 'visibility': visibility, 'blur': blur};
}

class AppBackgrounds extends ChangeNotifier {
  static const String _key = 'hesabati.backgrounds.v1';

  /// مفتاح الشريط الجانبي بجانب مفاتيح الأقسام (اسم كل قسم).
  static const String sidebar = 'sidebar';

  /// صورة يختارها المستخدم من جهازه تظهر كعلامة مائية أسفل شاشة الدخول.
  static const String lockMark = 'lockmark';

  static List<String> get slots => <String>[...DeskSection.values.map((DeskSection s) => s.name), sidebar, lockMark];

  final Map<String, SectionBackground> _items = <String, SectionBackground>{};

  SectionBackground of(String s) => _items[s] ?? const SectionBackground();

  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null) return;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final String s in slots) {
        final Object? v = decoded[s];
        if (v is Map) {
          final SectionBackground bg = SectionBackground.fromJson(Map<String, dynamic>.from(v));
          // صورة حُذفت من المجلد: نتجاهلها.
          _items[s] = bg.hasImage && !io.File(bg.path!).existsSync() ? bg.copyWith(clearPath: true) : bg;
        }
      }
    } catch (e) {
      debugPrint('Hesabati: failed to read backgrounds: $e');
    }
  }

  Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(<String, dynamic>{
        for (final MapEntry<String, SectionBackground> e in _items.entries) e.key: e.value.toJson(),
      }));
    } catch (e) {
      debugPrint('Hesabati: failed to save backgrounds: $e');
    }
  }

  void update(String s, SectionBackground bg) {
    _items[s] = bg;
    notifyListeners();
    _save();
  }

  static Future<io.Directory> _folder() async {
    final io.Directory base = await getApplicationSupportDirectory();
    final io.Directory dir = io.Directory('${base.path}${io.Platform.pathSeparator}backgrounds');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  /// يفتح نافذة اختيار صورة من الكمبيوتر وينسخها كخلفية للقسم. يعيد false عند الإلغاء أو الفشل.
  Future<bool> pickImage(String s) async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: _isPhone ? FileType.image : FileType.custom,
        allowedExtensions: _isPhone ? null : const <String>['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
      );
      final String? source = files.isEmpty ? null : files.first.path;
      if (source == null) return false;
      final io.Directory dir = await _folder();
      final String ext = source.contains('.') ? source.substring(source.lastIndexOf('.')).toLowerCase() : '.jpg';
      final String target =
          '${dir.path}${io.Platform.pathSeparator}${s}_${DateTime.now().millisecondsSinceEpoch}$ext';
      await io.File(source).copy(target);
      final String? old = of(s).path;
      update(s, of(s).copyWith(path: target));
      if (old != null && old != target) _deleteQuietly(old);
      return true;
    } catch (e) {
      debugPrint('Hesabati: failed to pick background: $e');
      return false;
    }
  }

  void removeImage(String s) {
    final String? old = of(s).path;
    update(s, of(s).copyWith(clearPath: true));
    if (old != null) _deleteQuietly(old);
  }

  /// يطبّق صورة قسم على كل الأقسام (نسخة لكل قسم حتى يمكن حذف أي منها وحده).
  Future<void> applyToAll(String from) async {
    final SectionBackground src = of(from);
    if (!src.hasImage) return;
    final io.Directory dir = await _folder();
    final String ext = src.path!.substring(src.path!.lastIndexOf('.'));
    for (final String s in DeskSection.values.map((DeskSection d) => d.name)) {
      if (s == from) continue;
      final String target = '${dir.path}${io.Platform.pathSeparator}${s}_${DateTime.now().millisecondsSinceEpoch}$ext';
      try {
        await io.File(src.path!).copy(target);
        final String? old = of(s).path;
        _items[s] = src.copyWith(path: target);
        if (old != null) _deleteQuietly(old);
      } catch (e) {
        debugPrint('Hesabati: failed to copy background: $e');
      }
    }
    notifyListeners();
    await _save();
  }

  static void _deleteQuietly(String path) {
    try {
      final io.File f = io.File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}

final AppBackgrounds appBackgrounds = AppBackgrounds();

/// يرسم خلفية القسم خلف محتواه.
class SectionBackdrop extends StatelessWidget {
  const SectionBackdrop({super.key, required this.slot, required this.child, this.baseColor});

  final String slot;
  final Widget child;

  /// لون الأساس تحت الصورة وفي الغطاء (افتراضياً خلفية الشاشة).
  final Color? baseColor;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appBackgrounds,
      builder: (BuildContext context, Widget? child) {
        final SectionBackground bg = appBackgrounds.of(slot);
        final Color base = baseColor ?? Theme.of(context).scaffoldBackgroundColor;
        if (!bg.hasImage) return ColoredBox(color: base, child: child);
        Widget image = Image(
          image: ResizeImage(FileImage(io.File(bg.path!)), width: 2560, policy: ResizeImagePolicy.fit),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => ColoredBox(color: base),
        );
        if (bg.blur > 0) {
          image = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: bg.blur, sigmaY: bg.blur, tileMode: TileMode.clamp),
            child: image,
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: base),
            image,
            ColoredBox(color: base.withValues(alpha: (1 - bg.visibility).clamp(0.0, 0.95))),
            child!,
          ],
        );
      },
      child: child,
    );
  }
}

const Map<String, String> _slotNames = <String, String>{
  'companies': 'الشركات',
  'notes': 'الملاحظات',
  'drive': 'بيانات',
  'settings': 'الإعدادات',
  AppBackgrounds.sidebar: 'الشريط الجانبي',
  AppBackgrounds.lockMark: 'شاشة الدخول (علامة مائية)',
};

/// نافذة التحكم في خلفية قسم: اختيار صورة، وضوحها، تمويهها، حذفها، أو تعميمها.
Future<void> showBackgroundEditor(BuildContext context, String section) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => ListenableBuilder(
      listenable: appBackgrounds,
      builder: (BuildContext context, Widget? _) {
        final SectionBackground bg = appBackgrounds.of(section);
        final AppPalette palette = context.palette;
        Future<void> pick() async {
          final bool ok = await appBackgrounds.pickImage(section);
          if (!ok && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              duration: Duration(seconds: 2),
              persist: false,
              content: Text('لم تُختر صورة'),
            ));
          }
        }

        return AlertDialog(
          title: Text('${tr('خلفية')} «${tr(_slotNames[section] ?? section)}»'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 200,
                    child: DecoratedBox(
                      decoration: BoxDecoration(border: Border.all(color: palette.cardBorder)),
                      child: SectionBackdrop(
                        slot: section,
                        baseColor: section == AppBackgrounds.sidebar ? palette.card : null,
                        child: Center(
                          child: bg.hasImage
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                  decoration: BoxDecoration(
                                    color: palette.card,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: palette.cardBorder),
                                  ),
                                  child: Text('هكذا يظهر الكلام فوق الخلفية',
                                      style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.w600)),
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(Icons.wallpaper_rounded, size: 44, color: palette.textMuted),
                                    const SizedBox(height: 8),
                                    Text('بدون صورة', style: TextStyle(color: palette.textMuted)),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: pick,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(bg.hasImage ? 'تغيير الصورة' : 'اختيار صورة من الكمبيوتر'),
                    ),
                    if (bg.hasImage)
                      OutlinedButton.icon(
                        onPressed: () => appBackgrounds.removeImage(section),
                        icon: const Icon(Icons.hide_image_outlined),
                        label: const Text('إزالة الصورة'),
                      ),
                    if (bg.hasImage && section != AppBackgrounds.sidebar && section != AppBackgrounds.lockMark)
                      TextButton.icon(
                        onPressed: () async {
                          await appBackgrounds.applyToAll(section);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              duration: Duration(seconds: 2),
                              persist: false,
                              content: Text('طُبّقت الخلفية على كل الأقسام'),
                            ));
                          }
                        },
                        icon: const Icon(Icons.copy_all_rounded),
                        label: const Text('تطبيقها على كل الأقسام'),
                      ),
                  ],
                ),
                if (bg.hasImage) ...<Widget>[
                  const SizedBox(height: 16),
                  Text('وضوح الصورة: ${Fmt.percent(bg.visibility)}',
                      style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                  Slider(
                    value: bg.visibility,
                    min: 0.05,
                    max: 1,
                    divisions: 19,
                    onChanged: (double v) => appBackgrounds.update(section, bg.copyWith(visibility: v)),
                  ),
                  Text('القيمة الأقل تجعل الكلام أوضح، والأعلى تُظهر الصورة أكثر.',
                      style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                  if (section != AppBackgrounds.lockMark) ...<Widget>[
                  const SizedBox(height: 12),
                  Text('التمويه', style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                  Slider(
                    value: bg.blur,
                    max: 20,
                    divisions: 20,
                    onChanged: (double v) => appBackgrounds.update(section, bg.copyWith(blur: v)),
                  ),
                  ],
                ],
              ],
            ),
          ),
          actions: <Widget>[
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('تم')),
          ],
        );
      },
    ),
  );
}

/// مجموعة «الخلفيات» في إعدادات الكمبيوتر.
class BackgroundSettingsGroup extends StatelessWidget {
  const BackgroundSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appBackgrounds,
      builder: (BuildContext context, Widget? _) => _SettingsGroup(
        title: 'خلفيات الأقسام',
        children: <Widget>[
          for (final DeskSection s in DeskSection.values)
            _SettingsTile(
              icon: _sectionInfo[s]!.selectedIcon,
              color: _sectionInfo[s]!.color,
              title: _slotNames[s.name]!,
              value: appBackgrounds.of(s.name).hasImage ? 'صورة' : 'بدون',
              onTap: () => showBackgroundEditor(context, s.name),
            ),
          _SettingsTile(
            icon: Icons.view_sidebar_rounded,
            color: AppSwatches.at(15),
            title: 'الشريط الجانبي',
            value: appBackgrounds.of(AppBackgrounds.sidebar).hasImage ? 'صورة' : 'بدون',
            onTap: () => showBackgroundEditor(context, AppBackgrounds.sidebar),
          ),
          _SettingsTile(
            icon: Icons.branding_watermark_outlined,
            color: AppSwatches.at(3),
            title: 'علامة مائية لشاشة الدخول',
            value: appBackgrounds.of(AppBackgrounds.lockMark).hasImage ? 'صورة' : 'بدون',
            onTap: () => showBackgroundEditor(context, AppBackgrounds.lockMark),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// صور خلفية للملاحظات والجداول
// -----------------------------------------------------------------------------

/// يفتح نافذة اختيار صورة من الكمبيوتر وينسخها إلى مجلد [folder] داخل بيانات البرنامج.
Future<String?> pickImageToAppFolder(String folder, String prefix) async {
  try {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      // على الهاتف تُفتح مكتبة الصور، وعلى الكمبيوتر نافذة الملفات.
      type: _isPhone ? FileType.image : FileType.custom,
      allowedExtensions: _isPhone ? null : const <String>['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'],
    );
    final String? source = files.isEmpty ? null : files.first.path;
    if (source == null) return null;
    final io.Directory base = await getApplicationSupportDirectory();
    final String sep = io.Platform.pathSeparator;
    final io.Directory dir = io.Directory('${base.path}$sep$folder');
    if (!dir.existsSync()) await dir.create(recursive: true);
    final String ext = source.contains('.') ? source.substring(source.lastIndexOf('.')).toLowerCase() : '.jpg';
    final String target = '${dir.path}$sep${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await io.File(source).copy(target);
    return target;
  } catch (e) {
    debugPrint('Hesabati: failed to pick image: $e');
    return null;
  }
}

void deleteAppImage(String? path) {
  if (path == null) return;
  AppBackgrounds._deleteQuietly(path);
}

/// صورة خلفية مغطاة بطبقة من [scrim] حتى يبقى الكلام واضحاً.
DecorationImage? appImageDecoration(String? path, Color scrim) {
  if (path == null || !io.File(path).existsSync()) return null;
  return DecorationImage(
    image: ResizeImage(FileImage(io.File(path)), width: 1600, policy: ResizeImagePolicy.fit),
    fit: BoxFit.cover,
    colorFilter: ColorFilter.mode(scrim, BlendMode.srcOver),
  );
}

bool get _isPhone => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;
