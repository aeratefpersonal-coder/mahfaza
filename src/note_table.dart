part of '../main.dart';

// -----------------------------------------------------------------------------
// notes/note_table.dart — جداول داخل الملاحظات (بأسلوب Word وExcel)
// - عدد صفوف وأعمدة يحدده المستخدم، وعرض لكل عمود وارتفاع لكل صف.
// - تنسيق كل خلية: حجم الخط، عريض/مائل/تحته خط، المحاذاة، لون الكلام ولون الخلية.
// - تحديد أكثر من خلية أفقياً ورأسياً: بالسحب بالماوس، أو Shift+ضغطة، أو «وضع التحديد» على الهاتف.
// - على التحديد: تنسيق، مسح المحتوى، حذف الصفوف أو الأعمدة، دمج الخلايا وإلغاء الدمج.
// -----------------------------------------------------------------------------

class NoteTableCell {
  NoteTableCell({
    this.text = '',
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.fontSize = 14,
    this.align = 0,
    this.color,
    this.fill,
    this.rowSpan = 1,
    this.colSpan = 1,
  });

  factory NoteTableCell.fromJson(Map<String, dynamic> json) => NoteTableCell(
        text: jsonString(json['t']),
        bold: jsonBool(json['b']),
        italic: jsonBool(json['i']),
        underline: jsonBool(json['u']),
        fontSize: jsonDouble(json['s'], 14).clamp(8, 48),
        align: jsonInt(json['a']).clamp(0, 2),
        color: json['c'] is int ? json['c'] as int : null,
        fill: json['f'] is int ? json['f'] as int : null,
        rowSpan: math.max(1, jsonInt(json['rs'], 1)),
        colSpan: math.max(1, jsonInt(json['cs'], 1)),
      );

  String text;
  bool bold;
  bool italic;
  bool underline;
  double fontSize;

  /// 0 = بداية السطر، 1 = وسط، 2 = نهاية السطر.
  int align;

  /// لون الكلام (ARGB) — null يعني لون الملاحظة.
  int? color;

  /// لون الخلية (ARGB) — null يعني بلا لون.
  int? fill;

  /// امتداد الخلية المدموجة (الخلية العليا في البداية تحمل الامتداد، والباقي مغطّى).
  int rowSpan;
  int colSpan;

  bool get merged => rowSpan > 1 || colSpan > 1;

  TextAlign get textAlign => const <TextAlign>[TextAlign.start, TextAlign.center, TextAlign.end][align];

  NoteTableCell copyStyle() => NoteTableCell(
        bold: bold,
        italic: italic,
        underline: underline,
        fontSize: fontSize,
        align: align,
        color: color,
        fill: fill,
      );

  TextStyle style(Color ink) => TextStyle(
        fontSize: fontSize,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        decoration: underline ? TextDecoration.underline : TextDecoration.none,
        color: color == null ? ink : Color(color!),
        height: 1.35,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': text,
        if (bold) 'b': true,
        if (italic) 'i': true,
        if (underline) 'u': true,
        if (fontSize != 14) 's': fontSize,
        if (align != 0) 'a': align,
        if (color != null) 'c': color,
        if (fill != null) 'f': fill,
        if (rowSpan > 1) 'rs': rowSpan,
        if (colSpan > 1) 'cs': colSpan,
      };
}

/// نطاق مستطيل من الخلايا (شامل للطرفين).
class CellRange {
  const CellRange(this.r0, this.c0, this.r1, this.c1);

  factory CellRange.of(int ra, int ca, int rb, int cb) =>
      CellRange(math.min(ra, rb), math.min(ca, cb), math.max(ra, rb), math.max(ca, cb));

  final int r0, c0, r1, c1;

  int get rows => r1 - r0 + 1;
  int get cols => c1 - c0 + 1;
  bool get single => r0 == r1 && c0 == c1;
  bool contains(int r, int c) => r >= r0 && r <= r1 && c >= c0 && c <= c1;
  bool intersects(CellRange o) => !(o.r1 < r0 || o.r0 > r1 || o.c1 < c0 || o.c0 > c1);

  @override
  bool operator ==(Object other) => other is CellRange && other.r0 == r0 && other.c0 == c0 && other.r1 == r1 && other.c1 == c1;

  @override
  int get hashCode => Object.hash(r0, c0, r1, c1);
}

class NoteTable {
  NoteTable({
    required this.cells,
    required this.colWidths,
    required this.rowHeights,
    this.header = true,
    this.imagePath,
  });

  factory NoteTable.create(int rows, int cols) => NoteTable(
        cells: List<List<NoteTableCell>>.generate(
          rows,
          (int r) => List<NoteTableCell>.generate(cols, (_) => NoteTableCell(bold: r == 0, align: r == 0 ? 1 : 0)),
        ),
        colWidths: List<double>.filled(cols, 140),
        rowHeights: List<double>.filled(rows, 40),
      );

