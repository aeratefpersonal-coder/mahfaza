part of '../main.dart';

// -----------------------------------------------------------------------------
// drive/drive.dart — قسم «بيانات» (بأسلوب Google Drive)
// مجلدات بداخلها مجلدات، وملفات من أي نوع (صور، Word، Excel، PDF...).
// كل ملف يُنسخ إلى مجلد البرنامج فيُفتح دون إنترنت، ويُرفع إلى مخزن خاص على الخادم
// (Supabase Storage، bucket «drive»، المسار <معرّف المستخدم>/<معرّف الملف>) فيصل للجهاز الآخر.
// فهرس المجلدات والملفات يُزامَن مثل باقي الأقسام، والملف نفسه يُنزَّل عند فتحه.
// -----------------------------------------------------------------------------

class DriveItem {
  DriveItem({
    String? id,
    required this.name,
    this.parentId,
    this.folder = false,
    this.ext = '',
    this.size = 0,
    this.uploaded = false,
    this.starred = false,
    this.colorIndex,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory DriveItem.fromJson(Map<String, dynamic> json) => DriveItem(
        id: json['id'] is String ? json['id'] as String : null,
        name: jsonString(json['name'], 'بدون اسم'),
        parentId: json['parent'] is String ? json['parent'] as String : null,
        folder: jsonBool(json['folder']),
        ext: jsonString(json['ext']),
        size: jsonInt(json['size']),
        uploaded: jsonBool(json['uploaded']),
        starred: jsonBool(json['starred']),
        colorIndex: json['color'] is int ? json['color'] as int : null,
        createdAt: jsonDate(json['createdAt']),
        updatedAt: jsonDate(json['updatedAt']),
      );

  final String id;
  String name;
  String? parentId;
  final bool folder;

  /// الامتداد بحروف صغيرة ومن غير نقطة (pdf، docx...).
  final String ext;
  final int size;

  /// هل وصل الملف إلى الخادم (فيستطيع الجهاز الآخر تنزيله).
  bool uploaded;
  bool starred;
  int? colorIndex;
  final DateTime createdAt;
  DateTime updatedAt;

  bool get isImage => const <String>{'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic'}.contains(ext);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        if (parentId != null) 'parent': parentId,
        if (folder) 'folder': true,
        if (ext.isNotEmpty) 'ext': ext,
        if (size > 0) 'size': size,
        if (uploaded) 'uploaded': true,
        if (starred) 'starred': true,
        if (colorIndex != null) 'color': colorIndex,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };
}

enum DriveSort { name, date, size, type }

class DriveStore extends JsonSectionStore {
  DriveStore() : super('hesabati.drive.v1');

  final List<DriveItem> _items = <DriveItem>[];
  io.Directory? _dir;
  final Set<String> _transferring = <String>{};
  bool _pumping = false;

  List<DriveItem> get items => List<DriveItem>.unmodifiable(_items);

  @override
  void clear() => _items.clear();

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': 1,
        'items': _items.map((DriveItem i) => i.toJson()).toList(),
      };

  @override
  void readJson(Map<String, dynamic> json) {
    _items.addAll(jsonList(json['items']).map(DriveItem.fromJson));
  }

  @override
  void afterLoad() {
    // عنصر مجلده الأب لم يعد موجوداً (حُذف من جهاز آخر) يُحذف معه.
    final Set<String> folders = _items.where((DriveItem i) => i.folder).map((DriveItem i) => i.id).toSet();
    _items.removeWhere((DriveItem i) => i.parentId != null && !folders.contains(i.parentId));
    unawaited(_cleanupLocal());
  }

  DriveItem? byId(String? id) {
    for (final DriveItem i in _items) {
      if (i.id == id) return i;
    }
    return null;
  }

  List<DriveItem> children(String? parentId, {DriveSort sort = DriveSort.name, bool ascending = true}) {
    final List<DriveItem> list = _items.where((DriveItem i) => i.parentId == parentId).toList();
    list.sort((DriveItem a, DriveItem b) {
      if (a.folder != b.folder) return a.folder ? -1 : 1;
      final int c = switch (sort) {
        DriveSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        DriveSort.date => a.updatedAt.compareTo(b.updatedAt),
        DriveSort.size => a.size.compareTo(b.size),
        DriveSort.type => a.ext.compareTo(b.ext),
      };
      return ascending ? c : -c;
    });
    return list;
  }

  List<DriveItem> search(String query) {
    final String q = Fmt.normalizeArabic(query.trim().toLowerCase());
    if (q.isEmpty) return const <DriveItem>[];
    return _items.where((DriveItem i) => Fmt.normalizeArabic(i.name.toLowerCase()).contains(q)).toList()
      ..sort((DriveItem a, DriveItem b) => b.updatedAt.compareTo(a.updatedAt));
  }

  List<DriveItem> get starred => _items.where((DriveItem i) => i.starred).toList();

  List<DriveItem> get recent => (_items.where((DriveItem i) => !i.folder).toList()
        ..sort((DriveItem a, DriveItem b) => b.updatedAt.compareTo(a.updatedAt)))
      .take(30)
      .toList();

