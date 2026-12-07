part of '../main.dart';

// -----------------------------------------------------------------------------
// tasks/tasks.dart — المهام على طريقة Google Tasks
// قوائم متعددة تظهر أعمدة متجاورة، مهام بتفاصيل وموعد ونجمة ومهام فرعية،
// وقسم «المكتملة» قابل للطي، وترتيب يدوي بالسحب أو حسب الموعد.
// -----------------------------------------------------------------------------

class TaskList {
  TaskList({String? id, required this.name, this.sortByDate = false, this.visible = true, DateTime? createdAt})
      : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now();

  factory TaskList.fromJson(Map<String, dynamic> json) => TaskList(
        id: json['id'] is String ? json['id'] as String : null,
        name: jsonString(json['name'], 'مهامي'),
        sortByDate: jsonBool(json['sortByDate']),
        visible: jsonBool(json['visible'], true),
        createdAt: jsonDate(json['createdAt']),
      );

  final String id;
  String name;
  bool sortByDate;
  bool visible;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'sortByDate': sortByDate,
        'visible': visible,
        'createdAt': createdAt.toIso8601String(),
      };
}

class TaskItem {
  TaskItem({
    String? id,
    required this.listId,
    this.title = '',
    this.details = '',
    this.due,
    this.starred = false,
    this.done = false,
    this.doneAt,
    this.parentId,
    this.order = 0,
    DateTime? createdAt,
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now();

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: json['id'] is String ? json['id'] as String : null,
        listId: jsonString(json['listId']),
        title: jsonString(json['title']),
        details: jsonString(json['details']),
        due: jsonDate(json['due']),
        starred: jsonBool(json['starred']),
        done: jsonBool(json['done']),
        doneAt: jsonDate(json['doneAt']),
        parentId: json['parentId'] is String ? json['parentId'] as String : null,
        order: jsonDouble(json['order']),
        createdAt: jsonDate(json['createdAt']),
      );

  final String id;
  String listId;
  String title;
  String details;
  DateTime? due;
  bool starred;
  bool done;
  DateTime? doneAt;
  String? parentId;
  double order;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'listId': listId,
        'title': title,
        'details': details,
        if (due != null) 'due': AppDates.isoDate(due!),
        'starred': starred,
        'done': done,
        if (doneAt != null) 'doneAt': doneAt!.toIso8601String(),
        if (parentId != null) 'parentId': parentId,
        'order': order,
        'createdAt': createdAt.toIso8601String(),
      };
}

class TasksStore extends JsonSectionStore {
  TasksStore() : super('hesabati.tasks.v1');

  final List<TaskList> _lists = <TaskList>[];
  final List<TaskItem> _tasks = <TaskItem>[];

  List<TaskList> get lists => List<TaskList>.unmodifiable(_lists);

  List<TaskList> get visibleLists => _lists.where((TaskList l) => l.visible).toList();

  int get totalPending => _tasks.where((TaskItem t) => !t.done && t.parentId == null).length;