  factory NoteTable.fromJson(Map<String, dynamic> json) {
    final List<List<NoteTableCell>> cells = jsonList(json['cells'])
        .map((Map<String, dynamic> row) => jsonList(row['r']).map(NoteTableCell.fromJson).toList())
        .where((List<NoteTableCell> r) => r.isNotEmpty)
        .toList();
    if (cells.isEmpty) return NoteTable.create(3, 3);
    final int cols = cells.map((List<NoteTableCell> r) => r.length).reduce(math.max);
    for (final List<NoteTableCell> r in cells) {
      while (r.length < cols) {
        r.add(NoteTableCell());
      }
    }
    List<double> nums(Object? v, int n, double def, double lo, double hi) {
      final List<double> out = (v is List ? v : const <dynamic>[])
          .map((dynamic x) => x is num ? x.toDouble().clamp(lo, hi) : def)
          .toList();
      while (out.length < n) {
        out.add(def);
      }
      return out.take(n).toList();
    }

    // جداول الإصدار السابق كانت بارتفاع واحد لكل الصفوف (h).
    final double oldHeight = jsonDouble(json['h'], 40).clamp(28, 400);
    final NoteTable t = NoteTable(
      cells: cells,
      colWidths: nums(json['w'], cols, 140, 48, 800),
      rowHeights: nums(json['hs'], cells.length, oldHeight, 28, 400),
      header: json['header'] is bool ? json['header'] as bool : true,
      imagePath: json['image'] is String ? json['image'] as String : null,
    );
    t._sanitizeSpans();
    return t;
  }

  List<List<NoteTableCell>> cells;
  List<double> colWidths;
  List<double> rowHeights;
  bool header;

  /// صورة خلفية للجدول (نسخة داخل مجلد بيانات البرنامج).
  String? imagePath;

  int get rows => cells.length;
  int get cols => cells.isEmpty ? 0 : cells.first.length;

  double get width => colWidths.fold<double>(0, (double s, double w) => s + w);
  double get height => rowHeights.fold<double>(0, (double s, double h) => s + h);

  String get plainText => cells.map((List<NoteTableCell> r) => r.map((NoteTableCell c) => c.text).join('\t')).join('\n');

  bool get isBlank => cells.every((List<NoteTableCell> r) => r.every((NoteTableCell c) => c.text.trim().isEmpty));

  // ---------------------------------------------------------------------------
  // الدمج
  // ---------------------------------------------------------------------------

  /// كل الخلايا المدموجة كنطاقات.
  List<CellRange> get merges => <CellRange>[
        for (int r = 0; r < rows; r++)
          for (int c = 0; c < cols; c++)
            if (cells[r][c].merged) CellRange(r, c, r + cells[r][c].rowSpan - 1, c + cells[r][c].colSpan - 1),
      ];

  /// خريطة: لكل خلية مغطاة بدمج → موضع الخلية الحاملة للدمج.
  Map<int, (int, int)> coverMap() {
    final Map<int, (int, int)> out = <int, (int, int)>{};
    for (final CellRange m in merges) {
      for (int r = m.r0; r <= m.r1; r++) {
        for (int c = m.c0; c <= m.c1; c++) {
          if (r != m.r0 || c != m.c0) out[r * 1000 + c] = (m.r0, m.c0);
        }
      }
    }
    return out;
  }

  /// يوسّع النطاق حتى يشمل أي خلية مدموجة يقطعها.
  CellRange expand(CellRange range) {
    CellRange r = range;
    bool changed = true;
    final List<CellRange> ms = merges;
    while (changed) {
      changed = false;
      for (final CellRange m in ms) {
        if (r.intersects(m) && !(r.contains(m.r0, m.c0) && r.contains(m.r1, m.c1))) {
          r = CellRange(math.min(r.r0, m.r0), math.min(r.c0, m.c0), math.max(r.r1, m.r1), math.max(r.c1, m.c1));
          changed = true;
        }
      }
    }
    return r;
  }

  void _unmergeWhere(bool Function(CellRange m) test) {
    for (final CellRange m in merges) {
      if (test(m)) {
        cells[m.r0][m.c0]
          ..rowSpan = 1
          ..colSpan = 1;
      }
    }
  }

  /// يدمج النطاق في خلية واحدة، ويجمع كلام الخلايا فيها.
  void merge(CellRange range) {
    final CellRange r = expand(range);
    if (r.single) return;
    _unmergeWhere(r.intersects);
    final List<String> texts = <String>[];
    for (int i = r.r0; i <= r.r1; i++) {
      for (int j = r.c0; j <= r.c1; j++) {
        final String t = cells[i][j].text.trim();
        if (t.isNotEmpty) texts.add(t);
        if (i != r.r0 || j != r.c0) cells[i][j].text = '';
      }
    }
    cells[r.r0][r.c0]
      ..text = texts.join(' ')
      ..rowSpan = r.rows
      ..colSpan = r.cols;
  }

  void unmerge(CellRange range) => _unmergeWhere(range.intersects);