  /// مسار المجلد من الجذر حتى [id].
  List<DriveItem> path(String? id) {
    final List<DriveItem> out = <DriveItem>[];
    DriveItem? cur = byId(id);
    int guard = 0;
    while (cur != null && guard++ < 64) {
      out.insert(0, cur);
      cur = byId(cur.parentId);
    }
    return out;
  }

  int countIn(String folderId) => _items.where((DriveItem i) => i.parentId == folderId).length;

  int get totalBytes => _items.fold<int>(0, (int s, DriveItem i) => s + i.size);

  // ---------------------------------------------------------------------------
  // الملفات على الجهاز
  // ---------------------------------------------------------------------------

  Future<io.Directory> _folder() async {
    if (_dir != null) return _dir!;
    final io.Directory base = await getApplicationSupportDirectory();
    final io.Directory dir = io.Directory('${base.path}${io.Platform.pathSeparator}drive');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return _dir = dir;
  }

  Future<io.File> localFile(DriveItem item) async =>
      io.File('${(await _folder()).path}${io.Platform.pathSeparator}${item.id}${item.ext.isEmpty ? '' : '.${item.ext}'}');

  /// الملف موجود على هذا الجهاز؟ (متزامن لعرض الحالة في الواجهة)
  bool isLocal(DriveItem item) {
    final io.Directory? dir = _dir;
    if (dir == null) return false;
    return io.File('${dir.path}${io.Platform.pathSeparator}${item.id}${item.ext.isEmpty ? '' : '.${item.ext}'}').existsSync();
  }

  bool isTransferring(DriveItem item) => _transferring.contains(item.id);

