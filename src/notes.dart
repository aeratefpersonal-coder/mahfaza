part of '../main.dart';

// -----------------------------------------------------------------------------
// notes/notes.dart — الملاحظات على طريقة Google Keep
// بطاقات ملوّنة في شبكة، تثبيت، قوائم مهام داخل الملاحظة، أرشيف، وسلة محذوفات.
// -----------------------------------------------------------------------------

class NoteCheckItem {
  NoteCheckItem({String? id, this.text = '', this.done = false}) : id = id ?? newId();

  factory NoteCheckItem.fromJson(Map<String, dynamic> json) => NoteCheckItem(
        id: json['id'] is String ? json['id'] as String : null,
        text: jsonString(json['text']),
        done: jsonBool(json['done']),
      );

  final String id;
  String text;
  bool done;

  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'text': text, 'done': done};
}

class Note {
  Note({
    String? id,
    this.title = '',
    this.body = '',
    this.colorIndex = 0,
    this.pinned = false,
    this.archived = false,
    this.checklist = false,
    List<NoteCheckItem>? items,
    this.table,
    this.imagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.trashedAt,
  })  : id = id ?? newId(),
        items = items ?? <NoteCheckItem>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Note.fromJson(Map<String, dynamic> json) => Note(
        id: json['id'] is String ? json['id'] as String : null,
        title: jsonString(json['title']),
        body: jsonString(json['body']),
        colorIndex: jsonInt(json['color']).clamp(0, NoteColors.count - 1),
        pinned: jsonBool(json['pinned']),
        archived: jsonBool(json['archived']),
        checklist: jsonBool(json['checklist']),
        items: jsonList(json['items']).map(NoteCheckItem.fromJson).toList(),
        imagePath: json['image'] is String ? json['image'] as String : null,
        table: json['table'] is Map ? NoteTable.fromJson(Map<String, dynamic>.from(json['table'] as Map)) : null,
        createdAt: jsonDate(json['createdAt']),
        updatedAt: jsonDate(json['updatedAt']),
        trashedAt: jsonDate(json['trashedAt']),
      );

  final String id;
  String title;
  String body;
  int colorIndex;
  bool pinned;
  bool archived;
  bool checklist;
  List<NoteCheckItem> items;

  /// جدول داخل الملاحظة (اختياري).
  NoteTable? table;

  /// صورة خلفية للملاحظة (نسخة داخل مجلد بيانات البرنامج).
  String? imagePath;
  final DateTime createdAt;
  DateTime updatedAt;
  DateTime? trashedAt;

  bool get trashed => trashedAt != null;

  bool get isEmpty =>
      table == null &&
      title.trim().isEmpty &&
      (checklist ? items.every((NoteCheckItem i) => i.text.trim().isEmpty) : body.trim().isEmpty);

  String get searchText =>
      Fmt.normalizeArabic('$title\n${checklist ? items.map((NoteCheckItem i) => i.text).join('\n') : body}\n${table?.plainText ?? ''}');

  /// يحوّل الملاحظة بين نص عادي وقائمة مهام دون فقد المحتوى.
  void convert({required bool toChecklist}) {
    if (toChecklist == checklist) return;
    if (toChecklist) {
      items = body
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.isNotEmpty)
          .map((String line) => NoteCheckItem(text: line))
          .toList();
      body = '';
    } else {
      body = items.map((NoteCheckItem i) => i.text).where((String t) => t.trim().isNotEmpty).join('\n');
      items = <NoteCheckItem>[];
    }
    checklist = toChecklist;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'body': body,
        'color': colorIndex,
        'pinned': pinned,
        'archived': archived,
        'checklist': checklist,
        'items': items.map((NoteCheckItem i) => i.toJson()).toList(),
        if (table != null) 'table': table!.toJson(),
        if (imagePath != null) 'image': imagePath,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (trashedAt != null) 'trashedAt': trashedAt!.toIso8601String(),
      };
}

enum NotesView { notes, archive, trash }

class NotesStore extends JsonSectionStore {
  NotesStore() : super('hesabati.notes.v1');

  /// مدة بقاء الملاحظة في سلة المحذوفات قبل حذفها نهائياً، كما في Keep.
  static const Duration trashRetention = Duration(days: 7);

  final List<Note> _notes = <Note>[];

  List<Note> get all => List<Note>.unmodifiable(_notes);

  int get archivedCount => _notes.where((Note n) => n.archived && !n.trashed).length;

  int get trashCount => _notes.where((Note n) => n.trashed).length;

  int get activeCount => _notes.where((Note n) => !n.archived && !n.trashed).length;