  bool hasMergeIn(CellRange range) => merges.any(range.intersects);

  void _sanitizeSpans() {
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final NoteTableCell cell = cells[r][c];
        cell
          ..rowSpan = cell.rowSpan.clamp(1, rows - r)
          ..colSpan = cell.colSpan.clamp(1, cols - c);
      }
    }
    // دمج داخل دمج آخر (بيانات تالفة) يُلغى.
    final Map<int, (int, int)> covered = coverMap();
    for (final int key in covered.keys) {
      final NoteTableCell cell = cells[key ~/ 1000][key % 1000];
      cell
        ..rowSpan = 1
        ..colSpan = 1;
    }
  }

  // ---------------------------------------------------------------------------
  // الصفوف والأعمدة
  // ---------------------------------------------------------------------------

  void insertRow(int at) {
    at = at.clamp(0, rows);
    // صف يُدرج داخل دمج يلغي ذلك الدمج.
    _unmergeWhere((CellRange m) => m.r0 < at && m.r1 >= at);
    final List<NoteTableCell> template = cells[math.min(math.max(at - 1, 0), rows - 1)];
    cells.insert(at, <NoteTableCell>[for (final NoteTableCell c in template) c.copyStyle()..bold = c.bold && at == 0]);
    rowHeights.insert(at, rowHeights[math.min(math.max(at - 1, 0), rowHeights.length - 1)]);
  }

  void insertCol(int at) {
    at = at.clamp(0, cols);
    _unmergeWhere((CellRange m) => m.c0 < at && m.c1 >= at);
    for (final List<NoteTableCell> r in cells) {
      r.insert(at, r[math.min(math.max(at - 1, 0), r.length - 1)].copyStyle());
    }
    colWidths.insert(at, colWidths[math.min(math.max(at - 1, 0), colWidths.length - 1)]);
  }

  /// يحذف الصفوف من [from] إلى [to] (شامل). يبقى صف واحد على الأقل.
  void removeRows(int from, int to) {
    final int n = to - from + 1;
    if (n <= 0 || rows - n < 1) return;
    _unmergeWhere((CellRange m) => m.r1 >= from && m.r0 <= to);
    cells.removeRange(from, to + 1);
    rowHeights.removeRange(from, to + 1);
  }

  void removeCols(int from, int to) {
    final int n = to - from + 1;
    if (n <= 0 || cols - n < 1) return;
    _unmergeWhere((CellRange m) => m.c1 >= from && m.c0 <= to);
    for (final List<NoteTableCell> r in cells) {
      r.removeRange(from, to + 1);
    }
    colWidths.removeRange(from, to + 1);
  }

  /// يغيّر عدد الصفوف والأعمدة من النهاية، مع الحفاظ على المحتوى الموجود.
  void resize(int newRows, int newCols) {
    newRows = newRows.clamp(1, 200);
    newCols = newCols.clamp(1, 40);
    while (rows < newRows) {
      insertRow(rows);
    }
    if (rows > newRows) removeRows(newRows, rows - 1);
    while (cols < newCols) {
      insertCol(cols);
    }
    if (cols > newCols) removeCols(newCols, cols - 1);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'cells': <Map<String, dynamic>>[
          for (final List<NoteTableCell> r in cells) <String, dynamic>{'r': r.map((NoteTableCell c) => c.toJson()).toList()},
        ],
        'w': colWidths,
        'hs': rowHeights,
        'header': header,
        if (imagePath != null) 'image': imagePath,
      };
}