  Future<void> _cleanupLocal() async {
    try {
      final io.Directory dir = await _folder();
      final Set<String> keep = _items.map((DriveItem i) => i.id).toSet();
      for (final io.FileSystemEntity f in dir.listSync()) {
        final String name = f.uri.pathSegments.last;
        final String id = name.contains('.') ? name.substring(0, name.indexOf('.')) : name;
        if (f is io.File && !keep.contains(id)) f.deleteSync();
      }
    } catch (e) {
      debugPrint('Hesabati: drive cleanup failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // الإضافة والتعديل
  // ---------------------------------------------------------------------------

  DriveItem createFolder(String name, String? parentId) {
    final DriveItem f = DriveItem(name: name.trim(), parentId: parentId, folder: true);
    _items.add(f);
    changed();
    return f;
  }

  /// يضيف ملفات من الجهاز (تُنسخ إلى مجلد البرنامج ثم تُرفع في الخلفية).
  Future<int> addFiles(List<String> paths, String? parentId) async {
    int added = 0;
    for (final String path in paths) {
      try {
        final io.File src = io.File(path);
        if (!src.existsSync()) continue;
        final String base = src.uri.pathSegments.isEmpty ? path : Uri.decodeComponent(src.uri.pathSegments.last);
        final int dot = base.lastIndexOf('.');
        final String ext = dot > 0 ? base.substring(dot + 1).toLowerCase() : '';
        final DriveItem item = DriveItem(name: base, parentId: parentId, ext: ext, size: src.lengthSync());
        await src.copy((await localFile(item)).path);
        _items.add(item);
        added++;
      } catch (e) {
        debugPrint('Hesabati: failed to add file $path: $e');
      }
    }
    if (added > 0) {
      changed();
      unawaited(pumpTransfers());
    }
    return added;
  }

  /// يضيف ملفاً من محتواه مباشرة (السحب والإفلات من مجلدات ويندوز).
  Future<bool> addBytes(String name, List<int> bytes, String? parentId) async {
    try {
      final int dot = name.lastIndexOf('.');
      final String ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
      final DriveItem item = DriveItem(name: name, parentId: parentId, ext: ext, size: bytes.length);
      await (await localFile(item)).writeAsBytes(bytes, flush: true);
      _items.add(item);
      changed();
      unawaited(pumpTransfers());
      return true;
    } catch (e) {
      debugPrint('Hesabati: failed to add dropped file $name: $e');
      return false;
    }
  }

  void rename(DriveItem item, String name) {
    item
      ..name = name.trim()
      ..updatedAt = DateTime.now();
    changed();
  }

  void toggleStar(DriveItem item) {
    item
      ..starred = !item.starred
      ..updatedAt = DateTime.now();
    changed();
  }

  void setFolderColor(DriveItem item, int? color) {
    item
      ..colorIndex = color
      ..updatedAt = DateTime.now();
    changed();
  }

  /// هل [folderId] داخل [item] (أو هو نفسه)؟ لمنع نقل مجلد داخل نفسه.
  bool isInside(String? folderId, DriveItem item) => path(folderId).any((DriveItem p) => p.id == item.id);

  void move(DriveItem item, String? parentId) {
    if (item.folder && isInside(parentId, item)) return;
    item
      ..parentId = parentId
      ..updatedAt = DateTime.now();
    changed();
  }

  List<DriveItem> _descendants(DriveItem item) {
    final List<DriveItem> out = <DriveItem>[item];
    for (int i = 0; i < out.length; i++) {
      if (out[i].folder) out.addAll(_items.where((DriveItem c) => c.parentId == out[i].id));
    }
    return out;
  }

  /// يحذف العنصر وكل ما بداخله، من هذا الجهاز ومن الخادم.
  Future<void> delete(DriveItem item) async {
    final List<DriveItem> gone = _descendants(item);
    _items.removeWhere((DriveItem i) => gone.contains(i));
    changed();
    for (final DriveItem g in gone.where((DriveItem i) => !i.folder)) {
      try {
        final io.File f = await localFile(g);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
      if (g.uploaded) unawaited(_remoteDelete(g));
    }
  }

  // ---------------------------------------------------------------------------
  // الرفع والتنزيل
  // ---------------------------------------------------------------------------

  Uri? _objectUri(DriveItem item, {bool read = false}) {
    final String? uid = appSync.userId;
    if (uid == null || !syncConfigured) return null;
    return Uri.parse('$kSyncUrl/storage/v1/object/${read ? 'authenticated/' : ''}drive/$uid/${item.id}');
  }

  /// يرفع الملفات التي لم تصل للخادم بعد (يُستدعى بعد كل مزامنة وبعد الإضافة).
  Future<void> pumpTransfers() async {
    if (_pumping) return;
    _pumping = true;
    try {
      for (final DriveItem item in List<DriveItem>.of(_items)) {
        if (item.folder || item.uploaded || !isLocalAsync(item)) continue;
        final Map<String, String>? headers = await appSync.authHeaders();
        final Uri? uri = _objectUri(item);
        if (headers == null || uri == null) return;
        _transferring.add(item.id);
        notifyListeners();
        try {
          final List<int> bytes = await (await localFile(item)).readAsBytes();
          final http.Response res = await http
              .post(uri, headers: <String, String>{...headers, 'Content-Type': 'application/octet-stream', 'x-upsert': 'true'}, body: bytes)
              .timeout(const Duration(minutes: 5));
          if (res.statusCode < 300) {
            item.uploaded = true;
            changed();
          } else {
            debugPrint('Hesabati: upload failed ${res.statusCode} ${res.body}');
          }
        } catch (e) {
          debugPrint('Hesabati: upload failed: $e');
        } finally {
          _transferring.remove(item.id);
          notifyListeners();
        }
      }
    } finally {
      _pumping = false;
    }
  }

  bool isLocalAsync(DriveItem item) => isLocal(item);

  Future<void> _remoteDelete(DriveItem item) async {
    final Map<String, String>? headers = await appSync.authHeaders();
    final Uri? uri = _objectUri(item);
    if (headers == null || uri == null) return;
    try {
      await http.delete(uri, headers: headers).timeout(const Duration(seconds: 30));
    } catch (_) {}
  }

  /// يجهّز الملف على هذا الجهاز (ينزّله من الخادم إن لزم). يعيد null مع سبب الفشل في [onError].
  Future<io.File?> ensureLocal(DriveItem item, {void Function(String message)? onError}) async {
    final io.File f = await localFile(item);
    if (f.existsSync()) return f;
    if (!item.uploaded) {
      onError?.call(tr('هذا الملف لم يصل للخادم بعد من الجهاز الذي أُضيف منه'));
      return null;
    }
    final Map<String, String>? headers = await appSync.authHeaders();
    final Uri? uri = _objectUri(item, read: true);
    if (headers == null || uri == null) {
      onError?.call(tr('فعّل المزامنة من الإعدادات لتنزيل هذا الملف'));
      return null;
    }
    _transferring.add(item.id);
    notifyListeners();
    try {
      final http.Response res = await http.get(uri, headers: headers).timeout(const Duration(minutes: 5));
      if (res.statusCode >= 300) {
        onError?.call('${tr('تعذر تنزيل الملف')} (${res.statusCode})');
        return null;
      }
      await f.writeAsBytes(res.bodyBytes, flush: true);
      return f;
    } catch (e) {
      onError?.call(tr('تعذر تنزيل الملف. تأكد من الإنترنت'));
      return null;
    } finally {
      _transferring.remove(item.id);
      notifyListeners();
    }
  }
}

// -----------------------------------------------------------------------------
// أدوات
// -----------------------------------------------------------------------------

String formatBytes(int bytes) {
  if (bytes <= 0) return '—';
  const List<String> units = <String>['B', 'KB', 'MB', 'GB'];
  double v = bytes.toDouble();
  int u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  return '${v >= 100 || u == 0 ? v.round() : (v * 10).round() / 10} ${units[u]}';
}

({IconData icon, Color color, String label}) driveKind(DriveItem item) {
  if (item.folder) return (icon: Icons.folder_rounded, color: AppSwatches.at(item.colorIndex ?? 8), label: tr('مجلد'));
  switch (item.ext) {
    case 'pdf':
      return (icon: Icons.picture_as_pdf_rounded, color: const Color(0xFFEA4335), label: 'PDF');
    case 'doc':
    case 'docx':
    case 'rtf':
    case 'odt':
      return (icon: Icons.description_rounded, color: const Color(0xFF4285F4), label: 'Word');
    case 'xls':
    case 'xlsx':
    case 'csv':
    case 'ods':
      return (icon: Icons.grid_on_rounded, color: const Color(0xFF0F9D58), label: 'Excel');
    case 'ppt':
    case 'pptx':
    case 'odp':
      return (icon: Icons.slideshow_rounded, color: const Color(0xFFF4B400), label: 'PowerPoint');
    case 'zip':
    case 'rar':
    case '7z':
      return (icon: Icons.folder_zip_rounded, color: const Color(0xFF8D6E63), label: tr('مضغوط'));
    case 'mp4':
    case 'mov':
    case 'avi':
    case 'mkv':
      return (icon: Icons.movie_rounded, color: const Color(0xFFDB4437), label: tr('فيديو'));
    case 'mp3':
    case 'wav':
    case 'm4a':
      return (icon: Icons.audiotrack_rounded, color: const Color(0xFF9C27B0), label: tr('صوت'));
    case 'txt':
    case 'md':
      return (icon: Icons.article_rounded, color: const Color(0xFF607D8B), label: tr('نص'));
  }
  if (item.isImage) return (icon: Icons.image_rounded, color: const Color(0xFFDB4437), label: tr('صورة'));
  return (icon: Icons.insert_drive_file_rounded, color: const Color(0xFF78909C), label: item.ext.toUpperCase());
}

/// يفتح الملف بالبرنامج المناسب على الجهاز.
Future<void> openDriveFile(BuildContext context, DriveItem item) async {
  final DriveStore store = context.workspace.drive;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  String? error;
  final io.File? f = await store.ensureLocal(item, onError: (String m) => error = m);
  if (f == null) {
    messenger.showSnackBar(SnackBar(duration: const Duration(seconds: 3), persist: false, content: Text(error ?? tr('تعذر فتح الملف'))));
    return;
  }
  try {
    if (io.Platform.isWindows) {
      await io.Process.start('explorer.exe', <String>[f.path]);
    } else if (io.Platform.isMacOS) {
      await io.Process.start('open', <String>[f.path]);
    } else if (io.Platform.isLinux) {
      await io.Process.start('xdg-open', <String>[f.path]);
    } else {
      final OpenResult r = await OpenFilex.open(f.path);
      if (r.type != ResultType.done) {
        messenger.showSnackBar(SnackBar(duration: const Duration(seconds: 3), persist: false, content: Text(r.message)));
      }
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(duration: const Duration(seconds: 3), persist: false, content: Text('${tr('تعذر فتح الملف')}: $e')));
  }
}

/// على ويندوز: يفتح مجلد الملف ويحدده (لنسخه أو إرساله).
Future<void> revealDriveFile(BuildContext context, DriveItem item) async {
  final io.File? f = await context.workspace.drive.ensureLocal(item);
  if (f == null || !io.Platform.isWindows) return;
  await io.Process.start('explorer.exe', <String>['/select,', f.path]);
}

// -----------------------------------------------------------------------------
// الصفحة
// -----------------------------------------------------------------------------

enum _DriveView { myDrive, recent, starred }

class DrivePage extends StatefulWidget {
  const DrivePage({super.key});

  @override
  State<DrivePage> createState() => _DrivePageState();
}

class _DrivePageState extends State<DrivePage> {
  String? _folderId;
  _DriveView _view = _DriveView.myDrive;
  bool _grid = true;
  DriveSort _sort = DriveSort.name;
  bool _asc = true;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _dropHover = false;

  @override
  void initState() {
    super.initState();
    // يجهّز مجلد الملفات فتظهر حالة كل ملف (على الجهاز/على الخادم) فوراً.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await context.workspace.drive._folder();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(DriveItem item) {
    if (item.folder) {
      setState(() {
        _folderId = item.id;
        _view = _DriveView.myDrive;
        _search.clear();
        _query = '';
      });
    } else {
      openDriveFile(context, item);
    }
  }

  Future<void> _newFolder() async {
    final String? name = await promptText(context, title: 'مجلد جديد', initial: tr('مجلد بدون عنوان'), confirmLabel: 'إنشاء');
    if (name != null && name.trim().isNotEmpty && mounted) context.workspace.drive.createFolder(name, _folderId);
  }

  Future<void> _upload({bool images = false}) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final DriveStore store = context.workspace.drive;
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: images ? FileType.image : FileType.any,
      );
      final List<String> paths = files.map((PlatformFile f) => f.path).whereType<String>().toList();
      if (paths.isEmpty) return;
      final int n = await store.addFiles(paths, _folderId);
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 2),
        persist: false,
        content: Text(n == 1 ? tr('أُضيف ملف واحد') : '${tr('أُضيفت الملفات')}: $n'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(duration: const Duration(seconds: 3), persist: false, content: Text('${tr('تعذر إضافة الملفات')}: $e')));
    }
  }