  @override
  void clear() => _notes.clear();

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': 1,
        'notes': _notes.map((Note n) => n.toJson()).toList(),
      };

  @override
  void readJson(Map<String, dynamic> json) {
    _notes.addAll(jsonList(json['notes']).map(Note.fromJson));
    _sort();
  }

  @override
  void afterLoad() {
    final DateTime limit = DateTime.now().subtract(trashRetention);
    _notes.removeWhere((Note n) => n.trashedAt != null && n.trashedAt!.isBefore(limit));
  }

  void _sort() => _notes.sort((Note a, Note b) => b.createdAt.compareTo(a.createdAt));

  List<Note> visible(NotesView view, String query) {
    final String q = Fmt.normalizeArabic(query.trim());
    return _notes.where((Note n) {
      final bool inView = switch (view) {
        NotesView.notes => !n.archived && !n.trashed,
        NotesView.archive => n.archived && !n.trashed,
        NotesView.trash => n.trashed,
      };
      return inView && (q.isEmpty || n.searchText.contains(q));
    }).toList();
  }

  void add(Note note) {
    if (note.isEmpty) return;
    _notes.insert(0, note);
    changed();
  }

  /// يُستدعى بعد تعديل محتوى الملاحظة مباشرة.
  void touch(Note note) {
    note.updatedAt = DateTime.now();
    changed();
  }

  void togglePin(Note note) {
    note.pinned = !note.pinned;
    if (note.pinned) note.archived = false;
    touch(note);
  }

  void setColor(Note note, int colorIndex) {
    note.colorIndex = colorIndex;
    touch(note);
  }

  void setArchived(Note note, bool archived) {
    note.archived = archived;
    if (archived) note.pinned = false;
    touch(note);
  }

  void setChecklist(Note note, bool checklist) {
    note.convert(toChecklist: checklist);
    touch(note);
  }

  void moveToTrash(Note note) {
    note.trashedAt = DateTime.now();
    note.pinned = false;
    changed();
  }

  void restoreFromTrash(Note note) {
    note.trashedAt = null;
    changed();
  }

  void deleteForever(Note note) {
    _notes.remove(note);
    changed();
  }

  void emptyTrash() {
    _notes.removeWhere((Note n) => n.trashed);
    changed();
  }
}

/// ألوان الملاحظات (بدرجات Google Keep) للوضعين الفاتح والداكن.
class NoteColors {
  NoteColors._();

  static const List<String> names = <String>[
    'بلا لون', 'مرجاني', 'خوخي', 'رملي', 'نعناعي', 'مريمية', 'ضباب', 'عاصفة', 'غروب', 'زهري', 'طيني', 'طباشيري',
  ];

  static const List<Color> _light = <Color>[
    Color(0x00000000), Color(0xFFFAAFA8), Color(0xFFF39F76), Color(0xFFFFF8B8), Color(0xFFE2F6D3), Color(0xFFB4DDD3),
    Color(0xFFD4E4ED), Color(0xFFAECCDC), Color(0xFFD3BFDB), Color(0xFFF6E2DD), Color(0xFFE9E3D4), Color(0xFFEFEFF1),
  ];

  static const List<Color> _dark = <Color>[
    Color(0x00000000), Color(0xFF77172E), Color(0xFF692B17), Color(0xFF7C4A03), Color(0xFF264D3B), Color(0xFF0C625D),
    Color(0xFF256377), Color(0xFF284255), Color(0xFF472E5B), Color(0xFF6C394F), Color(0xFF4B443A), Color(0xFF232427),
  ];

  static int get count => _light.length;

  static Color of(BuildContext context, int index) {
    if (index <= 0 || index >= count) return context.palette.card;
    return context.isDark ? _dark[index] : _light[index];
  }

  /// لون النص فوق خلفية الملاحظة.
  static Color ink(BuildContext context, int index) {
    if (index <= 0 || context.isDark) return context.palette.textPrimary;
    return const Color(0xFF202124);
  }

  static Color muted(BuildContext context, int index) {
    if (index <= 0 || context.isDark) return context.palette.textSecondary;
    return const Color(0xFF3C4043);
  }
}

/// صف دوائر الألوان لاختيار لون الملاحظة (يظهر داخل البطاقة، لا في قائمة منبثقة).
class NoteColorPalette extends StatelessWidget {
  const NoteColorPalette({
    super.key,
    required this.selected,
    required this.onSelected,
    this.hasImage = false,
    this.onPickImage,
    this.onRemoveImage,
  });