/// نافذة «إدراج جدول»: عدد الصفوف والأعمدة.
Future<NoteTable?> askNewTable(BuildContext context) {
  int rows = 3, cols = 3;
  return showDialog<NoteTable>(
    context: context,
    builder: (BuildContext dialogContext) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setLocal) {
        final AppPalette palette = context.palette;
        Widget stepper(String label, int value, int max, ValueChanged<int> onChanged) => Row(
              children: <Widget>[
                Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary))),
                IconButton(
                  tooltip: 'أقل',
                  onPressed: value > 1 ? () => onChanged(value - 1) : null,
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                SizedBox(
                  width: 36,
                  child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  tooltip: 'أكثر',
                  onPressed: value < max ? () => onChanged(value + 1) : null,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ],
            );
        return AlertDialog(
          title: const Text('إدراج جدول'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                stepper('عدد الصفوف', rows, 100, (int v) => setLocal(() => rows = v)),
                stepper('عدد الأعمدة', cols, 26, (int v) => setLocal(() => cols = v)),
                const SizedBox(height: 12),
                // معاينة صغيرة لشكل الجدول
                Center(
                  child: Column(
                    children: <Widget>[
                      for (int r = 0; r < math.min(rows, 8); r++)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            for (int c = 0; c < math.min(cols, 10); c++)
                              Container(
                                width: 18,
                                height: 14,
                                margin: const EdgeInsets.all(1),
                                decoration: BoxDecoration(
                                  color: r == 0 ? fade(context.brand, 0.35) : fade(context.brand, 0.12),
                                  borderRadius: BorderRadius.circular(2),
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
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(NoteTable.create(rows, cols)),
              child: const Text('إدراج'),
            ),
          ],
        );
      },
    ),
  );
}


/// محرر الجدول: شريط أدوات للتنسيق والتحديد والدمج، وتحته الجدول نفسه.
class NoteTableEditor extends StatefulWidget {
  const NoteTableEditor({
    super.key,
    required this.table,
    required this.ink,
    required this.muted,
    required this.readOnly,
    required this.onChanged,
    required this.onDelete,
    this.background = Colors.transparent,
  });

  final NoteTable table;

  /// لون الملاحظة: يُستخدم كغطاء فوق صورة الجدول ليبقى الكلام واضحاً.
  final Color background;
  final Color ink;
  final Color muted;
  final bool readOnly;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  State<NoteTableEditor> createState() => _NoteTableEditorState();
}

class _NoteTableEditorState extends State<NoteTableEditor> {
  // طرفا التحديد: الخلية التي بدأ منها والخلية التي انتهى عندها.
  int _ar = 0, _ac = 0, _fr = 0, _fc = 0;

  /// وضع التحديد (للهاتف): الضغط يحدد الخلايا بدل الكتابة فيها.
  bool _selectMode = false;
  bool _dragging = false;
  (int, int)? _dragStart;
  final ScrollController _hScroll = ScrollController();
  final Map<NoteTableCell, FocusNode> _focus = <NoteTableCell, FocusNode>{};

  NoteTable get t => widget.table;

  CellRange get _sel => t.expand(CellRange.of(_ar.clamp(0, t.rows - 1), _ac.clamp(0, t.cols - 1),
      _fr.clamp(0, t.rows - 1), _fc.clamp(0, t.cols - 1)));

  @override
  void dispose() {
    _hScroll.dispose();
    for (final FocusNode f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeFor(NoteTableCell cell) => _focus.putIfAbsent(cell, () => FocusNode());

  void _changed() {
    _ar = _ar.clamp(0, t.rows - 1);
    _fr = _fr.clamp(0, t.rows - 1);
    _ac = _ac.clamp(0, t.cols - 1);
    _fc = _fc.clamp(0, t.cols - 1);
    widget.onChanged();
    setState(() {});
  }

  void _select(int r, int c, {bool extend = false}) {
    setState(() {
      if (!extend) {
        _ar = r;
        _ac = c;
      }
      _fr = r;
      _fc = c;
    });
  }

  /// الخلايا الحاملة للمحتوى داخل التحديد (خلية الدمج تُحسب مرة واحدة).
  Iterable<NoteTableCell> get _targets sync* {
    final CellRange s = _sel;
    final Map<int, (int, int)> covered = t.coverMap();
    for (int r = s.r0; r <= s.r1; r++) {
      for (int c = s.c0; c <= s.c1; c++) {
        if (!covered.containsKey(r * 1000 + c)) yield t.cells[r][c];
      }
    }
  }

  NoteTableCell get _current => t.cells[_sel.r0][_sel.c0];

  void _apply(void Function(NoteTableCell c) f) {
    for (final NoteTableCell c in _targets) {
      f(c);
    }
    _changed();
  }

  // ---------------------------------------------------------------------------
  // أوامر التحديد
  // ---------------------------------------------------------------------------

  void _selectRow() {
    final CellRange s = _sel;
    setState(() {
      _ar = s.r0;
      _fr = s.r1;
      _ac = 0;
      _fc = t.cols - 1;
    });
  }

  void _selectCol() {
    final CellRange s = _sel;
    setState(() {
      _ac = s.c0;
      _fc = s.c1;
      _ar = 0;
      _fr = t.rows - 1;
    });
  }

  void _selectAll() => setState(() {
        _ar = 0;
        _ac = 0;
        _fr = t.rows - 1;
        _fc = t.cols - 1;
      });

  void _clearContents() {
    final List<NoteTableCell> cleared = _targets.toList();
    final List<String> old = cleared.map((NoteTableCell c) => c.text).toList();
    for (final NoteTableCell c in cleared) {
      c.text = '';
    }
    _changed();
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 3),
        persist: false,
        content: const Text('مُسح محتوى الخلايا المحددة'),
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: () {
            for (int i = 0; i < cleared.length; i++) {
              cleared[i].text = old[i];
            }
            _changed();
          },
        ),
      ));
  }

  void _deleteRows() {
    final CellRange s = _sel;
    if (s.rows >= t.rows) return;
    t.removeRows(s.r0, s.r1);
    _ar = _fr = math.min(s.r0, t.rows - 1);
    _changed();
  }

  void _deleteCols() {
    final CellRange s = _sel;
    if (s.cols >= t.cols) return;
    t.removeCols(s.c0, s.c1);
    _ac = _fc = math.min(s.c0, t.cols - 1);
    _changed();
  }

  void _merge() {
    t.merge(_sel);
    final CellRange s = _sel;
    _ar = _fr = s.r0;
    _ac = _fc = s.c0;
    _changed();
  }

  void _unmerge() {
    t.unmerge(_sel);
    _changed();
  }

  Future<void> _tableMenu(String action) async {
    final CellRange s = _sel;
    switch (action) {
      case 'rowAbove':
        t.insertRow(s.r0);
        _ar += 1;
        _fr += 1;
      case 'rowBelow':
        t.insertRow(s.r1 + 1);
      case 'colBefore':
        t.insertCol(s.c0);
        _ac += 1;
        _fc += 1;
      case 'colAfter':
        t.insertCol(s.c1 + 1);
      case 'delRows':
        _deleteRows();
        return;
      case 'delCols':
        _deleteCols();
        return;
      case 'size':
        await _resizeDialog();
        return;
      case 'header':
        t.header = !t.header;
    }
    _changed();
  }

  Future<void> _resizeDialog() async {
    int rows = t.rows, cols = t.cols;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          Widget field(String label, int value, int max, ValueChanged<int> set) => Row(
                children: <Widget>[
                  Expanded(child: Text(label)),
                  IconButton(onPressed: value > 1 ? () => setLocal(() => set(value - 1)) : null, icon: const Icon(Icons.remove_rounded)),
                  SizedBox(width: 34, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
                  IconButton(onPressed: value < max ? () => setLocal(() => set(value + 1)) : null, icon: const Icon(Icons.add_rounded)),
                ],
              );
          return AlertDialog(
            title: const Text('حجم الجدول'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  field('عدد الصفوف', rows, 200, (int v) => rows = v),
                  field('عدد الأعمدة', cols, 40, (int v) => cols = v),
                  if (rows < t.rows || cols < t.cols)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('الصفوف والأعمدة الزائدة تُحذف من نهاية الجدول بمحتواها.',
                          style: TextStyle(fontSize: 12.5, color: context.palette.warningText)),
                    ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('تطبيق')),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      t.resize(rows, cols);
      _changed();
    }
  }

  Future<void> _pickColor({required bool fill}) async {
    final List<int?> options = <int?>[
      null,
      for (int i = 0; i < AppSwatches.all.length; i++) AppSwatches.all[i].toARGB32(),
      0xFF000000,
      0xFFFFFFFF,
    ];
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(fill ? 'لون الخلية' : 'لون الكلام'),
        content: SizedBox(
          width: 360,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final int? v in options)
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(dialogContext).pop(v ?? 'none'),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: v == null ? Colors.transparent : (fill ? Color(v).withValues(alpha: 0.35) : Color(v)),
                      border: Border.all(color: dialogContext.palette.cardBorder, width: 1.5),
                    ),
                    child: v == null ? Icon(Icons.format_color_reset_rounded, size: 18, color: dialogContext.palette.textMuted) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    final int? value = picked is int ? (fill ? Color(picked).withValues(alpha: 0.35).toARGB32() : picked) : null;
    _apply((NoteTableCell c) => fill ? c.fill = value : c.color = value);
  }

  // ---------------------------------------------------------------------------
  // شريط الأدوات
  // ---------------------------------------------------------------------------

  Widget _tool(IconData icon, String tip, VoidCallback? onTap, {bool active = false}) {
    final Color accent = context.brand;
    return Tooltip(
      message: tip,
      child: Material(
        color: active ? fade(accent, 0.18) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 19, color: onTap == null ? fade(widget.muted, 0.4) : (active ? accent : widget.ink)),
          ),
        ),
      ),
    );
  }

  Widget _textTool(IconData icon, String label, VoidCallback? onTap, {bool active = false}) {
    final Color accent = context.brand;
    return Material(
      color: active ? fade(accent, 0.18) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 18, color: onTap == null ? fade(widget.muted, 0.4) : (active ? accent : widget.ink)),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12.5, color: onTap == null ? fade(widget.muted, 0.5) : (active ? accent : widget.ink))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 4), color: fade(widget.muted, 0.35));

  Widget _toolbar() {
    final NoteTableCell cur = _current;
    final CellRange s = _sel;
    final Color ink = widget.ink;
    final TextStyle small = TextStyle(fontSize: 12.5, color: widget.muted);
    final bool canMerge = !s.single;
    final bool canUnmerge = t.hasMergeIn(s);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: fade(widget.muted, 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fade(widget.muted, 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // السطر الأول: التحديد والصفوف والأعمدة والدمج
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 4,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  s.single ? tr('خلية واحدة') : '${tr('محدد')}: ${s.rows} × ${s.cols}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ink),
                ),
              ),
              _textTool(Icons.touch_app_outlined, tr('وضع التحديد'), () => setState(() => _selectMode = !_selectMode), active: _selectMode),
              _tool(Icons.table_rows_outlined, 'تحديد الصف', _selectRow),
              _tool(Icons.view_column_outlined, 'تحديد العمود', _selectCol),
              _tool(Icons.select_all_rounded, 'تحديد الجدول كله', _selectAll),
              _divider(),
              _textTool(Icons.merge_type_rounded, tr('دمج'), canMerge ? _merge : null),
              _textTool(Icons.call_split_rounded, tr('إلغاء الدمج'), canUnmerge ? _unmerge : null),
              _divider(),
              _textTool(Icons.backspace_outlined, tr('مسح المحتوى'), _clearContents),
              _textTool(Icons.horizontal_rule_rounded, tr('حذف الصفوف'), s.rows < t.rows ? _deleteRows : null),
              _textTool(Icons.vertical_split_outlined, tr('حذف الأعمدة'), s.cols < t.cols ? _deleteCols : null),
              PopupMenuButton<String>(
                tooltip: 'صفوف وأعمدة',
                onSelected: _tableMenu,
                itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(value: 'rowAbove', child: Text('إضافة صف فوق')),
                  const PopupMenuItem<String>(value: 'rowBelow', child: Text('إضافة صف تحت')),
                  const PopupMenuItem<String>(value: 'colBefore', child: Text('إضافة عمود قبل')),
                  const PopupMenuItem<String>(value: 'colAfter', child: Text('إضافة عمود بعد')),
                  const PopupMenuDivider(),
                  PopupMenuItem<String>(value: 'delRows', enabled: s.rows < t.rows, child: const Text('حذف الصفوف المحددة')),
                  PopupMenuItem<String>(value: 'delCols', enabled: s.cols < t.cols, child: const Text('حذف الأعمدة المحددة')),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(value: 'size', child: Text('حجم الجدول (عدد الصفوف والأعمدة)')),
                  CheckedPopupMenuItem<String>(value: 'header', checked: t.header, child: const Text('تمييز الصف الأول كعنوان')),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.grid_on_rounded, size: 18, color: ink),
                      const SizedBox(width: 5),
                      Text('صفوف وأعمدة', style: TextStyle(fontSize: 12.5, color: ink)),
                      Icon(Icons.arrow_drop_down_rounded, color: ink),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Divider(height: 8, color: fade(widget.muted, 0.2)),
          // السطر الثاني: تنسيق الخط والألوان والأحجام
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 4,
            children: <Widget>[
              Tooltip(
                message: 'حجم الخط',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<double>(
                    value: cur.fontSize,
                    isDense: true,
                    style: TextStyle(fontSize: 13, color: ink),
                    dropdownColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                    items: <DropdownMenuItem<double>>[
                      for (final double v in (<double>{8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 22, 24, 28, 32, 36, 40, 48, cur.fontSize}.toList()..sort()))
                        DropdownMenuItem<double>(value: v, child: Text(Fmt.plain(v))),
                    ],
                    onChanged: (double? v) => v == null ? null : _apply((NoteTableCell c) => c.fontSize = v),
                  ),
                ),
              ),
              _tool(Icons.format_bold_rounded, 'عريض', () => _apply((NoteTableCell c) => c.bold = !cur.bold), active: cur.bold),
              _tool(Icons.format_italic_rounded, 'مائل', () => _apply((NoteTableCell c) => c.italic = !cur.italic), active: cur.italic),
              _tool(Icons.format_underlined_rounded, 'تحته خط', () => _apply((NoteTableCell c) => c.underline = !cur.underline),
                  active: cur.underline),
              _divider(),
              _tool(Icons.format_align_right_rounded, 'محاذاة لبداية السطر', () => _apply((NoteTableCell c) => c.align = 0), active: cur.align == 0),
              _tool(Icons.format_align_center_rounded, 'توسيط', () => _apply((NoteTableCell c) => c.align = 1), active: cur.align == 1),
              _tool(Icons.format_align_left_rounded, 'محاذاة لنهاية السطر', () => _apply((NoteTableCell c) => c.align = 2), active: cur.align == 2),
              _divider(),
              _tool(Icons.format_color_text_rounded, 'لون الكلام', () => _pickColor(fill: false)),
              _tool(Icons.format_color_fill_rounded, 'لون الخلية', () => _pickColor(fill: true)),
              _divider(),
              Text('عرض العمود', style: small),
              SizedBox(
                width: 110,
                child: Slider(
                  value: t.colWidths[s.c0].clamp(48, 800),
                  min: 48,
                  max: 600,
                  onChanged: (double v) {
                    for (int c = s.c0; c <= s.c1; c++) {
                      t.colWidths[c] = v;
                    }
                    _changed();
                  },
                ),
              ),
              Text('ارتفاع الصف', style: small),
              SizedBox(
                width: 110,
                child: Slider(
                  value: t.rowHeights[s.r0].clamp(28, 300),
                  min: 28,
                  max: 300,
                  onChanged: (double v) {
                    for (int r = s.r0; r <= s.r1; r++) {
                      t.rowHeights[r] = v;
                    }
                    _changed();
                  },
                ),
              ),
              _divider(),
              _tool(Icons.wallpaper_rounded, t.imagePath == null ? 'صورة خلفية للجدول' : 'تغيير صورة خلفية الجدول', () async {
                final String? path = await pickImageToAppFolder('notes', 'table');
                if (path != null) {
                  deleteAppImage(t.imagePath);
                  t.imagePath = path;
                  _changed();
                }
              }, active: t.imagePath != null),
              if (t.imagePath != null)
                _tool(Icons.hide_image_outlined, 'إزالة خلفية الجدول', () {
                  deleteAppImage(t.imagePath);
                  t.imagePath = null;
                  _changed();
                }),
              _tool(Icons.delete_outline_rounded, 'حذف الجدول', widget.onDelete),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // الشبكة
  // ---------------------------------------------------------------------------

  (int, int)? _cellAt(Offset local, bool rtl) {
    final double x = rtl ? t.width - local.dx : local.dx;
    final double y = local.dy;
    if (x < 0 || y < 0 || x > t.width || y > t.height) return null;
    int c = 0;
    double acc = 0;
    while (c < t.cols - 1 && acc + t.colWidths[c] < x) {
      acc += t.colWidths[c];
      c++;
    }
    int r = 0;
    acc = 0;
    while (r < t.rows - 1 && acc + t.rowHeights[r] < y) {
      acc += t.rowHeights[r];
      r++;
    }
    return (r, c);
  }

  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  @override
  Widget build(BuildContext context) {
    final bool rtl = Directionality.of(context) == TextDirection.rtl;
    final Color line = fade(widget.muted, 0.45);
    final Color accent = context.brand;
    final CellRange sel = _sel;
    final bool showSel = !widget.readOnly && (!sel.single || _selectMode);
    final Map<int, (int, int)> covered = t.coverMap();

    double colX(int c) {
      double x = 0;
      for (int i = 0; i < c; i++) {
        x += t.colWidths[i];
      }
      return x;
    }

    double rowY(int r) {
      double y = 0;
      for (int i = 0; i < r; i++) {
        y += t.rowHeights[i];
      }
      return y;
    }

    double spanW(int c, int n) {
      double w = 0;
      for (int i = c; i < c + n && i < t.cols; i++) {
        w += t.colWidths[i];
      }
      return w;
    }

    double spanH(int r, int n) {
      double h = 0;
      for (int i = r; i < r + n && i < t.rows; i++) {
        h += t.rowHeights[i];
      }
      return h;
    }

    final List<Widget> cellWidgets = <Widget>[];
    for (int r = 0; r < t.rows; r++) {
      for (int c = 0; c < t.cols; c++) {
        if (covered.containsKey(r * 1000 + c)) continue;
        final NoteTableCell cell = t.cells[r][c];
        final bool inSel = showSel && sel.contains(r, c);
        final int rr = r, cc = c;
        cellWidgets.add(PositionedDirectional(
          start: colX(c),
          top: rowY(r),
          width: spanW(c, cell.colSpan),
          height: spanH(r, cell.rowSpan),
          child: _GridCell(
            key: ObjectKey(cell),
            cell: cell,
            ink: widget.ink,
            focusNode: _nodeFor(cell),
            readOnly: widget.readOnly || _selectMode,
            headerTint: t.header && r == 0 ? fade(widget.muted, 0.14) : null,
            selectedTint: inSel ? fade(accent, 0.16) : null,
            focused: !widget.readOnly && !showSel && sel.r0 == r && sel.c0 == c,
            line: line,
            accent: accent,
            onTapCell: () {
              if (_selectMode) {
                // أول ضغطة تبدأ التحديد، والثانية تمدّه حتى هذه الخلية.
                _select(rr, cc, extend: !(sel.single && sel.r0 == rr && sel.c0 == cc) && _selectAnchorSet);
                _selectAnchorSet = !_selectAnchorSet;
              } else {
                _select(rr, cc, extend: _shift);
              }
            },
            onChanged: widget.onChanged,
          ),
        ));
      }
    }

    // إطار التحديد
    if (showSel) {
      cellWidgets.add(PositionedDirectional(
        start: colX(sel.c0),
        top: rowY(sel.r0),
        width: spanW(sel.c0, sel.cols),
        height: spanH(sel.r0, sel.rows),
        child: IgnorePointer(
          child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: accent, width: 2))),
        ),
      ));
    }

    final Widget grid = Listener(
      // السحب بالماوس فوق الخلايا يحدد نطاقاً (أفقياً ورأسياً).
      onPointerDown: (PointerDownEvent e) {
        if (widget.readOnly || e.kind != ui.PointerDeviceKind.mouse) return;
        _dragStart = _cellAt(e.localPosition, rtl);
        _dragging = false;
      },
      onPointerMove: (PointerMoveEvent e) {
        if (_dragStart == null) return;
        final (int, int)? now = _cellAt(e.localPosition, rtl);
        if (now == null) return;
        if (!_dragging && now == _dragStart) return;
        if (!_dragging) {
          _dragging = true;
          FocusManager.instance.primaryFocus?.unfocus();
        }
        setState(() {
          _ar = _dragStart!.$1;
          _ac = _dragStart!.$2;
          _fr = now.$1;
          _fc = now.$2;
        });
      },
      onPointerUp: (_) {
        _dragStart = null;
        _dragging = false;
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.delete): () {
            if (!sel.single) _clearContents();
          },
        },
        child: Focus(
          child: Container(
            width: t.width,
            height: t.height,
            decoration: BoxDecoration(
              image: appImageDecoration(t.imagePath, widget.background.withValues(alpha: 0.5)),
              border: Border.all(color: line),
            ),
            child: Stack(clipBehavior: Clip.none, children: cellWidgets),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!widget.readOnly) ...<Widget>[_toolbar(), const SizedBox(height: 8)],
        if (_selectMode && !widget.readOnly)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('اضغط الخلية الأولى ثم الأخيرة لتحديد كل ما بينهما. أغلق «وضع التحديد» للعودة إلى الكتابة.',
                style: TextStyle(fontSize: 12, color: widget.muted)),
          ),
        Scrollbar(
          controller: _hScroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _hScroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 12),
            child: grid,
          ),
        ),
      ],
    );
  }

  bool _selectAnchorSet = false;
}