  void _showNewMenu(BuildContext anchor) {
    final RenderBox box = anchor.findRenderObject()! as RenderBox;
    final Offset pos = box.localToGlobal(Offset(0, box.size.height + 4));
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx + box.size.width, pos.dy),
      items: <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(
          value: 'folder',
          child: ListTile(leading: Icon(Icons.create_new_folder_outlined), title: Text('مجلد جديد'), dense: true),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'files',
          child: ListTile(leading: Icon(Icons.upload_file_rounded), title: Text('رفع ملفات'), dense: true),
        ),
        if (_isPhone)
          const PopupMenuItem<String>(
            value: 'images',
            child: ListTile(leading: Icon(Icons.add_photo_alternate_outlined), title: Text('رفع صور من المعرض'), dense: true),
          ),
      ],
    ).then((String? v) {
      if (v == 'folder') _newFolder();
      if (v == 'files') _upload();
      if (v == 'images') _upload(images: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final DriveStore store = context.workspace.drive;
    return StoreBuilder(
      stores: <Listenable>[store, appSync],
      builder: (BuildContext context) {
        final AppPalette palette = context.palette;
        final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
        if (_folderId != null && store.byId(_folderId) == null) _folderId = null;

        final List<DriveItem> shown = _query.isNotEmpty
            ? store.search(_query)
            : switch (_view) {
                _DriveView.myDrive => store.children(_folderId, sort: _sort, ascending: _asc),
                _DriveView.recent => store.recent,
                _DriveView.starred => store.starred,
              };
        final List<DriveItem> folders = shown.where((DriveItem i) => i.folder).toList();
        final List<DriveItem> files = shown.where((DriveItem i) => !i.folder).toList();

        final Widget newButton = Builder(
          builder: (BuildContext b) => FilledButton.icon(
            onPressed: () => _showNewMenu(b),
            icon: const Icon(Icons.add_rounded),
            label: const Text('جديد'),
          ),
        );

        final Widget breadcrumbs = _query.isNotEmpty
            ? Text('${tr('نتائج البحث')}: ${shown.length}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.textPrimary))
            : _view != _DriveView.myDrive
                ? Text(_view == _DriveView.recent ? 'الأحدث' : 'المميّزة بنجمة',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: palette.textPrimary))
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        _Crumb(label: tr('بياناتي'), active: _folderId == null, onTap: () => setState(() => _folderId = null), onDrop: (DriveItem d) => store.move(d, null)),
                        for (final DriveItem p in store.path(_folderId)) ...<Widget>[
                          Icon(Icons.chevron_left_rounded, color: palette.textMuted),
                          _Crumb(label: p.name, active: p.id == _folderId, onTap: () => setState(() => _folderId = p.id), onDrop: (DriveItem d) => store.move(d, p.id)),
                        ],
                      ],
                    ),
                  );

        final Widget toolbar = Row(
          children: <Widget>[
            Expanded(child: breadcrumbs),
            PopupMenuButton<DriveSort>(
              tooltip: 'الترتيب',
              icon: Icon(Icons.sort_rounded, color: palette.textSecondary),
              onSelected: (DriveSort s) => setState(() {
                if (_sort == s) {
                  _asc = !_asc;
                } else {
                  _sort = s;
                  _asc = s == DriveSort.name || s == DriveSort.type;
                }
              }),
              itemBuilder: (BuildContext context) => <PopupMenuEntry<DriveSort>>[
                for (final (DriveSort, String) o in <(DriveSort, String)>[
                  (DriveSort.name, 'الاسم'),
                  (DriveSort.date, 'تاريخ التعديل'),
                  (DriveSort.size, 'الحجم'),
                  (DriveSort.type, 'النوع'),
                ])
                  CheckedPopupMenuItem<DriveSort>(value: o.$1, checked: _sort == o.$1, child: Text(o.$2)),
              ],
            ),
            IconButton(
              tooltip: _grid ? 'عرض كقائمة' : 'عرض كشبكة',
              onPressed: () => setState(() => _grid = !_grid),
              icon: Icon(_grid ? Icons.view_list_rounded : Icons.grid_view_rounded, color: palette.textSecondary),
            ),
          ],
        );

        Widget section(String title) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
              child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: palette.textSecondary)),
            );

        final Widget body = shown.isEmpty
            ? Center(
                child: EmptyState(
                  icon: _query.isNotEmpty ? Icons.search_off_rounded : Icons.cloud_upload_outlined,
                  title: _query.isNotEmpty ? 'لا توجد نتائج' : (_view == _DriveView.starred ? 'لا توجد عناصر مميّزة' : 'لا توجد ملفات هنا'),
                  message: _query.isNotEmpty
                      ? 'جرّب كلمة أخرى'
                      : _isPhone
                          ? 'اضغط «جديد» لإنشاء مجلد أو رفع صور وملفات Word وExcel وPDF وغيرها.'
                          : 'اضغط «جديد» أو اسحب ملفات من مجلدات ويندوز وأفلتها هنا.',
                  actions: _view == _DriveView.myDrive && _query.isEmpty ? <Widget>[newButton] : const <Widget>[],
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(wide ? 28 : 12, 0, wide ? 28 : 12, 28),
                children: <Widget>[
                  if (folders.isNotEmpty) ...<Widget>[
                    section(tr('المجلدات')),
                    if (_grid)
                      _ItemsGrid(items: folders, extent: 64, onOpen: _open)
                    else
                      _ItemsList(items: folders, onOpen: _open),
                  ],
                  if (files.isNotEmpty) ...<Widget>[
                    section(tr('الملفات')),
                    if (_grid)
                      _ItemsGrid(items: files, extent: 210, onOpen: _open)
                    else
                      _ItemsList(items: files, onOpen: _open),
                  ],
                ],
              );

        final Widget navPanel = SizedBox(
          width: 230,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
            children: <Widget>[
              Align(alignment: AlignmentDirectional.centerStart, child: newButton),
              const SizedBox(height: 16),
              for (final (_DriveView, IconData, String) v in <(_DriveView, IconData, String)>[
                (_DriveView.myDrive, Icons.folder_shared_rounded, 'بياناتي'),
                (_DriveView.recent, Icons.schedule_rounded, 'الأحدث'),
                (_DriveView.starred, Icons.star_border_rounded, 'المميّزة بنجمة'),
              ])
                _NavTile(
                  icon: v.$2,
                  label: v.$3,
                  selected: _view == v.$1 && _query.isEmpty,
                  onTap: () => setState(() {
                    _view = v.$1;
                    if (v.$1 == _DriveView.myDrive) _folderId = null;
                    _search.clear();
                    _query = '';
                  }),
                ),
              const SizedBox(height: 16),
              Divider(color: palette.divider),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Icon(appSync.signedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, size: 18, color: palette.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      appSync.signedIn ? 'تُحفظ على الخادم وتصل لأجهزتك' : 'على هذا الجهاز فقط — فعّل المزامنة',
                      style: TextStyle(fontSize: 12, color: palette.textMuted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('${tr('المساحة المستخدمة')}: ${formatBytes(store.totalBytes)}', style: TextStyle(fontSize: 12, color: palette.textMuted)),
            ],
          ),
        );

        Widget main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(padding: EdgeInsets.fromLTRB(wide ? 28 : 12, 0, wide ? 16 : 4, 0), child: toolbar),
            Expanded(child: body),
          ],
        );
        if (!_isPhone) {
          // سحب ملفات من مجلدات ويندوز وإفلاتها هنا يضيفها للمجلد المفتوح.
          main = DropTarget(
            acceptedKinds: const <DropItemKind>{DropItemKind.file},
            onEnter: (_) => setState(() => _dropHover = true),
            onLeave: () => setState(() => _dropHover = false),
            onDrop: (DropDoneDetails details) async {
              setState(() => _dropHover = false);
              final String? target = _view == _DriveView.myDrive && _query.isEmpty ? _folderId : null;
              int n = 0;
              for (final DropFileItem item in details.items.whereType<DropFileItem>()) {
                if (await store.addBytes(item.name, await item.file.readAsBytes(), target)) n++;
              }
              if (n > 0 && mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                  duration: const Duration(seconds: 2),
                  persist: false,
                  content: Text(n == 1 ? tr('أُضيف ملف واحد') : '${tr('أُضيفت الملفات')}: $n'),
                ));
              }
            },
            child: Stack(
              children: <Widget>[
                Positioned.fill(child: main),
                if (_dropHover)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        margin: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: fade(context.brand, 0.10),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: context.brand, width: 2),
                        ),
                        alignment: Alignment.center,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.file_download_rounded, size: 56, color: context.brand),
                            const SizedBox(height: 8),
                            Text('أفلت الملفات هنا لإضافتها',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: context.brand)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DeskHeader(
              title: 'بيانات',
              subtitle: '${store.items.where((DriveItem i) => !i.folder).length} ${tr('ملف')} · ${store.items.where((DriveItem i) => i.folder).length} ${tr('مجلد')}',
              actions: <Widget>[
                SizedBox(
                  width: wide ? 320 : 180,
                  child: DeskSearchField(
                    controller: _search,
                    hint: 'ابحث في بياناتك',
                    onChanged: (String q) => setState(() => _query = q),
                  ),
                ),
                if (!wide) newButton,
              ],
              bottom: wide || _folderId == null
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _folderId = store.byId(_folderId)?.parentId),
                        icon: const BackButtonIcon(),
                        label: const Text('رجوع'),
                      ),
                    ),
            ),
            Expanded(
              child: wide ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[navPanel, Expanded(child: main)]) : main,
            ),
          ],
        );
      },
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({required this.label, required this.active, required this.onTap, required this.onDrop});

  final String label;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<DriveItem> onDrop;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return DragTarget<DriveItem>(
      onAcceptWithDetails: (DragTargetDetails<DriveItem> d) => onDrop(d.data),
      builder: (BuildContext context, List<DriveItem?> candidate, List<dynamic> _) => Material(
        color: candidate.isNotEmpty ? fade(context.brand, 0.15) : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? palette.textPrimary : palette.textSecondary,
                )),
          ),
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = context.brand;
    return Material(
      color: selected ? fade(accent, context.isDark ? 0.22 : 0.12) : Colors.transparent,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: selected ? accent : context.palette.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? accent : context.palette.textPrimary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// قائمة خيارات العنصر (زر النقاط، أو الضغط بالزر الأيمن، أو الضغط المطوّل).
Future<void> showDriveItemMenu(BuildContext context, DriveItem item, Offset globalPosition) async {
  final DriveStore store = context.workspace.drive;
  final String? action = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(globalPosition.dx, globalPosition.dy, globalPosition.dx, globalPosition.dy),
    items: <PopupMenuEntry<String>>[
      PopupMenuItem<String>(value: 'open', child: Text(item.folder ? 'فتح' : 'فتح الملف')),
      if (!item.folder && io.Platform.isWindows) const PopupMenuItem<String>(value: 'reveal', child: Text('إظهار في المجلد')),
      const PopupMenuDivider(),
      const PopupMenuItem<String>(value: 'rename', child: Text('إعادة تسمية')),
      const PopupMenuItem<String>(value: 'move', child: Text('نقل إلى…')),
      PopupMenuItem<String>(value: 'star', child: Text(item.starred ? 'إزالة النجمة' : 'تمييز بنجمة')),
      if (item.folder) const PopupMenuItem<String>(value: 'color', child: Text('لون المجلد')),
      const PopupMenuDivider(),
      const PopupMenuItem<String>(value: 'delete', child: Text('حذف')),
    ],
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'open':
      if (item.folder) {
        context.findAncestorStateOfType<_DrivePageState>()?._open(item);
      } else {
        await openDriveFile(context, item);
      }
    case 'reveal':
      await revealDriveFile(context, item);
    case 'rename':
      final String? name = await promptText(context, title: 'إعادة تسمية', initial: item.name, confirmLabel: 'حفظ');
      if (name != null && name.trim().isNotEmpty) store.rename(item, name);
    case 'move':
      final String? target = await _pickFolder(context, item);
      if (target != null) store.move(item, target == '__root__' ? null : target);
    case 'star':
      store.toggleStar(item);
    case 'color':
      final int? color = await showDialog<int>(
        context: context,
        builder: (BuildContext d) => AlertDialog(
          title: const Text('لون المجلد'),
          content: SizedBox(width: 420, child: ColorPickerRow(selected: item.colorIndex ?? 8, onSelected: (int i) => Navigator.of(d).pop(i))),
        ),
      );
      if (color != null) store.setFolderColor(item, color);
    case 'delete':
      final bool ok = await confirmDialog(
        context,
        title: item.folder ? 'حذف المجلد' : 'حذف الملف',
        message: item.folder
            ? '${tr('سيُحذف المجلد')} «${item.name}» ${tr('وكل ما بداخله نهائياً من كل أجهزتك.')}'
            : '${tr('سيُحذف الملف')} «${item.name}» ${tr('نهائياً من كل أجهزتك.')}',
        confirmLabel: 'حذف',
        destructive: true,
      );
      if (ok) await store.delete(item);
  }
}

