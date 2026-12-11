part of '../main.dart';

// -----------------------------------------------------------------------------
// workspace/workspace.dart
// أقسام «حساباتي» الإضافية: الملاحظات والمهام وحسابات الشركات.
// لكل قسم مفتاح حفظ مستقل على الجهاز، فلا تمسّ بياناته بيانات المحفظة.
// -----------------------------------------------------------------------------

/// مخزن قسم يُحفظ كنص JSON بمفتاح مستقل، ويُكتب بعد لحظات من آخر تعديل.
abstract class JsonSectionStore extends ChangeNotifier {
  JsonSectionStore(this.storageKey);

  final String storageKey;
  Timer? _saveTimer;
  bool _loaded = false;

  bool get loaded => _loaded;

  Map<String, dynamic> toJson();

  /// يقرأ البيانات المحفوظة. يجب أن يتحمل بيانات ناقصة أو من إصدار أقدم.
  void readJson(Map<String, dynamic> json);

  /// يعيد القسم لحالته الأولى (يُستدعى قبل القراءة وعند الاستعادة).
  void clear();

  /// يُستدعى بعد أول تحميل لإنشاء البيانات الافتراضية إن لزم.
  void afterLoad() {}

  Future<void> load() async {
    clear();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) readJson(Map<String, dynamic>.from(decoded));
      }
    } catch (e) {
      debugPrint('Hesabati: failed to read $storageKey: $e');
    }
    _loaded = true;
    afterLoad();
    notifyListeners();
  }

  /// يُستدعى بعد كل تعديل: يحدّث الواجهة ويجدول الحفظ.
  void changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), save);
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(toJson()));
    } catch (e) {
      debugPrint('Hesabati: failed to save $storageKey: $e');
    }
  }

  /// يستبدل البيانات بنسخة احتياطية. يعيد false إن لم تكن صالحة.
  bool restore(Object? json) {
    if (json is! Map) return false;
    try {
      clear();
      readJson(Map<String, dynamic>.from(json));
      afterLoad();
      changed();
      return true;
    } catch (e) {
      debugPrint('Hesabati: failed to restore $storageKey: $e');
      return false;
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}

/// قراءة آمنة لقيم JSON.
String jsonString(Object? value, [String fallback = '']) => value is String ? value : fallback;

int jsonInt(Object? value, [int fallback = 0]) => value is num ? value.toInt() : fallback;

double jsonDouble(Object? value, [double fallback = 0]) => value is num ? value.toDouble() : fallback;

bool jsonBool(Object? value, [bool fallback = false]) => value is bool ? value : fallback;

DateTime? jsonDate(Object? value) => value is String ? DateTime.tryParse(value) : null;

List<Map<String, dynamic>> jsonList(Object? value) => value is List
    ? value.whereType<Map>().map((Map m) => Map<String, dynamic>.from(m)).toList()
    : <Map<String, dynamic>>[];

/// الأقسام الثلاثة معاً، مع حفظها في النسخة الاحتياطية واستعادتها.
class Workspace {
  Workspace({NotesStore? notes, TasksStore? tasks, CompaniesStore? companies, DriveStore? drive})
      : notes = notes ?? NotesStore(),
        tasks = tasks ?? TasksStore(),
        companies = companies ?? CompaniesStore(),
        drive = drive ?? DriveStore();

  final NotesStore notes;
  final TasksStore tasks;
  final CompaniesStore companies;

  /// قسم «بيانات»: فهرس المجلدات والملفات (الملفات نفسها في مجلد البرنامج وعلى الخادم).
  final DriveStore drive;

  Future<void> load() => Future.wait(<Future<void>>[notes.load(), tasks.load(), companies.load(), drive.load()]);

  Future<void> flush() => Future.wait(<Future<void>>[notes.save(), tasks.save(), companies.save(), drive.save()]);

  Map<String, dynamic> toBackup() => <String, dynamic>{
        'notes': notes.toJson(),
        'tasks': tasks.toJson(),
        'companies': companies.toJson(),
      };

  /// يستعيد الأقسام الموجودة في النسخة فقط، ويترك ما ليس فيها كما هو.
  void restoreBackup(Object? data) {
    if (data is! Map) return;
    if (data['notes'] != null) notes.restore(data['notes']);
    if (data['tasks'] != null) tasks.restore(data['tasks']);
    if (data['companies'] != null) companies.restore(data['companies']);
  }
}

class WorkspaceScope extends InheritedWidget {
  const WorkspaceScope({super.key, required this.workspace, required super.child});

  final Workspace workspace;

  static Workspace of(BuildContext context) {
    final WorkspaceScope? scope = context.getInheritedWidgetOfExactType<WorkspaceScope>();
    assert(scope != null, 'WorkspaceScope غير موجود في شجرة الواجهة');
    return scope!.workspace;
  }

  @override
  bool updateShouldNotify(WorkspaceScope oldWidget) => workspace != oldWidget.workspace;
}

extension WorkspaceContextX on BuildContext {
  Workspace get workspace => WorkspaceScope.of(this);
}

/// يعيد بناء جزء من الواجهة كلما تغيّر أحد المخازن المذكورة.
class StoreBuilder extends StatelessWidget {
  const StoreBuilder({super.key, required this.stores, required this.builder});

  final List<Listenable> stores;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(stores),
      builder: (BuildContext context, Widget? _) => builder(context),
    );
  }
}