  final int selected;
  final ValueChanged<int> onSelected;
  final bool hasImage;
  final VoidCallback? onPickImage;
  final VoidCallback? onRemoveImage;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: <Widget>[
        for (int i = 0; i < NoteColors.count; i++)
          Tooltip(
            message: NoteColors.names[i],
            child: InkResponse(
              onTap: () => onSelected(i),
              radius: 18,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == 0 ? palette.card : NoteColors.of(context, i),
                  border: Border.all(
                    color: i == selected ? context.colors.primary : palette.cardBorder,
                    width: i == selected ? 2.2 : 1.2,
                  ),
                ),
                child: i == 0
                    ? Icon(Icons.format_color_reset_outlined, size: 16, color: palette.textMuted)
                    : (i == selected ? Icon(Icons.check_rounded, size: 16, color: NoteColors.ink(context, i)) : null),
              ),
            ),
          ),
        if (onPickImage != null) ...<Widget>[
          const SizedBox(width: 6),
          Tooltip(
            message: hasImage ? 'تغيير صورة الخلفية' : 'صورة خلفية من الكمبيوتر',
            child: InkResponse(
              onTap: onPickImage,
              radius: 18,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.card,
                  border: Border.all(color: hasImage ? context.colors.primary : palette.cardBorder, width: hasImage ? 2.2 : 1.2),
                ),
                child: Icon(Icons.add_photo_alternate_outlined, size: 17, color: palette.textSecondary),
              ),
            ),
          ),
          if (hasImage && onRemoveImage != null)
            Tooltip(
              message: 'إزالة صورة الخلفية',
              child: InkResponse(
                onTap: onRemoveImage,
                radius: 18,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.card,
                    border: Border.all(color: palette.cardBorder, width: 1.2),
                  ),
                  child: Icon(Icons.hide_image_outlined, size: 17, color: palette.textSecondary),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// الصفحة
// -----------------------------------------------------------------------------

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  NotesView _view = NotesView.notes;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _viewLabel(NotesView v) => switch (v) {
        NotesView.notes => 'الملاحظات',
        NotesView.archive => 'الأرشيف',
        NotesView.trash => 'المحذوفات',
      };

  IconData _viewIcon(NotesView v) => switch (v) {
        NotesView.notes => Icons.lightbulb_outline_rounded,
        NotesView.archive => Icons.archive_outlined,
        NotesView.trash => Icons.delete_outline_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final NotesStore store = context.workspace.notes;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final AppPalette palette = context.palette;

    return StoreBuilder(
      stores: <Listenable>[store],
      builder: (BuildContext context) {
        final List<Note> notes = store.visible(_view, _query);
        final List<Note> pinned = _view == NotesView.notes ? notes.where((Note n) => n.pinned).toList() : <Note>[];
        final List<Note> others = _view == NotesView.notes ? notes.where((Note n) => !n.pinned).toList() : notes;
        final Widget search = DeskSearchField(
          controller: _search,
          hint: 'ابحث في الملاحظات',
          onChanged: (String v) => setState(() => _query = v),
          width: wide ? 460 : double.infinity,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DeskHeader(
              title: 'الملاحظات',
              subtitle: '${store.activeCount} ملاحظة · ${store.archivedCount} في الأرشيف',
              actions: wide ? <Widget>[search] : const <Widget>[],
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (!wide) ...<Widget>[search, const SizedBox(height: 10)],
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: SegmentedTabs<NotesView>(
                        values: NotesView.values,
                        selected: _view,
                        labelOf: _viewLabel,
                        iconOf: _viewIcon,
                        height: 42,
                        onChanged: (NotesView v) => setState(() => _view = v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double side = wide ? 28 : 12;
                  final double width = constraints.maxWidth - side * 2;
                  return CustomScrollView(
                    slivers: <Widget>[
                      if (_view == NotesView.notes)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(side, 6, side, 22),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 620),
                                child: NoteComposer(),
                              ),
                            ),
                          ),
                        ),
                      if (_view == NotesView.trash && notes.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(side, 4, side, 16),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              runSpacing: 8,
                              children: <Widget>[
                                Text(
                                  'تُحذف الملاحظات من سلة المحذوفات نهائياً بعد 7 أيام.',
                                  style: TextStyle(color: palette.textMuted, fontSize: 13.5),
                                ),
                                TextButton.icon(
                                  onPressed: () => _emptyTrash(store),
                                  icon: const Icon(Icons.delete_forever_outlined, size: 19),
                                  label: const Text('إفراغ السلة'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (notes.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 60),
                            child: _EmptyNotes(view: _view, searching: _query.trim().isNotEmpty),
                          ),
                        ),
                      if (pinned.isNotEmpty) ...<Widget>[
                        _NotesLabel(text: 'مثبّتة', side: side),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: side),
                            child: NotesMasonry(notes: pinned, width: width),
                          ),
                        ),
                      ],
                      if (others.isNotEmpty) ...<Widget>[
                        if (pinned.isNotEmpty) _NotesLabel(text: 'أخرى', side: side, top: 26),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: side),
                            child: NotesMasonry(notes: others, width: width),
                          ),
                        ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 60)),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _emptyTrash(NotesStore store) async {
    final bool ok = await confirmDialog(
      context,
      title: 'إفراغ سلة المحذوفات',
      message: 'ستُحذف كل الملاحظات الموجودة في السلة نهائياً، ولا يمكن استعادتها.',
      confirmLabel: 'حذف نهائي',
      destructive: true,
    );
    if (ok) store.emptyTrash();
  }
}

class _NotesLabel extends StatelessWidget {
  const _NotesLabel({required this.text, required this.side, this.top = 0});

  final String text;
  final double side;
  final double top;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(side + 6, top, side, 10),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: context.palette.textMuted,
          ),
        ),
      ),
    );
  }
}

class _EmptyNotes extends StatelessWidget {
  const _EmptyNotes({required this.view, required this.searching});