/// نافذة اختيار مجلد الوجهة عند النقل. تعيد '__root__' للجذر.
Future<String?> _pickFolder(BuildContext context, DriveItem moving) {
  final DriveStore store = context.workspace.drive;
  String? current;
  return showDialog<String>(
    context: context,
    builder: (BuildContext d) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setLocal) {
        final List<DriveItem> folders = store
            .children(current)
            .where((DriveItem i) => i.folder && i.id != moving.id && !(moving.folder && store.isInside(i.id, moving)))
            .toList();
        return AlertDialog(
          title: Text('${tr('نقل')} «${moving.name}»'),
          content: SizedBox(
            width: 440,
            height: 360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (current != null)
                      IconButton(onPressed: () => setLocal(() => current = store.byId(current)?.parentId), icon: const BackButtonIcon()),
                    Expanded(
                      child: Text(current == null ? tr('بياناتي') : store.byId(current)!.name,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: folders.isEmpty
                      ? Center(child: Text('لا توجد مجلدات هنا', style: TextStyle(color: context.palette.textMuted)))
                      : ListView(
                          children: <Widget>[
                            for (final DriveItem f in folders)
                              ListTile(
                                leading: Icon(Icons.folder_rounded, color: AppSwatches.at(f.colorIndex ?? 8)),
                                title: Text(f.name),
                                trailing: const Icon(Icons.chevron_left_rounded),
                                onTap: () => setLocal(() => current = f.id),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.of(d).pop(current ?? '__root__'), child: const Text('النقل هنا')),
          ],
        );
      },
    ),
  );
}

class _ItemsGrid extends StatelessWidget {
  const _ItemsGrid({required this.items, required this.extent, required this.onOpen});

  final List<DriveItem> items;
  final double extent;
  final ValueChanged<DriveItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: extent > 100 ? 220 : 260,
        mainAxisExtent: extent,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: items.length,
      itemBuilder: (BuildContext context, int i) => _DriveTile(item: items[i], onOpen: onOpen),
    );
  }
}