// -----------------------------------------------------------------------------
// عناصر واجهة مشتركة بين الأقسام الجديدة
// -----------------------------------------------------------------------------

/// عنوان صفحة على الكمبيوتر: عنوان وسطر فرعي وأزرار في الطرف الآخر.
class DeskHeader extends StatelessWidget {
  const DeskHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const <Widget>[],
    this.bottom,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final bool narrow = MediaQuery.sizeOf(context).width < kDesktopBreakpoint;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(narrow ? 16 : 28, narrow ? 12 : 22, narrow ? 12 : 28, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (leading != null) ...<Widget>[leading!, const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: narrow ? 21 : 25,
                        fontWeight: FontWeight.w700,
                        color: palette.textPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: palette.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
              for (final Widget action in actions)
                Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: action),
            ],
          ),
          if (bottom != null) ...<Widget>[const SizedBox(height: 14), bottom!],
        ],
      ),
    );
  }
}

/// حقل بحث مستدير كشريط البحث في تطبيقات Google.
class DeskSearchField extends StatelessWidget {
  const DeskSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.width = 420,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14.5, color: palette.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(color: palette.textMuted, fontSize: 14),
          prefixIcon: Icon(Icons.search_rounded, color: palette.textMuted, size: 21),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (BuildContext context, TextEditingValue value, Widget? _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'مسح البحث',
                    icon: Icon(Icons.close_rounded, size: 19, color: palette.textMuted),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
          filled: true,
          fillColor: palette.chip,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(28),
            borderSide: BorderSide(color: context.colors.primary, width: 1.4),
          ),
        ),
      ),
    );
  }
}

/// صندوق بخلفية البطاقة وحدود خفيفة، دون هامش خارجي (بخلاف AppCard).
class DeskPanel extends StatelessWidget {
  const DeskPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? palette.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.cardBorder),
        boxShadow: <BoxShadow>[BoxShadow(color: palette.shadow, blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: child,
    );
  }
}

/// بطاقة رقم مختصر (إجمالي، عدد...) بلون دلالي.
class DeskStatCard extends StatelessWidget {
  const DeskStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.caption,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return DeskPanel(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: fade(color, context.isDark ? 0.22 : 0.12), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color, size: 23),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(label, style: TextStyle(fontSize: 13, color: palette.textMuted)),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: palette.textPrimary),
                  ),
                ),
                if (caption != null)
                  Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: palette.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// يعرض الصفحة داخل حوار على الكمبيوتر، أو كصفحة كاملة على الهاتف.
Future<T?> showAdaptivePage<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double width = 520,
  double maxHeight = 860,
}) {
  final Size size = MediaQuery.sizeOf(context);
  if (size.width >= kDesktopBreakpoint) {
    return showDialog<T>(
      context: context,
      builder: (BuildContext dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SizedBox(
          width: width,
          height: math.min(maxHeight, size.height - 48),
          child: builder(dialogContext),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(MaterialPageRoute<T>(fullscreenDialog: true, builder: builder));
}

/// يطلب اسماً (لإضافة أو إعادة تسمية) في حوار صغير.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String confirmLabel = 'حفظ',
}) async {
  final TextEditingController controller = TextEditingController(text: initial);
  final String? result = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) {
      void submit() {
        final String value = controller.text.trim();
        if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
      }

      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
            onSubmitted: (_) => submit(),
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
          FilledButton(onPressed: submit, child: Text(confirmLabel)),
        ],
      );
    },
  );
  return result;
}