  final NotesView view;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final (IconData icon, String text) = searching
        ? (Icons.search_off_rounded, 'لا توجد ملاحظات مطابقة للبحث')
        : switch (view) {
            NotesView.notes => (Icons.lightbulb_outline_rounded, 'الملاحظات التي تكتبها تظهر هنا'),
            NotesView.archive => (Icons.archive_outlined, 'الملاحظات المؤرشفة تظهر هنا'),
            NotesView.trash => (Icons.delete_outline_rounded, 'لا توجد ملاحظات في سلة المحذوفات'),
          };
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 96, color: fade(palette.textMuted, 0.35)),
          const SizedBox(height: 14),
          Text(text, style: TextStyle(fontSize: 18, color: palette.textMuted)),
        ],
      ),
    );
  }
}

/// شبكة «حجرية» كشبكة Keep: أعمدة متساوية العرض، وكل بطاقة في أقصر عمود.
class NotesMasonry extends StatelessWidget {
  const NotesMasonry({super.key, required this.notes, required this.width});

  final List<Note> notes;
  final double width;

  static const double gap = 14;

  double _estimate(Note note, double cardWidth) {
    final double perLine = math.max(8, (cardWidth - 28) / 7.2);
    double lines(String text, int max) {
      double total = 0;
      for (final String line in text.split('\n')) {
        total += math.max(1, (line.length / perLine).ceil());
        if (total >= max) return max.toDouble();
      }
      return total;
    }

    final double title = note.title.trim().isEmpty ? 0 : lines(note.title, 3) * 23;
    final double body = note.checklist ? math.min(note.items.length, 9) * 30.0 : lines(note.body, 12) * 21;
    return 40 + title + body;
  }

  @override
  Widget build(BuildContext context) {
    final double minCard = width < 600 ? 150 : 232;
    final int columns = ((width + gap) / (minCard + gap)).floor().clamp(1, 6);
    final double cardWidth = (width - gap * (columns - 1)) / columns;
    final List<List<Note>> cols = List<List<Note>>.generate(columns, (_) => <Note>[]);
    final List<double> heights = List<double>.filled(columns, 0);
    for (final Note note in notes) {
      int target = 0;
      for (int i = 1; i < columns; i++) {
        if (heights[i] < heights[target] - 1) target = i;
      }
      cols[target].add(note);
      heights[target] += _estimate(note, cardWidth) + gap;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int c = 0; c < columns; c++) ...<Widget>[
          if (c > 0) const SizedBox(width: gap),
          SizedBox(
            width: cardWidth,
            child: Column(
              children: <Widget>[
                for (final Note note in cols[c])
                  Padding(
                    padding: const EdgeInsets.only(bottom: gap),
                    child: NoteCard(key: ValueKey<String>(note.id), note: note),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class NoteCard extends StatefulWidget {
  const NoteCard({super.key, required this.note});

  final Note note;

  @override
  State<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends State<NoteCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final Note note = widget.note;
    final NotesStore store = context.workspace.notes;
    final AppPalette palette = context.palette;
    final Color background = NoteColors.of(context, note.colorIndex);
    final Color ink = NoteColors.ink(context, note.colorIndex);
    final Color muted = NoteColors.muted(context, note.colorIndex);
    final bool showActions = _hover || MediaQuery.sizeOf(context).width < kDesktopBreakpoint;
    final List<NoteCheckItem> pending = note.items.where((NoteCheckItem i) => !i.done).toList();
    final int doneCount = note.items.length - pending.length;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: _hover ? fade(palette.textMuted, 0.55) : (note.colorIndex == 0 ? palette.cardBorder : background),
          ),
        ),
        elevation: _hover ? 3 : 0,
        shadowColor: palette.shadow,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(image: appImageDecoration(note.imagePath, background.withValues(alpha: 0.55))),
          child: InkWell(
          onTap: () => openNoteEditor(context, note),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: note.title.trim().isEmpty
                          ? const SizedBox(height: 4)
                          : Padding(
                              padding: const EdgeInsets.only(top: 4, bottom: 6),
                              child: Text(
                                note.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: ink, height: 1.35),
                              ),
                            ),
                    ),
                    if (!note.trashed)
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: showActions || note.pinned ? 1 : 0,
                        child: IconButton(
                          tooltip: note.pinned ? 'إلغاء التثبيت' : 'تثبيت',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(note.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 19, color: muted),
                          onPressed: () => store.togglePin(note),
                        ),
                      ),
                  ],
                ),
                if (!note.checklist && note.body.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Text(
                      note.body,
                      maxLines: 12,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: ink, height: 1.5),
                    ),
                  ),
                if (note.checklist) ...<Widget>[
                  for (final NoteCheckItem item in pending.take(8))
                    _CheckPreview(item: item, ink: ink, muted: muted, onToggle: () {
                      item.done = !item.done;
                      store.touch(note);
                    }),
                  if (pending.length > 8)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4, top: 2),
                      child: Text('…و${pending.length - 8} عناصر أخرى', style: TextStyle(fontSize: 12.5, color: muted)),
                    ),
                  if (doneCount > 0)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
                      child: Text('+ $doneCount عناصر محددة', style: TextStyle(fontSize: 12.5, color: muted)),
                    ),
                ],
                if (note.table != null) NoteTablePreview(table: note.table!, ink: ink, muted: muted, background: background),
                const SizedBox(height: 4),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: showActions ? 1 : 0,
                  child: IgnorePointer(
                    ignoring: !showActions,
                    child: Row(
                      children: <Widget>[
                        if (note.trashed) ...<Widget>[
                          _CardAction(
                            icon: Icons.restore_from_trash_outlined,
                            tooltip: 'استعادة',
                            color: muted,
                            onTap: () => store.restoreFromTrash(note),
                          ),
                          _CardAction(
                            icon: Icons.delete_forever_outlined,
                            tooltip: 'حذف نهائي',
                            color: muted,
                            onTap: () => _deleteForever(context, store, note),
                          ),
                        ] else ...<Widget>[
                          _CardColorAction(note: note, color: muted),
                          _CardAction(
                            icon: note.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
                            tooltip: note.archived ? 'إلغاء الأرشفة' : 'أرشفة',
                            color: muted,
                            onTap: () => _archive(context, store, note),
                          ),
                          _CardAction(
                            icon: Icons.delete_outline_rounded,
                            tooltip: 'حذف',
                            color: muted,
                            onTap: () => trashNote(context, note),
                          ),
                        ],
                      ],
                    ),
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

  void _archive(BuildContext context, NotesStore store, Note note) {
    final bool archive = !note.archived;
    store.setArchived(note, archive);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
      content: Text(archive ? 'نُقلت الملاحظة إلى الأرشيف' : 'أُعيدت الملاحظة من الأرشيف'),
      action: SnackBarAction(label: 'تراجع', onPressed: () => store.setArchived(note, !archive)),
    ));
  }

  Future<void> _deleteForever(BuildContext context, NotesStore store, Note note) async {
    final bool ok = await confirmDialog(
      context,
      title: 'حذف نهائي',
      message: 'ستُحذف هذه الملاحظة نهائياً ولا يمكن استعادتها.',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (ok) store.deleteForever(note);
  }
}