  @override
  void clear() {
    _lists.clear();
    _tasks.clear();
  }

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': 1,
        'lists': _lists.map((TaskList l) => l.toJson()).toList(),
        'tasks': _tasks.map((TaskItem t) => t.toJson()).toList(),
      };

  @override
  void readJson(Map<String, dynamic> json) {
    _lists.addAll(jsonList(json['lists']).map(TaskList.fromJson));
    final Set<String> ids = _lists.map((TaskList l) => l.id).toSet();
    _tasks.addAll(jsonList(json['tasks']).map(TaskItem.fromJson).where((TaskItem t) => ids.contains(t.listId)));
  }

  @override
  void afterLoad() {
    if (_lists.isEmpty) _lists.add(TaskList(name: 'مهامي'));
  }

  TaskList? listById(String? id) {
    for (final TaskList l in _lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  TaskItem? taskById(String? id) {
    for (final TaskItem t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  static int _byDue(TaskItem a, TaskItem b) {
    if (a.due == null && b.due == null) return a.order.compareTo(b.order);
    if (a.due == null) return 1;
    if (b.due == null) return -1;
    final int c = a.due!.compareTo(b.due!);
    return c != 0 ? c : a.order.compareTo(b.order);
  }

  /// المهام الرئيسية التي لم تكتمل، بترتيب القائمة.
  List<TaskItem> pending(String listId) {
    final TaskList? list = listById(listId);
    final List<TaskItem> items =
        _tasks.where((TaskItem t) => t.listId == listId && t.parentId == null && !t.done).toList();
    items.sort(list != null && list.sortByDate ? _byDue : (TaskItem a, TaskItem b) => a.order.compareTo(b.order));
    return items;
  }

  List<TaskItem> subtasks(String parentId) {
    final List<TaskItem> items = _tasks.where((TaskItem t) => t.parentId == parentId).toList();
    items.sort((TaskItem a, TaskItem b) => a.order.compareTo(b.order));
    return items;
  }

  /// المهام الرئيسية المكتملة، الأحدث إكمالاً أولاً.
  List<TaskItem> completed(String listId) {
    final List<TaskItem> items =
        _tasks.where((TaskItem t) => t.listId == listId && t.parentId == null && t.done).toList();
    items.sort((TaskItem a, TaskItem b) => (b.doneAt ?? b.createdAt).compareTo(a.doneAt ?? a.createdAt));
    return items;
  }

  List<TaskItem> starred() {
    final Set<String> visible = visibleLists.map((TaskList l) => l.id).toSet();
    final List<TaskItem> items =
        _tasks.where((TaskItem t) => t.starred && !t.done && visible.contains(t.listId)).toList();
    items.sort(_byDue);
    return items;
  }

  int pendingCount(String listId) =>
      _tasks.where((TaskItem t) => t.listId == listId && t.parentId == null && !t.done).length;

  double _topOrder(String listId, String? parentId) {
    double min = 0;
    for (final TaskItem t in _tasks) {
      if (t.listId == listId && t.parentId == parentId && t.order < min) min = t.order;
    }
    return min - 1;
  }

  double _bottomOrder(String parentId) {
    double max = 0;
    for (final TaskItem t in _tasks) {
      if (t.parentId == parentId && t.order > max) max = t.order;
    }
    return max + 1;
  }

  /// المهمة الجديدة تُضاف أعلى القائمة، والمهمة الفرعية أسفل أخواتها، كما في Google Tasks.
  TaskItem addTask(
    String listId, {
    String title = '',
    String details = '',
    DateTime? due,
    String? parentId,
    bool starred = false,
  }) {
    final TaskItem task = TaskItem(
      listId: listId,
      title: title.trim(),
      details: details.trim(),
      due: due,
      parentId: parentId,
      starred: starred,
      order: parentId == null ? _topOrder(listId, null) : _bottomOrder(parentId),
    );
    _tasks.add(task);
    changed();
    return task;
  }

  void update(TaskItem task) => changed();

  void setDone(TaskItem task, bool done) {
    task.done = done;
    task.doneAt = done ? DateTime.now() : null;
    if (task.parentId == null && done) {
      for (final TaskItem sub in subtasks(task.id)) {
        if (!sub.done) {
          sub.done = true;
          sub.doneAt = task.doneAt;
        }
      }
    }
    if (!done && task.parentId != null) {
      final TaskItem? parent = taskById(task.parentId);
      if (parent != null && parent.done) {
        parent.done = false;
        parent.doneAt = null;
      }
    }
    changed();
  }

  void toggleStar(TaskItem task) {
    task.starred = !task.starred;
    changed();
  }

  /// يحذف المهمة ومهامها الفرعية، ويعيدها لزر «تراجع».
  List<TaskItem> delete(TaskItem task) {
    final List<TaskItem> removed = <TaskItem>[task, ...subtasks(task.id)];
    _tasks.removeWhere(removed.contains);
    changed();
    return removed;
  }

  void restoreTasks(List<TaskItem> items) {
    _tasks.addAll(items.where((TaskItem t) => listById(t.listId) != null));
    changed();
  }

  void moveToList(TaskItem task, String listId) {
    if (task.listId == listId) return;
    task.order = _topOrder(listId, null);
    task.parentId = null;
    for (final TaskItem sub in subtasks(task.id)) {
      sub.listId = listId;
    }
    task.listId = listId;
    changed();
  }

  /// إعادة الترتيب اليدوي بعد السحب داخل قائمة المهام غير المكتملة.
  void reorder(String listId, int oldIndex, int newIndex) {
    final List<TaskItem> items = pending(listId);
    if (oldIndex < 0 || oldIndex >= items.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final TaskItem moved = items.removeAt(oldIndex);
    items.insert(newIndex.clamp(0, items.length), moved);
    for (int i = 0; i < items.length; i++) {
      items[i].order = i.toDouble();
    }
    changed();
  }

  TaskList addList(String name) {
    final TaskList list = TaskList(name: name.trim());
    _lists.add(list);
    changed();
    return list;
  }

  void renameList(TaskList list, String name) {
    list.name = name.trim();
    changed();
  }

  void deleteList(TaskList list) {
    _lists.remove(list);
    _tasks.removeWhere((TaskItem t) => t.listId == list.id);
    if (_lists.isEmpty) _lists.add(TaskList(name: 'مهامي'));
    changed();
  }

  void setListVisible(TaskList list, bool visible) {
    list.visible = visible;
    changed();
  }

  void setSortByDate(TaskList list, bool byDate) {
    list.sortByDate = byDate;
    changed();
  }

  int clearCompleted(String listId) {
    final List<String> doneIds = _tasks
        .where((TaskItem t) => t.listId == listId && t.parentId == null && t.done)
        .map((TaskItem t) => t.id)
        .toList();
    final int before = _tasks.length;
    _tasks.removeWhere(
        (TaskItem t) => t.listId == listId && (doneIds.contains(t.id) || doneIds.contains(t.parentId)));
    changed();
    return before - _tasks.length;
  }
}

// -----------------------------------------------------------------------------
// تواريخ المهام
// -----------------------------------------------------------------------------

DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String taskDueLabel(DateTime due) {
  final DateTime today = _dayOnly(DateTime.now());
  final int diff = _dayOnly(due).difference(today).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'غداً';
  if (diff == -1) return 'أمس';
  if (diff > 1 && diff < 7) return AppDates.weekday(due);
  return due.year == today.year ? AppDates.dayMonth(due) : AppDates.dayMonthYear(due);
}

bool taskOverdue(TaskItem task) =>
    !task.done && task.due != null && _dayOnly(task.due!).isBefore(_dayOnly(DateTime.now()));

Future<DateTime?> pickTaskDate(BuildContext context, DateTime? initial) {
  final DateTime now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial ?? now,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 10),
    helpText: tr('موعد المهمة'),
    cancelText: tr('إلغاء'),
    confirmText: tr('تم'),
  );
}

/// شريحة الموعد: «اليوم» أو تاريخ، وبلون أحمر إن فات الموعد.
class TaskDueChip extends StatelessWidget {
  const TaskDueChip({super.key, required this.due, this.overdue = false, this.onTap, this.onClear});

  final DateTime due;
  final bool overdue;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color color = overdue ? palette.expenseText : palette.textSecondary;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: overdue ? fade(color, 0.5) : palette.cardBorder)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(10, 4, onClear == null ? 10 : 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.event_outlined, size: 15, color: color),
              const SizedBox(width: 5),
              Text(taskDueLabel(due), style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w600)),
              if (onClear != null)
                InkResponse(
                  onTap: onClear,
                  radius: 14,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(Icons.close_rounded, size: 15, color: color),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// الصفحة
// -----------------------------------------------------------------------------

enum TasksView { all, starred }

class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  TasksView _view = TasksView.all;
  String? _mobileListId;

  Future<void> _newList(TasksStore store) async {
    final String? name = await promptText(context, title: 'قائمة جديدة', hint: 'اسم القائمة', confirmLabel: 'إنشاء');
    if (name == null) return;
    final TaskList list = store.addList(name);
    setState(() {
      _view = TasksView.all;
      _mobileListId = list.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final TasksStore store = context.workspace.tasks;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    return StoreBuilder(
      stores: <Listenable>[store],
      builder: (BuildContext context) => wide ? _buildWide(context, store) : _buildNarrow(context, store),
    );
  }

  Widget _buildWide(BuildContext context, TasksStore store) {
    final AppPalette palette = context.palette;
    final List<TaskList> visible = store.visibleLists;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          width: 264,
          decoration: BoxDecoration(
            border: BorderDirectional(end: BorderSide(color: palette.divider)),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 22, 14, 22),
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(
                  onPressed: () => showNewTaskDialog(context),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.add_task_rounded),
                  label: const Text('إنشاء مهمة', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 18),
              _TasksNavTile(
                icon: Icons.task_alt_rounded,
                label: 'كل المهام',
                count: store.totalPending,
                selected: _view == TasksView.all,
                onTap: () => setState(() => _view = TasksView.all),
              ),
              _TasksNavTile(
                icon: Icons.star_outline_rounded,
                label: 'المميّزة بنجمة',
                count: store.starred().length,
                selected: _view == TasksView.starred,
                onTap: () => setState(() => _view = TasksView.starred),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 20, 8, 6),
                child: Text('القوائم',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.textMuted)),
              ),
              for (final TaskList list in store.lists)
                CheckboxListTile(
                  value: list.visible,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  secondary: Text('${store.pendingCount(list.id)}', style: TextStyle(color: palette.textMuted)),
                  onChanged: (bool? v) => store.setListVisible(list, v ?? true),
                ),
              const SizedBox(height: 6),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _newList(store),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('إنشاء قائمة جديدة'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              DeskHeader(
                title: _view == TasksView.all ? 'المهام' : 'المميّزة بنجمة',
                subtitle: '${store.totalPending} مهمة لم تُنجز',
              ),
              Expanded(
                child: _view == TasksView.starred
                    ? Align(
                        alignment: AlignmentDirectional.topStart,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(28, 0, 28, 24),
                          child: SizedBox(width: 460, child: _StarredColumn(store: store)),
                        ),
                      )
                    : visible.isEmpty
                        ? Center(
                            child: Text('كل القوائم مخفية. اختر قائمة من الجانب لعرضها.',
                                style: TextStyle(color: palette.textMuted, fontSize: 15)),
                          )
                        : Scrollbar(
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsetsDirectional.fromSTEB(28, 0, 28, 24),
                              itemCount: visible.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 18),
                              itemBuilder: (BuildContext context, int i) => SizedBox(
                                width: 380,
                                child: TaskListColumn(key: ValueKey<String>(visible[i].id), list: visible[i]),
                              ),
                            ),
                          ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNarrow(BuildContext context, TasksStore store) {
    final List<TaskList> lists = store.lists;
    final TaskList current = store.listById(_mobileListId) ?? lists.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DeskHeader(
          title: 'المهام',
          subtitle: '${store.totalPending} مهمة لم تُنجز',
          actions: <Widget>[
            IconButton(
              tooltip: 'قائمة جديدة',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () => _newList(store),
            ),
          ],
          bottom: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                SelectChip(
                  label: 'المميّزة',
                  icon: Icons.star_rounded,
                  selected: _view == TasksView.starred,
                  onTap: () => setState(() => _view = TasksView.starred),
                ),
                for (final TaskList list in lists) ...<Widget>[
                  const SizedBox(width: 8),
                  SelectChip(
                    label: list.name,
                    selected: _view == TasksView.all && list.id == current.id,
                    onTap: () => setState(() {
                      _view = TasksView.all;
                      _mobileListId = list.id;
                    }),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: _view == TasksView.starred
                ? _StarredColumn(store: store)
                : TaskListColumn(key: ValueKey<String>(current.id), list: current),
          ),
        ),
      ],
    );
  }
}

class _TasksNavTile extends StatelessWidget {
  const _TasksNavTile({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color accent = context.colors.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? fade(accent, context.isDark ? 0.22 : 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 21, color: selected ? accent : palette.textSecondary),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : palette.textPrimary,
                    ),
                  ),
                ),
                if (count > 0) Text('$count', style: TextStyle(color: palette.textMuted, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// عمود قائمة واحدة: العنوان، «إضافة مهمة»، المهام، ثم «المكتملة».
class TaskListColumn extends StatefulWidget {
  const TaskListColumn({super.key, required this.list});

  final TaskList list;

  @override
  State<TaskListColumn> createState() => _TaskListColumnState();
}

class _TaskListColumnState extends State<TaskListColumn> {
  bool _adding = false;
  bool _showCompleted = false;
  String? _editingId;

  Future<void> _menu(TasksStore store, String action) async {
    final TaskList list = widget.list;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case 'my':
        store.setSortByDate(list, false);
      case 'date':
        store.setSortByDate(list, true);
      case 'rename':
        final String? name = await promptText(context, title: 'إعادة تسمية القائمة', initial: list.name);
        if (name != null) store.renameList(list, name);
      case 'clear':
        final int n = store.clearCompleted(list.id);
        messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, content: Text(n == 0 ? 'لا توجد مهام مكتملة' : 'حُذفت المهام المكتملة')));
      case 'delete':
        final bool ok = await confirmDialog(
          context,
          title: 'حذف القائمة',
          message: 'ستُحذف قائمة «${list.name}» وكل مهامها نهائياً.',
          confirmLabel: 'حذف',
          destructive: true,
        );
        if (ok) store.deleteList(list);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TasksStore store = context.workspace.tasks;
    final AppPalette palette = context.palette;
    final TaskList list = widget.list;
    final List<TaskItem> pending = store.pending(list.id);
    final List<TaskItem> completed = store.completed(list.id);
    final Color accent = context.colors.primary;

    Widget group(TaskItem task, {Key? key}) => Column(
          key: key,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TaskTile(
              task: task,
              editing: _editingId == task.id,
              onEdit: (bool editing) => setState(() => _editingId = editing ? task.id : null),
              onSubtaskCreated: (TaskItem sub) => setState(() => _editingId = sub.id),
            ),
            for (final TaskItem sub in store.subtasks(task.id))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 34),
                child: TaskTile(
                  task: sub,
                  editing: _editingId == sub.id,
                  onEdit: (bool editing) => setState(() => _editingId = editing ? sub.id : null),
                ),
              ),
          ],
        );

    final List<Widget> sections = <Widget>[];
    if (list.sortByDate) {
      String? current;
      for (final TaskItem t in pending) {
        final String label = t.due == null ? 'بلا موعد' : (taskOverdue(t) ? 'فات موعدها' : taskDueLabel(t.due!));
        if (label != current) {
          current = label;
          sections.add(Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
            child: Text(label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: label == 'فات موعدها' ? palette.expenseText : palette.textSecondary,
                )),
          ));
        }
        sections.add(group(t));
      }
    }

    return DeskPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 4, 0),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    list.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: palette.textPrimary),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'خيارات القائمة',
                  icon: Icon(Icons.more_vert_rounded, color: palette.textMuted),
                  onSelected: (String a) => _menu(store, a),
                  itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                    CheckedPopupMenuItem<String>(value: 'my', checked: !list.sortByDate, child: const Text('ترتيبي')),
                    CheckedPopupMenuItem<String>(value: 'date', checked: list.sortByDate, child: const Text('حسب الموعد')),
                    const PopupMenuDivider(),
                    const PopupMenuItem<String>(value: 'rename', child: Text('إعادة تسمية القائمة')),
                    const PopupMenuItem<String>(value: 'clear', child: Text('حذف المهام المكتملة')),
                    const PopupMenuItem<String>(value: 'delete', child: Text('حذف القائمة')),
                  ],
                ),
              ],
            ),
          ),
          if (_adding)
            NewTaskEditor(
              onSubmit: (String title, String details, DateTime? due) =>
                  store.addTask(list.id, title: title, details: details, due: due),
              onClose: () => setState(() => _adding = false),
            )
          else
            InkWell(
              onTap: () => setState(() {
                _adding = true;
                _editingId = null;
              }),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 12, 18, 12),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.add_task_rounded, color: accent, size: 22),
                    const SizedBox(width: 14),
                    Text('إضافة مهمة', style: TextStyle(color: accent, fontWeight: FontWeight.w600, fontSize: 15)),
                  ],
                ),
              ),
            ),
          Expanded(
            child: CustomScrollView(
              slivers: <Widget>[
                if (pending.isEmpty && !_adding)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
                      child: Column(
                        children: <Widget>[
                          Icon(Icons.done_all_rounded, size: 56, color: fade(accent, 0.45)),
                          const SizedBox(height: 10),
                          Text(
                            completed.isEmpty ? 'لا توجد مهام بعد' : 'أنجزت كل المهام',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text('أضف مهامك لتتابعها هنا',
                              style: TextStyle(fontSize: 13.5, color: palette.textMuted)),
                        ],
                      ),
                    ),
                  ),
                if (list.sortByDate)
                  SliverList(delegate: SliverChildListDelegate(sections))
                else
                  SliverReorderableList(
                    itemCount: pending.length,
                    onReorder: (int a, int b) => store.reorder(list.id, a, b),
                    itemBuilder: (BuildContext context, int i) => ReorderableDelayedDragStartListener(
                      key: ValueKey<String>(pending[i].id),
                      index: i,
                      child: Material(color: Colors.transparent, child: group(pending[i])),
                    ),
                  ),
                if (completed.isNotEmpty) ...<Widget>[
                  SliverToBoxAdapter(child: Divider(height: 18, color: palette.divider)),
                  SliverToBoxAdapter(
                    child: InkWell(
                      onTap: () => setState(() => _showCompleted = !_showCompleted),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
                        child: Row(
                          children: <Widget>[
                            Icon(_showCompleted ? Icons.expand_more_rounded : Icons.chevron_left_rounded,
                                color: palette.textSecondary),
                            const SizedBox(width: 8),
                            Text('المكتملة (${completed.length})',
                                style: TextStyle(fontWeight: FontWeight.w600, color: palette.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_showCompleted)
                    SliverList(
                      delegate: SliverChildListDelegate(<Widget>[
                        for (final TaskItem t in completed)
                          TaskTile(
                            task: t,
                            editing: _editingId == t.id,
                            onEdit: (bool editing) => setState(() => _editingId = editing ? t.id : null),
                          ),
                      ]),
                    ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StarredColumn extends StatelessWidget {
  const _StarredColumn({required this.store});

  final TasksStore store;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final List<TaskItem> items = store.starred();
    return DeskPanel(
      padding: EdgeInsets.zero,
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.star_outline_rounded, size: 56, color: fade(palette.textMuted, 0.5)),
                  const SizedBox(height: 10),
                  Text('لا توجد مهام مميّزة بنجمة',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: palette.textPrimary)),
                  const SizedBox(height: 4),
                  Text('اضغط النجمة بجانب أي مهمة لتظهر هنا', style: TextStyle(color: palette.textMuted)),
                ],
              ),
            )
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: <Widget>[
                for (final TaskItem t in items) TaskTile(task: t, showList: true),
              ],
            ),
    );
  }
}

/// سطر المهمة. عند الضغط يتحول إلى محرر للعنوان والتفاصيل والموعد.
class TaskTile extends StatefulWidget {
  const TaskTile({
    super.key,
    required this.task,
    this.editing = false,
    this.onEdit,
    this.onSubtaskCreated,
    this.showList = false,
  });

  final TaskItem task;
  final bool editing;
  final ValueChanged<bool>? onEdit;
  final ValueChanged<TaskItem>? onSubtaskCreated;
  final bool showList;

  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> {
  bool _hover = false;
  bool _picking = false;

  Future<void> _pickDue(TasksStore store) async {
    final TaskItem task = widget.task;
    setState(() => _picking = true);
    final DateTime? d = await pickTaskDate(context, task.due);
    if (mounted) setState(() => _picking = false);
    if (d != null) {
      task.due = d;
      store.update(task);
    }
  }
  late final TextEditingController _title = TextEditingController(text: widget.task.title);
  late final TextEditingController _details = TextEditingController(text: widget.task.details);

  @override
  void didUpdateWidget(TaskTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.editing && !oldWidget.editing) {
      _title.text = widget.task.title;
      _details.text = widget.task.details;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  void _toggleDone(TasksStore store) {
    final TaskItem task = widget.task;
    final bool done = !task.done;
    store.setDone(task, done);
    if (done) {
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
        content: const Text('اكتملت المهمة'),
        action: SnackBarAction(label: 'تراجع', onPressed: () => store.setDone(task, false)),
      ));
    }
  }

  void _delete(TasksStore store) {
    widget.onEdit?.call(false);
    final List<TaskItem> removed = store.delete(widget.task);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
      content: const Text('حُذفت المهمة'),
      action: SnackBarAction(label: 'تراجع', onPressed: () => store.restoreTasks(removed)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final TasksStore store = context.workspace.tasks;
    final AppPalette palette = context.palette;
    final TaskItem task = widget.task;
    final Color accent = context.colors.primary;
    final bool overdue = taskOverdue(task);

    final Widget check = IconButton(
      tooltip: task.done ? 'إلغاء الإكمال' : 'وضع علامة «مكتملة»',
      visualDensity: VisualDensity.compact,
      onPressed: () => _toggleDone(store),
      icon: Icon(
        task.done
            ? Icons.check_rounded
            : (_hover ? Icons.check_circle_outline_rounded : Icons.radio_button_unchecked_rounded),
        color: task.done ? accent : palette.textSecondary,
        size: 22,
      ),
    );

    final Widget star = task.done
        ? const SizedBox(width: 8)
        : IconButton(
            tooltip: task.starred ? 'إزالة النجمة' : 'تمييز بنجمة',
            visualDensity: VisualDensity.compact,
            onPressed: () => store.toggleStar(task),
            icon: Icon(
              task.starred ? Icons.star_rounded : Icons.star_outline_rounded,
              color: task.starred ? AppColors.gold : (_hover ? palette.textMuted : Colors.transparent),
              size: 21,
            ),
          );

    if (widget.editing && !task.done) {
      return TapRegion(
        onTapOutside: (_) {
          if (!_picking) widget.onEdit?.call(false);
        },
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 8),
          decoration: BoxDecoration(
            color: fade(accent, context.isDark ? 0.12 : 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: fade(accent, 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  check,
                  Expanded(
                    child: TextField(
                      controller: _title,
                      autofocus: true,
                      style: TextStyle(fontSize: 15, color: palette.textPrimary, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(
                        hintText: 'العنوان',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onChanged: (String v) {
                        task.title = v;
                        store.update(task);
                      },
                      onSubmitted: (_) => widget.onEdit?.call(false),
                    ),
                  ),
                  star,
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 44, end: 12),
                child: TextField(
                  controller: _details,
                  minLines: 1,
                  maxLines: 6,
                  style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
                  decoration: const InputDecoration(
                    hintText: 'التفاصيل',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                  ),
                  onChanged: (String v) {
                    task.details = v;
                    store.update(task);
                  },
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 40, end: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    if (task.due != null)
                      TaskDueChip(
                        due: task.due!,
                        overdue: overdue,
                        onTap: () => _pickDue(store),
                        onClear: () {
                          task.due = null;
                          store.update(task);
                        },
                      )
                    else
                      ActionChip(
                        avatar: const Icon(Icons.event_outlined, size: 17),
                        label: const Text('موعد'),
                        onPressed: () => _pickDue(store),
                      ),
                    if (task.parentId == null)
                      ActionChip(
                        avatar: const Icon(Icons.subdirectory_arrow_left_rounded, size: 17),
                        label: const Text('مهمة فرعية'),
                        onPressed: () {
                          final TaskItem sub = store.addTask(task.listId, parentId: task.id);
                          widget.onSubtaskCreated?.call(sub);
                        },
                      ),
                    if (store.lists.length > 1 && task.parentId == null)
                      PopupMenuButton<String>(
                        tooltip: 'نقل إلى قائمة أخرى',
                        onSelected: (String id) => store.moveToList(task, id),
                        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                          for (final TaskList l in store.lists)
                            if (l.id != task.listId) PopupMenuItem<String>(value: l.id, child: Text(l.name)),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.drive_file_move_outline, size: 17),
                          label: Text(store.listById(task.listId)?.name ?? ''),
                        ),
                      ),
                    IconButton(
                      tooltip: 'حذف المهمة',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.delete_outline_rounded, color: palette.textMuted, size: 21),
                      onPressed: () => _delete(store),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: task.done ? null : () => widget.onEdit?.call(true),
        child: Container(
          color: _hover ? fade(palette.textMuted, 0.06) : Colors.transparent,
          padding: const EdgeInsetsDirectional.fromSTEB(6, 2, 4, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              check,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        task.title.trim().isEmpty ? '(بلا عنوان)' : task.title,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.35,
                          color: task.done ? palette.textMuted : palette.textPrimary,
                          decoration: task.done ? TextDecoration.lineThrough : null,
                          decorationColor: palette.textMuted,
                        ),
                      ),
                      if (task.details.trim().isNotEmpty && !task.done)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            task.details,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: palette.textMuted, height: 1.35),
                          ),
                        ),
                      if (task.done && task.doneAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('اكتملت: ${taskDueLabel(task.doneAt!)}',
                              style: TextStyle(fontSize: 12, color: palette.textMuted)),
                        ),
                      if (task.due != null && !task.done) ...<Widget>[
                        const SizedBox(height: 6),
                        TaskDueChip(due: task.due!, overdue: overdue),
                      ],
                      if (widget.showList)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(store.listById(task.listId)?.name ?? '',
                              style: TextStyle(fontSize: 12, color: palette.textMuted)),
                        ),
                    ],
                  ),
                ),
              ),
              star,
            ],
          ),
        ),
      ),
    );
  }
}