class _DriveTile extends StatefulWidget {
  const _DriveTile({required this.item, required this.onOpen});

  final DriveItem item;
  final ValueChanged<DriveItem> onOpen;

  @override
  State<_DriveTile> createState() => _DriveTileState();
}

class _DriveTileState extends State<_DriveTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final DriveItem item = widget.item;
    final DriveStore store = context.workspace.drive;
    final AppPalette palette = context.palette;
    final ({IconData icon, Color color, String label}) kind = driveKind(item);

    Widget tile = Material(
      color: _hover ? fade(palette.textMuted, 0.10) : palette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: palette.cardBorder)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.onOpen(item),
        onLongPress: () {
          final RenderBox box = context.findRenderObject()! as RenderBox;
          showDriveItemMenu(context, item, box.localToGlobal(box.size.center(Offset.zero)));
        },
        onSecondaryTapDown: (TapDownDetails d) => showDriveItemMenu(context, item, d.globalPosition),
        child: item.folder
            ? Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 4, 0),
                child: Row(
                  children: <Widget>[
                    Icon(kind.icon, color: kind.color, size: 26),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                    ),
                    if (item.starred) Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
                    _MenuButton(item: item),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 2, 4),
                    child: Row(
                      children: <Widget>[
                        Icon(kind.icon, color: kind.color, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.textPrimary)),
                        ),
                        _MenuButton(item: item),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      decoration: BoxDecoration(color: fade(kind.color, 0.10), borderRadius: BorderRadius.circular(10)),
                      clipBehavior: Clip.antiAlias,
                      child: item.isImage && store.isLocal(item)
                          ? FutureBuilder<io.File>(
                              future: store.localFile(item),
                              builder: (BuildContext context, AsyncSnapshot<io.File> s) => s.hasData
                                  ? Image(
                                      image: ResizeImage(FileImage(s.data!), width: 400, policy: ResizeImagePolicy.fit),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Icon(kind.icon, size: 54, color: kind.color),
                                    )
                                  : const SizedBox(),
                            )
                          : Center(child: Icon(kind.icon, size: 54, color: kind.color)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text('${kind.label} · ${formatBytes(item.size)}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
                        ),
                        if (item.starred) Icon(Icons.star_rounded, size: 15, color: AppColors.gold),
                        _SyncBadge(item: item),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );

    tile = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: tile,
    );

    // سحب ملف أو مجلد وإفلاته على مجلد ينقله إليه.
    final Widget draggable = LongPressDraggable<DriveItem>(
      data: item,
      delay: const Duration(milliseconds: 350),
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(opacity: 0.85, child: Chip(avatar: Icon(kind.icon, color: kind.color), label: Text(item.name))),
      ),
      child: tile,
    );
    if (!item.folder) return draggable;
    return DragTarget<DriveItem>(
      onWillAcceptWithDetails: (DragTargetDetails<DriveItem> d) => d.data.id != item.id && !store.isInside(item.id, d.data),
      onAcceptWithDetails: (DragTargetDetails<DriveItem> d) => store.move(d.data, item.id),
      builder: (BuildContext context, List<DriveItem?> c, List<dynamic> _) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: c.isNotEmpty ? Border.all(color: context.brand, width: 2) : null,
        ),
        child: draggable,
      ),
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.item});

  final DriveItem item;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'خيارات',
      visualDensity: VisualDensity.compact,
      onPressed: () {
        final RenderBox box = context.findRenderObject()! as RenderBox;
        showDriveItemMenu(context, item, box.localToGlobal(box.size.bottomLeft(Offset.zero)));
      },
      icon: Icon(Icons.more_vert_rounded, size: 18, color: context.palette.textMuted),
    );
  }
}