/// ينقل الملاحظة إلى سلة المحذوفات مع زر «تراجع».
void trashNote(BuildContext context, Note note) {
  final NotesStore store = context.workspace.notes;
  store.moveToTrash(note);
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
    content: const Text('نُقلت الملاحظة إلى سلة المحذوفات'),
    action: SnackBarAction(label: 'تراجع', onPressed: () => store.restoreFromTrash(note)),
  ));
}

class _CheckPreview extends StatelessWidget {
  const _CheckPreview({required this.item, required this.ink, required this.muted, required this.onToggle});

  final NoteCheckItem item;
  final Color ink;
  final Color muted;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkResponse(
          onTap: onToggle,
          radius: 16,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.check_box_outline_blank_rounded, size: 18, color: muted),
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3, bottom: 3),
            child: Text(
              item.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: ink, height: 1.4),
            ),
          ),
        ),
      ],
    );
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({required this.icon, required this.tooltip, required this.color, required this.onTap});

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 19,
      icon: Icon(icon, color: color),
      onPressed: onTap,
    );
  }
}

class _CardColorAction extends StatelessWidget {
  const _CardColorAction({required this.note, required this.color});

  final Note note;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final NotesStore store = context.workspace.notes;
    return PopupMenuButton<int>(
      tooltip: 'لون الخلفية',
      icon: Icon(Icons.palette_outlined, size: 19, color: color),
      padding: EdgeInsets.zero,
      onSelected: (int index) => store.setColor(note, index),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
        for (int i = 0; i < NoteColors.count; i++)
          PopupMenuItem<int>(
            value: i,
            height: 40,
            child: Row(
              children: <Widget>[
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: NoteColors.of(context, i),
                    border: Border.all(color: context.palette.cardBorder),
                  ),
                  child: i == note.colorIndex ? Icon(Icons.check_rounded, size: 15, color: NoteColors.ink(context, i)) : null,
                ),
                const SizedBox(width: 12),
                Text(NoteColors.names[i]),
              ],
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// كتابة ملاحظة جديدة («اكتب ملاحظة...»)
// -----------------------------------------------------------------------------

class NoteComposer extends StatefulWidget {
  const NoteComposer({super.key});

  @override
  State<NoteComposer> createState() => _NoteComposerState();
}

class _NoteComposerState extends State<NoteComposer> {
  bool _open = false;
  bool _showColors = false;
  Note _draft = Note();
  final TextEditingController _title = TextEditingController();
  final TextEditingController _body = TextEditingController();
  final FocusNode _bodyFocus = FocusNode();

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _start({bool checklist = false}) {
    setState(() {
      _draft = Note(checklist: checklist, items: checklist ? <NoteCheckItem>[NoteCheckItem()] : null);
      _open = true;
      _showColors = false;
    });
    if (!checklist) WidgetsBinding.instance.addPostFrameCallback((_) => _bodyFocus.requestFocus());
  }

  Future<void> _newTableNote() async {
    final NotesStore store = context.workspace.notes;
    final NoteTable? table = await askNewTable(context);
    if (table == null || !mounted) return;
    final Note note = Note(table: table);
    store.add(note);
    await openNoteEditor(context, note);
  }

  void _close() {
    if (!_open) return;
    _draft
      ..title = _title.text.trim()
      ..body = _body.text.trimRight();
    _draft.items.removeWhere((NoteCheckItem i) => i.text.trim().isEmpty);
    if (!_draft.isEmpty) {
      context.workspace.notes.add(_draft);
    } else {
      deleteAppImage(_draft.imagePath);
    }
    _title.clear();
    _body.clear();
    setState(() {
      _open = false;
      _showColors = false;
      _draft = Note();
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    if (!_open) {
      return Material(
        color: palette.card,
        elevation: 2,
        shadowColor: palette.shadow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: palette.cardBorder)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _start,
          child: SizedBox(
            height: 50,
            child: Row(
              children: <Widget>[
                const SizedBox(width: 18),
                Expanded(
                  child: Text('اكتب ملاحظة...', style: TextStyle(fontSize: 15, color: palette.textMuted, fontWeight: FontWeight.w500)),
                ),
                IconButton(
                  tooltip: 'قائمة جديدة',
                  icon: Icon(Icons.check_box_outlined, color: palette.textMuted),
                  onPressed: () => _start(checklist: true),
                ),
                IconButton(
                  tooltip: 'ملاحظة بجدول',
                  icon: Icon(Icons.table_chart_outlined, color: palette.textMuted),
                  onPressed: _newTableNote,
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      );
    }

    final Color background = NoteColors.of(context, _draft.colorIndex);
    final Color ink = NoteColors.ink(context, _draft.colorIndex);
    final Color muted = NoteColors.muted(context, _draft.colorIndex);
    return TapRegion(
      onTapOutside: (_) => _close(),
      child: Material(
        color: background,
        elevation: 6,
        shadowColor: palette.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: _draft.colorIndex == 0 ? palette.cardBorder : background),
        ),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(image: appImageDecoration(_draft.imagePath, background.withValues(alpha: 0.55))),
          child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _title,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
                      decoration: InputDecoration(
                        hintText: 'العنوان',
                        hintStyle: TextStyle(color: muted),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _draft.pinned ? 'إلغاء التثبيت' : 'تثبيت',
                    icon: Icon(_draft.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: muted, size: 20),
                    onPressed: () => setState(() => _draft.pinned = !_draft.pinned),
                  ),
                ],
              ),
              if (_draft.checklist)
                ChecklistEditor(
                  items: _draft.items,
                  ink: ink,
                  muted: muted,
                  autofocusFirst: true,
                  onChanged: () => setState(() {}),
                )
              else
                TextField(
                  controller: _body,
                  focusNode: _bodyFocus,
                  minLines: 2,
                  maxLines: 14,
                  keyboardType: TextInputType.multiline,
                  style: TextStyle(fontSize: 14.5, color: ink, height: 1.5),
                  decoration: InputDecoration(
                    hintText: 'اكتب ملاحظة...',
                    hintStyle: TextStyle(color: muted),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                  ),
                ),
              if (_showColors)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: NoteColorPalette(
                    selected: _draft.colorIndex,
                    onSelected: (int i) => setState(() => _draft.colorIndex = i),
                    hasImage: _draft.imagePath != null,
                    onPickImage: () async {
                      final String? path = await pickImageToAppFolder('notes', 'note');
                      if (path != null && mounted) {
                        deleteAppImage(_draft.imagePath);
                        setState(() => _draft.imagePath = path);
                      }
                    },
                    onRemoveImage: () => setState(() {
                      deleteAppImage(_draft.imagePath);
                      _draft.imagePath = null;
                    }),
                  ),
                ),
              Row(
                children: <Widget>[
                  IconButton(
                    tooltip: 'لون الخلفية',
                    icon: Icon(Icons.palette_outlined, color: muted, size: 20),
                    onPressed: () => setState(() => _showColors = !_showColors),
                  ),
                  IconButton(
                    tooltip: _draft.checklist ? 'نص عادي' : 'قائمة مهام',
                    icon: Icon(_draft.checklist ? Icons.notes_rounded : Icons.check_box_outlined, color: muted, size: 20),
                    onPressed: () => setState(() {
                      _draft.body = _body.text;
                      _draft.convert(toChecklist: !_draft.checklist);
                      _body.text = _draft.body;
                      if (_draft.checklist && _draft.items.isEmpty) _draft.items.add(NoteCheckItem());
                    }),
                  ),
                  const Spacer(),
                  TextButton(onPressed: _close, child: Text('إغلاق', style: TextStyle(color: ink, fontWeight: FontWeight.w600))),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// تعديل ملاحظة
// -----------------------------------------------------------------------------

Future<void> openNoteEditor(BuildContext context, Note note) async {
  final NotesStore store = context.workspace.notes;
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => NoteEditorDialog(note: note),
  );
  if (!note.trashed && note.isEmpty) {
    store.deleteForever(note);
  } else {
    note.items.removeWhere((NoteCheckItem i) => i.text.trim().isEmpty);
    store.changed();
  }
}

class NoteEditorDialog extends StatefulWidget {
  const NoteEditorDialog({super.key, required this.note});

  final Note note;

  @override
  State<NoteEditorDialog> createState() => _NoteEditorDialogState();
}

class _NoteEditorDialogState extends State<NoteEditorDialog> {
  late final TextEditingController _title = TextEditingController(text: widget.note.title);
  late final TextEditingController _body = TextEditingController(text: widget.note.body);
  bool _showColors = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Note note = widget.note;
    final NotesStore store = context.workspace.notes;
    final AppPalette palette = context.palette;
    final Color background = NoteColors.of(context, note.colorIndex);
    final Color ink = NoteColors.ink(context, note.colorIndex);
    final Color muted = NoteColors.muted(context, note.colorIndex);
    final bool readOnly = note.trashed;
    final Size size = MediaQuery.sizeOf(context);

    InputDecoration plain(String hint) => InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: muted),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          filled: false,
          isDense: true,
        );

    return Dialog(
      backgroundColor: background,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: note.colorIndex == 0 ? palette.cardBorder : background),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: note.table != null ? 1100 : 620, maxHeight: size.height * 0.88),
        child: DecoratedBox(
          decoration: BoxDecoration(image: appImageDecoration(note.imagePath, background.withValues(alpha: 0.55))),
          child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _title,
                      enabled: !readOnly,
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: ink),
                      decoration: plain('العنوان'),
                      onChanged: (String v) {
                        note.title = v;
                        store.touch(note);
                      },
                    ),
                  ),
                  if (!readOnly)
                    IconButton(
                      tooltip: note.pinned ? 'إلغاء التثبيت' : 'تثبيت',
                      icon: Icon(note.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: muted),
                      onPressed: () => setState(() => store.togglePin(note)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                  note.checklist
                      ? ChecklistEditor(
                          items: note.items,
                          ink: ink,
                          muted: muted,
                          readOnly: readOnly,
                          onChanged: () {
                            store.touch(note);
                            setState(() {});
                          },
                        )
                      : TextField(
                          controller: _body,
                          enabled: !readOnly,
                          autofocus: !readOnly && note.title.isNotEmpty,
                          minLines: 3,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          style: TextStyle(fontSize: 15, color: ink, height: 1.6),
                          decoration: plain('اكتب ملاحظة...'),
                          onChanged: (String v) {
                            note.body = v;
                            store.touch(note);
                          },
                        ),
                      if (note.table != null) ...<Widget>[
                        const SizedBox(height: 12),
                        NoteTableEditor(
                          table: note.table!,
                          background: background,
                          ink: ink,
                          muted: muted,
                          readOnly: readOnly,
                          onChanged: () => store.touch(note),
                          onDelete: () async {
                            final bool ok = await confirmDialog(
                              context,
                              title: 'حذف الجدول',
                              message: 'سيُحذف الجدول بكل محتواه من هذه الملاحظة.',
                              confirmLabel: 'حذف',
                              destructive: true,
                            );
                            if (ok) setState(() {
                              note.table = null;
                              store.touch(note);
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_showColors && !readOnly)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: NoteColorPalette(
                    selected: note.colorIndex,
                    onSelected: (int i) => setState(() => store.setColor(note, i)),
                    hasImage: note.imagePath != null,
                    onPickImage: () async {
                      final String? path = await pickImageToAppFolder('notes', 'note');
                      if (path != null && mounted) {
                        deleteAppImage(note.imagePath);
                        setState(() => note.imagePath = path);
                        store.touch(note);
                      }
                    },
                    onRemoveImage: () {
                      deleteAppImage(note.imagePath);
                      setState(() => note.imagePath = null);
                      store.touch(note);
                    },
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  if (readOnly) ...<Widget>[
                    TextButton.icon(
                      onPressed: () {
                        store.restoreFromTrash(note);
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.restore_from_trash_outlined, size: 19),
                      label: const Text('استعادة'),
                    ),
                  ] else ...<Widget>[
                    IconButton(
                      tooltip: 'لون الخلفية',
                      icon: Icon(Icons.palette_outlined, color: muted, size: 20),
                      onPressed: () => setState(() => _showColors = !_showColors),
                    ),
                    IconButton(
                      tooltip: note.checklist ? 'تحويل إلى نص' : 'تحويل إلى قائمة مهام',
                      icon: Icon(note.checklist ? Icons.notes_rounded : Icons.check_box_outlined, color: muted, size: 20),
                      onPressed: () => setState(() {
                        store.setChecklist(note, !note.checklist);
                        _body.text = note.body;
                        if (note.checklist && note.items.isEmpty) note.items.add(NoteCheckItem());
                      }),
                    ),
                    if (note.table == null)
                      IconButton(
                        tooltip: 'إدراج جدول',
                        icon: Icon(Icons.table_chart_outlined, color: muted, size: 20),
                        onPressed: () async {
                          final NoteTable? table = await askNewTable(context);
                          if (table != null) setState(() {
                            note.table = table;
                            store.touch(note);
                          });
                        },
                      ),
                    IconButton(
                      tooltip: note.archived ? 'إلغاء الأرشفة' : 'أرشفة',
                      icon: Icon(note.archived ? Icons.unarchive_outlined : Icons.archive_outlined, color: muted, size: 20),
                      onPressed: () {
                        store.setArchived(note, !note.archived);
                        Navigator.of(context).pop();
                      },
                    ),
                    IconButton(
                      tooltip: 'حذف',
                      icon: Icon(Icons.delete_outline_rounded, color: muted, size: 20),
                      onPressed: () {
                        Navigator.of(context).pop();
                        trashNote(context, note);
                      },
                    ),
                  ],
                  const Spacer(),
                  Flexible(
                    child: Text(
                      'آخر تعديل ${AppDates.relativeDay(note.updatedAt)} ${AppDates.time(note.updatedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('إغلاق', style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// محرر قائمة المهام داخل الملاحظة: العناصر المحددة تنزل إلى أسفل كما في Keep.
class ChecklistEditor extends StatefulWidget {
  const ChecklistEditor({
    super.key,
    required this.items,
    required this.onChanged,
    required this.ink,
    required this.muted,
    this.readOnly = false,
    this.autofocusFirst = false,
  });

  final List<NoteCheckItem> items;
  final VoidCallback onChanged;
  final Color ink;
  final Color muted;
  final bool readOnly;
  final bool autofocusFirst;

  @override
  State<ChecklistEditor> createState() => _ChecklistEditorState();
}

class _ChecklistEditorState extends State<ChecklistEditor> {
  final Map<String, TextEditingController> _controllers = <String, TextEditingController>{};
  final Map<String, FocusNode> _focus = <String, FocusNode>{};
  bool _showDone = true;

  @override
  void dispose() {
    for (final TextEditingController c in _controllers.values) {
      c.dispose();
    }
    for (final FocusNode f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(NoteCheckItem item) =>
      _controllers.putIfAbsent(item.id, () => TextEditingController(text: item.text));

  FocusNode _focusFor(NoteCheckItem item) => _focus.putIfAbsent(item.id, () => FocusNode());

  void _addAfter(NoteCheckItem? after) {
    final NoteCheckItem item = NoteCheckItem();
    final int index = after == null ? widget.items.where((NoteCheckItem i) => !i.done).length : widget.items.indexOf(after) + 1;
    widget.items.insert(index.clamp(0, widget.items.length), item);
    widget.onChanged();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusFor(item).requestFocus());
  }

  void _remove(NoteCheckItem item) {
    widget.items.remove(item);
    _controllers.remove(item.id)?.dispose();
    _focus.remove(item.id)?.dispose();
    widget.onChanged();
    setState(() {});
  }

  Widget _row(NoteCheckItem item, {bool autofocus = false}) {
    final TextStyle style = TextStyle(
      fontSize: 14.5,
      height: 1.45,
      color: item.done ? widget.muted : widget.ink,
      decoration: item.done ? TextDecoration.lineThrough : null,
      decorationColor: widget.muted,
    );
    return Row(
      children: <Widget>[
        Checkbox(
          value: item.done,
          visualDensity: VisualDensity.compact,
          side: BorderSide(color: widget.muted, width: 1.6),
          onChanged: widget.readOnly
              ? null
              : (bool? v) {
                  item.done = v ?? false;
                  widget.onChanged();
                  setState(() {});
                },
        ),
        Expanded(
          child: TextField(
            controller: _controllerFor(item),
            focusNode: _focusFor(item),
            enabled: !widget.readOnly,
            autofocus: autofocus,
            style: style,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: 'عنصر في القائمة',
              hintStyle: TextStyle(color: widget.muted),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              isDense: true,
            ),
            onChanged: (String v) {
              item.text = v;
              widget.onChanged();
            },
            onSubmitted: (_) => _addAfter(item),
          ),
        ),
        if (!widget.readOnly)
          IconButton(
            tooltip: 'حذف العنصر',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: Icon(Icons.close_rounded, color: widget.muted),
            onPressed: () => _remove(item),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<NoteCheckItem> pending = widget.items.where((NoteCheckItem i) => !i.done).toList();
    final List<NoteCheckItem> done = widget.items.where((NoteCheckItem i) => i.done).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < pending.length; i++) _row(pending[i], autofocus: widget.autofocusFirst && i == 0),
        if (!widget.readOnly)
          InkWell(
            onTap: () => _addAfter(null),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
              child: Row(
                children: <Widget>[
                  Icon(Icons.add_rounded, size: 20, color: widget.muted),
                  const SizedBox(width: 12),
                  Text('عنصر جديد', style: TextStyle(color: widget.muted, fontSize: 14.5)),
                ],
              ),
            ),
          ),
        if (done.isNotEmpty) ...<Widget>[
          Divider(color: fade(widget.muted, 0.3), height: 14),
          InkWell(
            onTap: () => setState(() => _showDone = !_showDone),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              child: Row(
                children: <Widget>[
                  Icon(_showDone ? Icons.expand_more_rounded : Icons.chevron_left_rounded, size: 20, color: widget.muted),
                  const SizedBox(width: 6),
                  Text('${done.length} عناصر محددة', style: TextStyle(color: widget.muted, fontSize: 13.5)),
                ],
              ),
            ),
          ),
          if (_showDone)
            for (final NoteCheckItem item in done) _row(item),
        ],
      ],
    );
  }
}