/// محرر مهمة جديدة يظهر أعلى القائمة: Enter يحفظ ويفتح سطراً جديداً، وEsc يغلق.
class NewTaskEditor extends StatefulWidget {
  const NewTaskEditor({super.key, required this.onSubmit, required this.onClose});

  final void Function(String title, String details, DateTime? due) onSubmit;
  final VoidCallback onClose;

  @override
  State<NewTaskEditor> createState() => _NewTaskEditorState();
}

class _NewTaskEditorState extends State<NewTaskEditor> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _details = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  DateTime? _due;
  bool _picking = false;

  Future<void> _pickDue() async {
    setState(() => _picking = true);
    final DateTime? d = await pickTaskDate(context, _due);
    if (!mounted) return;
    setState(() {
      _picking = false;
      if (d != null) _due = d;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _submit({bool close = false}) {
    if (_title.text.trim().isNotEmpty) {
      widget.onSubmit(_title.text, _details.text, _due);
      _title.clear();
      _details.clear();
      setState(() => _due = null);
    }
    if (close) {
      widget.onClose();
    } else {
      _titleFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Color accent = context.colors.primary;
    return TapRegion(
      onTapOutside: (_) {
        if (!_picking) _submit(close: true);
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () => _submit(close: true),
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(8, 4, 8, 6),
          padding: const EdgeInsetsDirectional.fromSTEB(6, 4, 8, 8),
          decoration: BoxDecoration(
            color: fade(accent, context.isDark ? 0.12 : 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: fade(accent, 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.radio_button_unchecked_rounded, color: palette.textMuted, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _title,
                      focusNode: _titleFocus,
                      autofocus: true,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: palette.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'العنوان',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 32),
                child: TextField(
                  controller: _details,
                  minLines: 1,
                  maxLines: 4,
                  style: TextStyle(fontSize: 13.5, color: palette.textSecondary),
                  decoration: const InputDecoration(
                    hintText: 'التفاصيل',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 28),
                child: Row(
                  children: <Widget>[
                    if (_due != null)
                      TaskDueChip(
                        due: _due!,
                        onTap: _pickDue,
                        onClear: () => setState(() => _due = null),
                      )
                    else ...<Widget>[
                      ActionChip(label: const Text('اليوم'), onPressed: () => setState(() => _due = DateTime.now())),
                      const SizedBox(width: 6),
                      ActionChip(
                        label: const Text('غداً'),
                        onPressed: () => setState(() => _due = DateTime.now().add(const Duration(days: 1))),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'اختيار موعد',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.event_outlined, color: palette.textSecondary, size: 21),
                        onPressed: _pickDue,
                      ),
                    ],
                    const Spacer(),
                    FilledButton(onPressed: _submit, child: const Text('إضافة')),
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

/// حوار «إنشاء مهمة» من الشريط الجانبي: يختار فيه المستخدم القائمة.
Future<void> showNewTaskDialog(BuildContext context) async {
  final TasksStore store = context.workspace.tasks;
  final TextEditingController title = TextEditingController();
  final TextEditingController details = TextEditingController();
  String listId = store.lists.first.id;
  DateTime? due;
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setState) {
        void save() {
          if (title.text.trim().isEmpty) return;
          store.addTask(listId, title: title.text, details: details.text, due: due);
          Navigator.of(dialogContext).pop();
        }

        return AlertDialog(
          title: const Text('مهمة جديدة'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  controller: title,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                  onSubmitted: (_) => save(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: details,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'التفاصيل'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: listId,
                  decoration: const InputDecoration(labelText: 'القائمة'),
                  items: <DropdownMenuItem<String>>[
                    for (final TaskList l in store.lists) DropdownMenuItem<String>(value: l.id, child: Text(l.name)),
                  ],
                  onChanged: (String? v) => setState(() => listId = v ?? listId),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: due == null
                      ? OutlinedButton.icon(
                          onPressed: () async {
                            final DateTime? d = await pickTaskDate(context, null);
                            if (d != null) setState(() => due = d);
                          },
                          icon: const Icon(Icons.event_outlined),
                          label: const Text('إضافة موعد'),
                        )
                      : TaskDueChip(
                          due: due!,
                          onTap: () async {
                            final DateTime? d = await pickTaskDate(context, due);
                            if (d != null) setState(() => due = d);
                          },
                          onClear: () => setState(() => due = null),
                        ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
            FilledButton(onPressed: save, child: const Text('حفظ')),
          ],
        );
      },
    ),
  );
}