class _SyncBadge extends StatelessWidget {
  const _SyncBadge({required this.item});

  final DriveItem item;

  @override
  Widget build(BuildContext context) {
    final DriveStore store = context.workspace.drive;
    final Color muted = context.palette.textMuted;
    if (store.isTransferring(item)) {
      return const Padding(
        padding: EdgeInsetsDirectional.only(start: 6),
        child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6)),
      );
    }
    final bool local = store.isLocal(item);
    final (IconData, String) s = !item.uploaded
        ? (Icons.cloud_upload_outlined, tr('لم يُرفع بعد'))
        : local
            ? (Icons.cloud_done_outlined, tr('على هذا الجهاز وعلى الخادم'))
            : (Icons.cloud_download_outlined, tr('على الخادم — يُنزَّل عند فتحه'));
    return Tooltip(
      message: s.$2,
      child: Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(s.$1, size: 15, color: muted)),
    );
  }
}

class _ItemsList extends StatelessWidget {
  const _ItemsList({required this.items, required this.onOpen});

  final List<DriveItem> items;
  final ValueChanged<DriveItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return DeskPanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) Divider(height: 1, color: palette.divider),
            Builder(builder: (BuildContext context) {
              final DriveItem item = items[i];
              final ({IconData icon, Color color, String label}) kind = driveKind(item);
              return InkWell(
                onTap: () => onOpen(item),
                onLongPress: () {
                  final RenderBox box = context.findRenderObject()! as RenderBox;
                  showDriveItemMenu(context, item, box.localToGlobal(box.size.center(Offset.zero)));
                },
                onSecondaryTapDown: (TapDownDetails d) => showDriveItemMenu(context, item, d.globalPosition),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
                  child: Row(
                    children: <Widget>[
                      Icon(kind.icon, color: kind.color, size: 24),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 5,
                        child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                      ),
                      if (item.starred) Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
                      Expanded(
                        flex: 2,
                        child: Text(AppDates.dayMonthYear(item.updatedAt),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                      ),
                      SizedBox(
                        width: 80,
                        child: Text(item.folder ? '${context.workspace.drive.countIn(item.id)} ${tr('عنصر')}' : formatBytes(item.size),
                            textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                      ),
                      if (!item.folder) _SyncBadge(item: item),
                      _MenuButton(item: item),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