class _GridCell extends StatefulWidget {
  const _GridCell({
    super.key,
    required this.cell,
    required this.ink,
    required this.focusNode,
    required this.readOnly,
    required this.headerTint,
    required this.selectedTint,
    required this.focused,
    required this.line,
    required this.accent,
    required this.onTapCell,
    required this.onChanged,
  });

  final NoteTableCell cell;
  final Color ink;
  final FocusNode focusNode;
  final bool readOnly;
  final Color? headerTint;
  final Color? selectedTint;
  final bool focused;
  final Color line;
  final Color accent;
  final VoidCallback onTapCell;
  final VoidCallback onChanged;

  @override
  State<_GridCell> createState() => _GridCellState();
}

class _GridCellState extends State<_GridCell> {
  late final TextEditingController _controller = TextEditingController(text: widget.cell.text);

  @override
  void didUpdateWidget(_GridCell old) {
    super.didUpdateWidget(old);
    // المحتوى تغيّر من الخارج (مسح، دمج، تراجع): نحدّث الحقل.
    if (_controller.text != widget.cell.text) _controller.text = widget.cell.text;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NoteTableCell cell = widget.cell;
    final Alignment vertical = Alignment.center;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => widget.onTapCell(),
      child: Container(
        decoration: BoxDecoration(
          color: cell.fill != null ? Color(cell.fill!) : widget.headerTint,
          border: Border(
            bottom: BorderSide(color: widget.line, width: 0.8),
            left: BorderSide(color: widget.line, width: 0.8),
          ),
        ),
        foregroundDecoration: BoxDecoration(
          color: widget.selectedTint,
          border: widget.focused ? Border.all(color: widget.accent, width: 2) : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        alignment: vertical,
        child: TextField(
          controller: _controller,
          focusNode: widget.focusNode,
          readOnly: widget.readOnly,
          showCursor: !widget.readOnly,
          enableInteractiveSelection: !widget.readOnly,
          maxLines: null,
          textAlign: cell.textAlign,
          textAlignVertical: TextAlignVertical.center,
          style: cell.style(widget.ink),
          cursorColor: widget.accent,
          decoration: const InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onChanged: (String v) {
            cell.text = v;
            widget.onChanged();
          },
        ),
      ),
    );
  }
}

/// معاينة الجدول على بطاقة الملاحظة.
class NoteTablePreview extends StatelessWidget {
  const NoteTablePreview({
    super.key,
    required this.table,
    required this.ink,
    required this.muted,
    this.background = Colors.transparent,
  });

  final NoteTable table;
  final Color background;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final int rows = math.min(table.rows, 6);
    final int cols = math.min(table.cols, 4);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            decoration: BoxDecoration(image: appImageDecoration(table.imagePath, background.withValues(alpha: 0.5))),
            child: Table(
            border: TableBorder.all(color: fade(muted, 0.4), width: 0.8),
            children: <TableRow>[
              for (int r = 0; r < rows; r++)
                TableRow(
                  decoration: table.header && r == 0 ? BoxDecoration(color: fade(muted, 0.14)) : null,
                  children: <Widget>[
                    for (int c = 0; c < cols; c++)
                      Container(
                        color: table.cells[r][c].fill == null ? null : Color(table.cells[r][c].fill!),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                        child: Text(
                          table.cells[r][c].text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: table.cells[r][c].textAlign,
                          style: table.cells[r][c].style(ink).copyWith(fontSize: 12),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          ),
          if (table.rows > rows || table.cols > cols)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('${table.rows} × ${table.cols}', style: TextStyle(fontSize: 11.5, color: muted)),
            ),
        ],
      ),
    );
  }
}
