part of '../main.dart';

// -----------------------------------------------------------------------------
// companies/company_stats.dart — إحصائيات الشركة
// مقارنة الإيرادات والمصروفات بين الأيام أو الأسابيع أو الشهور، وتحليل المصروفات
// حسب البند (توزيع، وتطور كل بند عبر الفترات)، وبطاقات مقارنة بالفترة السابقة.
// الرسوم مرسومة بـ CustomPainter دون حزم إضافية، وتحترم «إخفاء الأرصدة».
// -----------------------------------------------------------------------------

enum StatsGrain { day, week, month }

class _Bucket {
  _Bucket(this.start, this.end, this.label, this.longLabel);

  final DateTime start;
  final DateTime end;
  final String label;
  final String longLabel;
  double income = 0;
  double expense = 0;
  final Map<String, double> byCategory = <String, double>{};
  final Map<String, double> incomeByCategory = <String, double>{};

  double get net => income - expense;
  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
}

List<_Bucket> _buildBuckets(StatsGrain grain, int count, DateTime now) {
  final DateTime today = AppDates.dateOnly(now);
  final List<_Bucket> list = <_Bucket>[];
  for (int i = count - 1; i >= 0; i--) {
    switch (grain) {
      case StatsGrain.day:
        final DateTime d = DateTime(today.year, today.month, today.day - i);
        list.add(_Bucket(d, DateTime(d.year, d.month, d.day + 1), '${d.day}/${d.month}', AppDates.dayMonthYear(d)));
      case StatsGrain.week:
        final Period p = AppDates.weekPeriod(DateTime(today.year, today.month, today.day - 7 * i));
        list.add(_Bucket(p.start, p.end, '${p.start.day}/${p.start.month}', AppDates.periodLabel(p, 1)));
      case StatsGrain.month:
        final DateTime m = DateTime(today.year, today.month - i);
        list.add(_Bucket(m, DateTime(m.year, m.month + 1), '${m.month}/${m.year % 100}', AppDates.monthYear(m)));
    }
  }
  return list;
}

/// الرسوم التي يمكن إظهارها وترتيبها من «تخصيص الرسوم».
class StatsChartDef {
  const StatsChartDef(this.id, this.title);

  final String id;
  final String title;
}

const List<StatsChartDef> kStatsCharts = <StatsChartDef>[
  StatsChartDef('compare', 'الإيرادات مقابل المصروفات'),
  StatsChartDef('stacked', 'تطور المصروفات حسب البند'),
  StatsChartDef('cumulative', 'الصافي التراكمي'),
  StatsChartDef('waterfall', 'من الإيرادات إلى الصافي (شلال)'),
  StatsChartDef('margin', 'هامش الربح'),
  StatsChartDef('trend', 'اتجاه الإيرادات والمصروفات'),
  StatsChartDef('breakdown', 'توزيع المصروفات'),
  StatsChartDef('topIncome', 'أكبر مصادر الإيرادات'),
  StatsChartDef('weekday', 'متوسط الحركة حسب يوم الأسبوع'),
  StatsChartDef('budget', 'الميزانية مقابل الفعلي'),
  StatsChartDef('heatmap', 'خريطة النشاط اليومي'),
  StatsChartDef('table', 'مقارنة الفترات'),
  StatsChartDef('comparison', 'مقارنة فترتين'),
];

/// الرسوم التي تأخذ العرض كاملاً حتى في الشاشات العريضة.
const Set<String> kFullWidthStatsCharts = <String>{'heatmap', 'table', 'comparison'};

class StatsChartPref {
  StatsChartPref(this.id, this.visible);

  final String id;
  bool visible;
}

/// حفظ ترتيب الرسوم وإظهارها على الجهاز (لا يُزامَن).
class StatsChartLayout {
  StatsChartLayout._();

  static const String _key = 'hesabati.stats.charts.v1';

  static List<StatsChartPref> defaults() =>
      <StatsChartPref>[for (final StatsChartDef d in kStatsCharts) StatsChartPref(d.id, true)];

  /// يدمج الترتيب المحفوظ مع الرسوم الحالية: يتجاهل المحذوف، ويضيف الجديد في آخر القائمة.
  static List<StatsChartPref> merge(List<StatsChartPref> saved) {
    final Set<String> known = <String>{for (final StatsChartDef d in kStatsCharts) d.id};
    final Set<String> seen = <String>{};
    final List<StatsChartPref> out = <StatsChartPref>[
      for (final StatsChartPref p in saved)
        if (known.contains(p.id) && seen.add(p.id)) p,
    ];
    for (final StatsChartDef d in kStatsCharts) {
      if (seen.add(d.id)) out.add(StatsChartPref(d.id, true));
    }
    return out;
  }

  static Future<List<StatsChartPref>> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null) return defaults();
      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      return merge(<StatsChartPref>[
        for (final dynamic e in list)
          if (e is Map && e['id'] is String) StatsChartPref(e['id'] as String, e['visible'] != false),
      ]);
    } catch (e) {
      debugPrint('Hesabati: failed to read chart layout: $e');
      return defaults();
    }
  }

  static Future<void> save(List<StatsChartPref> charts) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(<Map<String, dynamic>>[
          for (final StatsChartPref p in charts) <String, dynamic>{'id': p.id, 'visible': p.visible},
        ]),
      );
    } catch (e) {
      debugPrint('Hesabati: failed to save chart layout: $e');
    }
  }
}

/// نافذة اختيار الرسوم المعروضة وترتيبها. تعيد القائمة الجديدة عند الحفظ، أو null عند الإلغاء.
Future<List<StatsChartPref>?> showStatsChartSettings(BuildContext context, List<StatsChartPref> current) {
  final List<StatsChartPref> draft = <StatsChartPref>[for (final StatsChartPref p in current) StatsChartPref(p.id, p.visible)];
  final Map<String, StatsChartDef> byId = <String, StatsChartDef>{for (final StatsChartDef d in kStatsCharts) d.id: d};
  return showDialog<List<StatsChartPref>>(
    context: context,
    builder: (BuildContext dialogContext) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setState) => AlertDialog(
        title: const Text('تخصيص الرسوم البيانية'),
        content: SizedBox(
          width: 460,
          height: 420,
          child: Column(
            children: <Widget>[
              Text('فعّل الرسوم التي تريدها، واسحب من مقبض الترتيب لتغيير مكانها.',
                  style: TextStyle(fontSize: 12.5, color: context.palette.textMuted)),
              const SizedBox(height: 8),
              Expanded(
                child: ReorderableListView(
                  onReorder: (int oldIndex, int newIndex) => setState(() {
                    if (newIndex > oldIndex) newIndex -= 1;
                    draft.insert(newIndex, draft.removeAt(oldIndex));
                  }),
                  children: <Widget>[
                    for (final StatsChartPref p in draft)
                      CheckboxListTile(
                        key: ValueKey<String>(p.id),
                        value: p.visible,
                        title: Text(byId[p.id]?.title ?? p.id),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (bool? v) => setState(() => p.visible = v ?? p.visible),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => setState(() {
              draft
                ..clear()
                ..addAll(StatsChartLayout.defaults());
            }),
            child: const Text('إعادة الضبط'),
          ),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(draft), child: const Text('حفظ')),
        ],
      ),
    ),
  );
}

/// صف من رسمين جنباً إلى جنب (الثاني اختياري).
Widget _chartPair(Widget first, Widget? second) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: first),
        const SizedBox(width: 14),
        Expanded(child: second ?? const SizedBox()),
      ],
    );

/// الميزانية المستحقة عن مدى زمني: الميزانية الشهرية موزعة على أيام كل شهر.
double plannedForRange(double monthly, DateTime from, DateTime to) {
  double total = 0;
  for (DateTime d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
    total += monthly / DateTime(d.year, d.month + 1, 0).day;
  }
  return total;
}

/// سطر في جدول الميزانية: المخطط والفعلي لبند واحد.
class _BudgetLine {
  _BudgetLine(this.categoryId, this.planned, this.actual);

  final String categoryId;
  final double planned;
  final double actual;

  double get ratio => planned <= 0 ? 0 : actual / planned;
}

class CompanyStatsView extends StatefulWidget {
  const CompanyStatsView({super.key, required this.company});

  final Company company;

  @override
  State<CompanyStatsView> createState() => _CompanyStatsViewState();
}

class _CompanyStatsViewState extends State<CompanyStatsView> {
  StatsGrain _grain = StatsGrain.month;
  int _count = 12;
  int? _selected;

  // فترتان للمقارنة بينهما (تُختاران من القائمتين، والافتراضي: الفترة المحددة مقابل التي قبلها)
  int? _cmpA;
  int? _cmpB;

  // ترتيب الرسوم وإظهارها، ومقياس خريطة النشاط (0 الحركة، 1 الإيرادات، 2 المصروفات)
  List<StatsChartPref>? _charts;
  int _heatMetric = 0;

  @override
  void initState() {
    super.initState();
    StatsChartLayout.load().then((List<StatsChartPref> saved) {
      if (mounted) setState(() => _charts = saved);
    });
  }

  Future<void> _editBudgets() async {
    await showBudgetEditor(context, widget.company);
    if (mounted) setState(() {});
  }

  Future<void> _customize() async {
    final List<StatsChartPref>? result = await showStatsChartSettings(context, _charts ?? StatsChartLayout.defaults());
    if (result == null || !mounted) return;
    setState(() => _charts = result);
    await StatsChartLayout.save(result);
  }

  static const Map<StatsGrain, List<int>> _counts = <StatsGrain, List<int>>{
    StatsGrain.day: <int>[7, 14, 30, 60],
    StatsGrain.week: <int>[4, 8, 12, 26],
    StatsGrain.month: <int>[3, 6, 12, 24],
  };

  String _unit(int n) => switch (_grain) {
        StatsGrain.day => '${tr('آخر')} $n ${tr('يوم')}',
        StatsGrain.week => '${tr('آخر')} $n ${tr('أسبوع')}',
        StatsGrain.month => '${tr('آخر')} $n ${tr('شهر')}',
      };

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final AppPalette palette = context.palette;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;

    final List<_Bucket> buckets = _buildBuckets(_grain, _count, DateTime.now());
    final DateTime from = buckets.first.start, to = buckets.last.end;
    int b = 0;
    final List<CompanyEntry> all = store.entries(widget.company.id).reversed.toList();
    for (final CompanyEntry e in all) {
      if (e.date.isBefore(from) || !e.date.isBefore(to)) continue;
      while (b < buckets.length && !buckets[b].contains(e.date)) {
        b++;
      }
      if (b >= buckets.length) break;
      if (e.type == TxType.income) {
        buckets[b].income += e.amount;
        buckets[b].incomeByCategory[e.categoryId] = (buckets[b].incomeByCategory[e.categoryId] ?? 0) + e.amount;
      } else {
        buckets[b].expense += e.amount;
        buckets[b].byCategory[e.categoryId] = (buckets[b].byCategory[e.categoryId] ?? 0) + e.amount;
      }
    }

    // البنود الأعلى إنفاقاً في المدى كله: أكبر 6 تظهر بألوانها، والباقي «بنود أخرى».
    final Map<String, double> catTotals = <String, double>{};
    for (final _Bucket bk in buckets) {
      bk.byCategory.forEach((String k, double v) => catTotals[k] = (catTotals[k] ?? 0) + v);
    }
    final List<String> topCats = (catTotals.entries.toList()..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value)))
        .take(6)
        .map((MapEntry<String, double> e) => e.key)
        .toList();
    Color catColor(String id) => AppSwatches.at(store.categoryById(id)?.colorIndex ?? 11);
    String catName(String id) => tr(store.categoryById(id)?.name ?? 'أخرى');

    final double totalIncome = buckets.fold<double>(0, (double s, _Bucket x) => s + x.income);
    final double totalExpense = buckets.fold<double>(0, (double s, _Bucket x) => s + x.expense);
    final _Bucket last = buckets.last;
    final _Bucket prev = buckets[buckets.length - 2 < 0 ? 0 : buckets.length - 2];
    final _Bucket peak = buckets.reduce((_Bucket a, _Bucket b) => b.expense > a.expense ? b : a);
    final int sel = (_selected ?? buckets.length - 1).clamp(0, buckets.length - 1);
    final _Bucket focus = buckets[sel];

    String change(double now, double before) {
      if (before <= 0) return now > 0 ? tr('جديد') : '—';
      final double r = (now - before) / before;
      return '${r >= 0 ? '▲' : '▼'} ${Fmt.percent(r.abs())}';
    }

    final String periodWord = switch (_grain) {
      StatsGrain.day => tr('اليوم'),
      StatsGrain.week => tr('هذا الأسبوع'),
      StatsGrain.month => tr('هذا الشهر'),
    };

    final Widget controls = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        SizedBox(
          width: 300,
          child: SegmentedTabs<StatsGrain>(
            values: StatsGrain.values,
            selected: _grain,
            height: 40,
            labelOf: (StatsGrain g) => switch (g) {
              StatsGrain.day => 'أيام',
              StatsGrain.week => 'أسابيع',
              StatsGrain.month => 'شهور',
            },
            onChanged: (StatsGrain g) => setState(() {
              _grain = g;
              _count = _counts[g]![2];
              _selected = null;
            }),
          ),
        ),
        for (final int n in _counts[_grain]!)
          ChoiceChip(
            label: Text(_unit(n)),
            selected: _count == n,
            onSelected: (_) => setState(() {
              _count = n;
              _selected = null;
            }),
          ),
        IconButton(
          tooltip: 'ميزانية البنود',
          onPressed: _editBudgets,
          icon: Icon(Icons.account_balance_wallet_outlined, color: palette.textSecondary),
        ),
        IconButton(
          tooltip: 'تخصيص الرسوم',
          onPressed: _customize,
          icon: Icon(Icons.tune_rounded, color: palette.textSecondary),
        ),
      ],
    );

    final List<Widget> kpis = <Widget>[
      DeskStatCard(
        label: '${tr('مصروفات')} $periodWord',
        value: _money(context, last.expense, cur),
        icon: Icons.north_east_rounded,
        color: AppColors.expense,
        caption: '${change(last.expense, prev.expense)} ${tr('عن الفترة السابقة')}',
      ),
      DeskStatCard(
        label: '${tr('إيرادات')} $periodWord',
        value: _money(context, last.income, cur),
        icon: Icons.south_west_rounded,
        color: AppColors.income,
        caption: '${change(last.income, prev.income)} ${tr('عن الفترة السابقة')}',
      ),
      DeskStatCard(
        label: 'متوسط المصروفات',
        value: _money(context, totalExpense / buckets.length, cur),
        icon: Icons.functions_rounded,
        color: AppColors.transfer,
        caption: _unit(_count),
      ),
      DeskStatCard(
        label: 'أعلى فترة إنفاقاً',
        value: _money(context, peak.expense, cur),
        icon: Icons.trending_up_rounded,
        color: AppColors.gold,
        caption: peak.expense > 0 ? peak.longLabel : '—',
      ),
    ];

    Widget panel(String title, String? subtitle, Widget child) => DeskPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.textPrimary)),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
              ],
              const SizedBox(height: 14),
              child,
            ],
          ),
        );

    Widget legendDot(Color c, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 12.5, color: palette.textSecondary)),
          ],
        );

    // الرسم 1: الإيرادات مقابل المصروفات مع خط الصافي
    final Widget compare = panel(
      'الإيرادات مقابل المصروفات',
      'اضغط على أي فترة لعرض تفاصيلها',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(spacing: 16, runSpacing: 6, children: <Widget>[
            legendDot(AppColors.income, tr('الإيرادات')),
            legendDot(AppColors.expense, tr('المصروفات')),
            legendDot(palette.textPrimary, tr('الصافي')),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 260,
            child: _TapChart(
              count: buckets.length,
              onSelect: (int i) => setState(() => _selected = i),
              painter: _GroupedBarsPainter(
                buckets: buckets,
                selected: sel,
                income: AppColors.income,
                expense: AppColors.expense,
                netColor: palette.textPrimary,
                grid: palette.divider,
                label: palette.textMuted,
                hideValues: context.walletRead.settings.hideAmounts,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: palette.chip, borderRadius: BorderRadius.circular(12)),
            child: Wrap(
              spacing: 22,
              runSpacing: 6,
              children: <Widget>[
                Text(focus.longLabel, style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary)),
                Text('${tr('الإيرادات')}: ${_money(context, focus.income, cur)}', style: TextStyle(color: palette.incomeText)),
                Text('${tr('المصروفات')}: ${_money(context, focus.expense, cur)}', style: TextStyle(color: palette.expenseText)),
                Text('${tr('الصافي')}: ${_money(context, focus.net, cur)}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: focus.net >= 0 ? palette.incomeText : palette.expenseText)),
              ],
            ),
          ),
        ],
      ),
    );

    // الرسم 2: المصروفات مكدّسة حسب البند في كل فترة
    final Widget stacked = panel(
      'تطور المصروفات حسب البند',
      'كل عمود مقسّم على أكبر البنود في الفترة',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(spacing: 14, runSpacing: 6, children: <Widget>[
            for (final String id in topCats) legendDot(catColor(id), catName(id)),
            if (catTotals.length > topCats.length) legendDot(palette.textMuted, tr('بنود أخرى')),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 240,
            child: _TapChart(
              count: buckets.length,
              onSelect: (int i) => setState(() => _selected = i),
              painter: _StackedBarsPainter(
                buckets: buckets,
                selected: sel,
                categories: topCats,
                colorOf: catColor,
                other: palette.textMuted,
                grid: palette.divider,
                label: palette.textMuted,
              ),
            ),
          ),
        ],
      ),
    );

    // الرسم 3: توزيع المصروفات (دائري) + جدول البنود مع المقارنة بالفترة السابقة
    final List<MapEntry<String, double>> ranked = catTotals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));
    final Widget breakdown = panel(
      'توزيع المصروفات',
      _unit(_count),
      ranked.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Text('لا توجد مصروفات في هذا المدى', textAlign: TextAlign.center, style: TextStyle(color: palette.textMuted)),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: 190,
                  child: CustomPaint(
                    painter: _CompanyDonutPainter(
                      values: <double>[for (final MapEntry<String, double> e in ranked) e.value],
                      colors: <Color>[for (final MapEntry<String, double> e in ranked) catColor(e.key)],
                      track: palette.chip,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('الإجمالي', style: TextStyle(fontSize: 12, color: palette.textMuted)),
                          Text(_money(context, totalExpense, cur),
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                for (final MapEntry<String, double> e in ranked.take(10))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: <Widget>[
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: catColor(e.key), shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(catName(e.key), maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                        ),
                        SizedBox(
                          width: 54,
                          child: Text(Fmt.percent(totalExpense <= 0 ? 0 : e.value / totalExpense),
                              textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                        ),
                        SizedBox(
                          width: 120,
                          child: Text(_money(context, e.value, cur),
                              textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary)),
                        ),
                        SizedBox(
                          width: 74,
                          child: Text(
                            change(last.byCategory[e.key] ?? 0, prev.byCategory[e.key] ?? 0),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 12,
                              color: (last.byCategory[e.key] ?? 0) > (prev.byCategory[e.key] ?? 0)
                                  ? palette.expenseText
                                  : palette.incomeText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Text('السهم يقارن آخر فترة بالتي قبلها لكل بند', style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
              ],
            ),
    );

    // جدول المقارنة بين الفترات
    final Widget table = panel(
      'مقارنة الفترات',
      null,
      Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: <Widget>[
                Expanded(flex: 3, child: Text('الفترة', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.textMuted))),
                for (final String h in <String>['الإيرادات', 'المصروفات', 'الصافي', 'التغيّر'])
                  Expanded(
                    flex: 2,
                    child: Text(h, textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.textMuted)),
                  ),
              ],
            ),
          ),
          for (int i = buckets.length - 1; i >= 0; i--)
            InkWell(
              onTap: () => setState(() => _selected = i),
              child: Container(
                color: i == sel ? fade(context.brand, 0.08) : null,
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                child: Row(
                  children: <Widget>[
                    Expanded(flex: 3, child: Text(buckets[i].longLabel, style: TextStyle(color: palette.textPrimary, fontSize: 13.5))),
                    Expanded(flex: 2, child: Text(_money(context, buckets[i].income, cur), textAlign: TextAlign.end, style: TextStyle(color: palette.incomeText, fontSize: 13.5))),
                    Expanded(flex: 2, child: Text(_money(context, buckets[i].expense, cur), textAlign: TextAlign.end, style: TextStyle(color: palette.expenseText, fontSize: 13.5))),
                    Expanded(
                      flex: 2,
                      child: Text(_money(context, buckets[i].net, cur),
                          textAlign: TextAlign.end,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: buckets[i].net >= 0 ? palette.incomeText : palette.expenseText)),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(i == 0 ? '—' : change(buckets[i].expense, buckets[i - 1].expense),
                          textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                    ),
                  ],
                ),
              ),
            ),
          Divider(color: palette.divider),
          Row(
            children: <Widget>[
              Expanded(flex: 3, child: Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.w800, color: palette.textPrimary))),
              Expanded(flex: 2, child: Text(_money(context, totalIncome, cur), textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w800, color: palette.incomeText))),
              Expanded(flex: 2, child: Text(_money(context, totalExpense, cur), textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w800, color: palette.expenseText))),
              Expanded(
                flex: 2,
                child: Text(_money(context, totalIncome - totalExpense, cur),
                    textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w800, color: palette.textPrimary)),
              ),
              const Expanded(flex: 2, child: SizedBox()),
            ],
          ),
        ],
      ),
    );

    // قيم الصافي التراكمي (تُستخدم في الرسم التراكمي)
    final List<double> cumulativeValues = <double>[];
    double runningNet = 0;
    for (final _Bucket bk in buckets) {
      runningNet += bk.net;
      cumulativeValues.add(runningNet);
    }

    // شلال: من الإيرادات إلى الصافي عبر أكبر خمسة بنود مصروفات، والباقي «بنود أخرى»
    final List<_WfStep> waterfallSteps = <_WfStep>[_WfStep(tr('الإيرادات'), 0, totalIncome, AppColors.income)];
    double runningCash = totalIncome;
    for (final MapEntry<String, double> e in ranked.take(5)) {
      waterfallSteps.add(_WfStep(catName(e.key), runningCash, runningCash - e.value, AppColors.expense));
      runningCash -= e.value;
    }
    final double otherExpense =
        ranked.skip(5).fold<double>(0, (double s, MapEntry<String, double> e) => s + e.value);
    if (otherExpense > 0) {
      waterfallSteps.add(_WfStep(tr('بنود أخرى'), runningCash, runningCash - otherExpense, AppColors.expense));
      runningCash -= otherExpense;
    }
    waterfallSteps.add(_WfStep(tr('الصافي'), 0, runningCash, runningCash >= 0 ? AppColors.income : AppColors.expense));

    final Widget waterfall = panel(
      'من الإيرادات إلى الصافي',
      'كل عمود يوضح أثر البند على الرصيد، ويُقرأ من اليسار إلى اليمين',
      SizedBox(
        height: 240,
        child: _TapChart(
          count: waterfallSteps.length,
          onSelect: (int _) {},
          painter: _WaterfallPainter(
            steps: waterfallSteps,
            grid: palette.divider,
            label: palette.textMuted,
            hideValues: context.walletRead.settings.hideAmounts,
          ),
        ),
      ),
    );

    // هامش الربح: صافي كل فترة كنسبة من إيراداتها
    final List<double> marginValues = <double>[for (final _Bucket bk in buckets) bk.income > 0 ? bk.net / bk.income * 100 : 0];
    final double avgMargin = totalIncome > 0 ? (totalIncome - totalExpense) / totalIncome : 0;
    final Widget margin = panel(
      'هامش الربح',
      totalIncome > 0 ? 'المتوسط ${Fmt.percent(avgMargin)} · الصافي من كل فترة مقسوماً على إيراداتها' : 'لا توجد إيرادات في هذا المدى',
      SizedBox(
        height: 220,
        child: _TapChart(
          count: buckets.length,
          onSelect: (int i) => setState(() => _selected = i),
          painter: _LinePainter(
            buckets: buckets,
            values: marginValues,
            selected: sel,
            line: context.brand,
            grid: palette.divider,
            label: palette.textMuted,
            hideValues: false,
            fmt: (double v) => '${v.round()}%',
          ),
        ),
      ),
    );

    // الاتجاه: الإيرادات والمصروفات مع متوسط متحرك لثلاث فترات للصافي
    final List<double> incomeSeries = <double>[for (final _Bucket bk in buckets) bk.income];
    final List<double> expenseSeries = <double>[for (final _Bucket bk in buckets) bk.expense];
    final List<double> netSeries = <double>[for (final _Bucket bk in buckets) bk.net];
    final List<double> movingAvg = <double>[];
    for (int i = 0; i < netSeries.length; i++) {
      final int start = math.max(0, i - 2);
      double s = 0;
      for (int j = start; j <= i; j++) {
        s += netSeries[j];
      }
      movingAvg.add(s / (i - start + 1));
    }
    // الاتجاه العام: مقارنة متوسط النصف الثاني من المدى بمتوسط النصف الأول
    final int half = netSeries.length ~/ 2;
    double meanOf(List<double> xs) => xs.isEmpty ? 0 : xs.reduce((double a, double b) => a + b) / xs.length;
    final double firstHalf = meanOf(netSeries.sublist(0, half));
    final double secondHalf = meanOf(netSeries.sublist(half));
    final double relChange = (secondHalf - firstHalf) / math.max(firstHalf.abs(), 1);
    final String trendWord = relChange > 0.1 ? 'صعود' : (relChange < -0.1 ? 'هبوط' : 'استقرار');

    final Widget trend = panel(
      'اتجاه الإيرادات والمصروفات',
      'الاتجاه العام للصافي: ${tr(trendWord)}',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(spacing: 16, runSpacing: 6, children: <Widget>[
            legendDot(AppColors.income, tr('الإيرادات')),
            legendDot(AppColors.expense, tr('المصروفات')),
            legendDot(context.brand, tr('المتوسط المتحرك للصافي')),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 230,
            child: _TapChart(
              count: buckets.length,
              onSelect: (int i) => setState(() => _selected = i),
              painter: _TrendPainter(
                buckets: buckets,
                selected: sel,
                series: <_LineSeries>[
                  _LineSeries(incomeSeries, AppColors.income),
                  _LineSeries(expenseSeries, AppColors.expense),
                  _LineSeries(movingAvg, context.brand, width: 2.8),
                ],
                grid: palette.divider,
                label: palette.textMuted,
                hideValues: context.walletRead.settings.hideAmounts,
              ),
            ),
          ),
        ],
      ),
    );

    // أكبر مصادر الإيرادات في المدى
    final Map<String, double> incomeTotals = <String, double>{};
    for (final _Bucket bk in buckets) {
      bk.incomeByCategory.forEach((String k, double v) => incomeTotals[k] = (incomeTotals[k] ?? 0) + v);
    }
    final List<MapEntry<String, double>> rankedIncome = incomeTotals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));
    final double incomeSum = rankedIncome.fold<double>(0, (double s, MapEntry<String, double> e) => s + e.value);
    final Widget topIncome = panel(
      'أكبر مصادر الإيرادات',
      _unit(_count),
      rankedIncome.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Text('لا توجد إيرادات في هذا المدى', textAlign: TextAlign.center, style: TextStyle(color: palette.textMuted)),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final MapEntry<String, double> e in rankedIncome.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(catName(e.key), maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                            ),
                            Text(_money(context, e.value, cur), style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary)),
                            SizedBox(
                              width: 54,
                              child: Text(Fmt.percent(incomeSum <= 0 ? 0 : e.value / incomeSum),
                                  textAlign: TextAlign.end, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ProgressBar(value: incomeSum <= 0 ? 0 : e.value / incomeSum, color: catColor(e.key), height: 6),
                      ],
                    ),
                  ),
              ],
            ),
    );

    // خريطة النشاط اليومي: آخر 91 يوماً في المدى، كل يوم مربع يتلوّن بحجم الحركة
    final DateTime heatFrom = DateTime(to.year, to.month, to.day - 90);
    final DateTime heatStart = from.isBefore(heatFrom) ? heatFrom : from;
    int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
    final Map<int, List<double>> perDay = <int, List<double>>{};
    for (final CompanyEntry e in all) {
      if (e.date.isBefore(heatStart) || !e.date.isBefore(to)) continue;
      final List<double> v = perDay.putIfAbsent(dayKey(e.date), () => <double>[0, 0]);
      if (e.type == TxType.income) {
        v[0] += e.amount;
      } else {
        v[1] += e.amount;
      }
    }
    final List<DateTime> heatDays = <DateTime>[];
    for (DateTime d = heatStart; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
      heatDays.add(d);
    }
    double heatValue(List<double> v) => switch (_heatMetric) {
          0 => v[0] + v[1],
          1 => v[0],
          _ => v[1],
        };
    final double heatMax = heatDays.fold<double>(0, (double m, DateTime d) => math.max(m, heatValue(perDay[dayKey(d)] ?? <double>[0, 0])));
    final Color heatColor = switch (_heatMetric) {
      1 => AppColors.income,
      2 => AppColors.expense,
      _ => context.brand,
    };
    Widget heatCell(DateTime d) {
      final List<double> v = perDay[dayKey(d)] ?? <double>[0, 0];
      final double x = heatValue(v);
      final double t = heatMax <= 0 ? 0 : x / heatMax;
      return Tooltip(
        message: '${AppDates.dayMonthYear(d)}\n${tr('الإيرادات')}: ${_money(context, v[0], cur)}\n${tr('المصروفات')}: ${_money(context, v[1], cur)}',
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: x <= 0 ? palette.chip : heatColor.withValues(alpha: 0.2 + 0.8 * t),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      );
    }

    final Widget heatmap = panel(
      'خريطة النشاط اليومي',
      'مرّر المؤشر على أي يوم لرؤية إيراداته ومصروفاته',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(spacing: 8, runSpacing: 6, children: <Widget>[
            for (int m = 0; m < 3; m++)
              ChoiceChip(
                label: Text(tr(const <String>['الحركة', 'الإيرادات', 'المصروفات'][m])),
                selected: _heatMetric == m,
                onSelected: (_) => setState(() => _heatMetric = m),
              ),
          ]),
          const SizedBox(height: 14),
          Wrap(spacing: 4, runSpacing: 4, children: <Widget>[for (final DateTime d in heatDays) heatCell(d)]),
        ],
      ),
    );

    // الميزانية مقابل الفعلي لكل بند لديه ميزانية في الشركة
    final List<_BudgetLine> budgetLines = <_BudgetLine>[
      for (final CompanyBudget b in store.budgetsOf(widget.company.id))
        if (store.categoryById(b.categoryId) != null)
          _BudgetLine(b.categoryId, plannedForRange(b.monthly, from, to), catTotals[b.categoryId] ?? 0),
    ]..sort((_BudgetLine a, _BudgetLine b) => b.ratio.compareTo(a.ratio));
    final double budgetPlanned = budgetLines.fold<double>(0, (double s, _BudgetLine l) => s + l.planned);
    final double budgetActual = budgetLines.fold<double>(0, (double s, _BudgetLine l) => s + l.actual);
    final double unbudgeted = math.max(0, totalExpense - budgetActual);

    Widget budgetLineRow(_BudgetLine l) {
      final double ratio = l.ratio;
      final Color c = ratio >= 1
          ? palette.expenseText
          : ratio >= 0.9
              ? AppColors.expense
              : ratio >= 0.75
                  ? AppColors.gold
                  : palette.incomeText;
      final String status = ratio >= 1
          ? 'تجاوزت الميزانية بـ ${_money(context, l.actual - l.planned, cur)}'
          : ratio >= 0.9
              ? 'اقتربت من التجاوز'
              : ratio >= 0.75
                  ? 'تحذير: ${Fmt.percent(ratio)} من الميزانية'
                  : 'ضمن الميزانية';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(catName(l.categoryId), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                ),
                Text('${_money(context, l.actual, cur)} / ${_money(context, l.planned, cur)}',
                    style: TextStyle(fontSize: 13, color: palette.textSecondary)),
              ],
            ),
            const SizedBox(height: 5),
            ProgressBar(value: ratio.clamp(0, 1).toDouble(), color: c, height: 7),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Expanded(child: Text(status, style: TextStyle(fontSize: 12, color: c))),
                Text(Fmt.percent(ratio), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
              ],
            ),
          ],
        ),
      );
    }

    final Widget budget = panel(
      'الميزانية مقابل الفعلي',
      budgetLines.isEmpty ? 'لم تُحدَّد ميزانية بعد' : '${_unit(_count)} · الميزانية الشهرية موزعة على أيام المدى',
      budgetLines.isEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('حدّد ميزانية شهرية لكل بند لمتابعة الاستهلاك، وتنبيهك عند الاقتراب من التجاوز (75% و90%).',
                    style: TextStyle(fontSize: 13, color: palette.textSecondary)),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _editBudgets,
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('تحديد الميزانية'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 22,
                  runSpacing: 6,
                  children: <Widget>[
                    Text('المخطط: ${_money(context, budgetPlanned, cur)}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary)),
                    Text('الفعلي: ${_money(context, budgetActual, cur)}', style: TextStyle(color: palette.expenseText)),
                    Text('المتبقي: ${_money(context, budgetPlanned - budgetActual, cur)}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: budgetPlanned >= budgetActual ? palette.incomeText : palette.expenseText)),
                  ],
                ),
                Divider(color: palette.divider, height: 22),
                for (final _BudgetLine l in budgetLines) budgetLineRow(l),
                const SizedBox(height: 8),
                Text('مصروفات بدون ميزانية: ${_money(context, unbudgeted, cur)}',
                    style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _editBudgets,
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('تعديل الميزانية'),
                  ),
                ),
              ],
            ),
    );

    // الرسم 4: مقارنة أي فترتين ببعض (يوم بيوم عند عرض الأيام)
    final int ia = (_cmpA ?? sel).clamp(0, buckets.length - 1);
    final int ib = (_cmpB ?? (sel > 0 ? sel - 1 : sel)).clamp(0, buckets.length - 1);
    final _Bucket ca = buckets[ia];
    final _Bucket cb = buckets[ib];
    final List<String> cmpCats = <String>{...ca.byCategory.keys, ...cb.byCategory.keys}.toList()
      ..sort((String x, String y) {
        final double mx = math.max(ca.byCategory[x] ?? 0, cb.byCategory[x] ?? 0);
        final double my = math.max(ca.byCategory[y] ?? 0, cb.byCategory[y] ?? 0);
        return my.compareTo(mx);
      });

    Widget periodPicker(String title, int value, ValueChanged<int> onChanged) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: palette.chip, borderRadius: BorderRadius.circular(10)),
                child: DropdownButton<int>(
                  value: value,
                  isExpanded: true,
                  underline: const SizedBox(),
                  items: <DropdownMenuItem<int>>[
                    for (int i = buckets.length - 1; i >= 0; i--)
                      DropdownMenuItem<int>(value: i, child: Text(buckets[i].longLabel, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (int? v) {
                    if (v != null) setState(() => onChanged(v));
                  },
                ),
              ),
            ],
          ),
        );

    Widget cmpRow(String label, double a, double b, {required bool higherIsGood, bool bold = false}) {
      final double diff = a - b;
      final bool good = higherIsGood ? diff >= 0 : diff <= 0;
      final Color diffColor = diff == 0 ? palette.textMuted : (good ? palette.incomeText : palette.expenseText);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: <Widget>[
            Expanded(
              flex: 3,
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: palette.textPrimary)),
            ),
            Expanded(flex: 2, child: Text(_money(context, a, cur), textAlign: TextAlign.end, style: TextStyle(fontSize: 13, color: palette.textPrimary))),
            Expanded(flex: 2, child: Text(_money(context, b, cur), textAlign: TextAlign.end, style: TextStyle(fontSize: 13, color: palette.textSecondary))),
            Expanded(
              flex: 2,
              child: Text(_money(context, diff, cur),
                  textAlign: TextAlign.end, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: diffColor)),
            ),
            Expanded(flex: 2, child: Text(change(a, b), textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: palette.textMuted))),
          ],
        ),
      );
    }

    final Widget comparison = panel(
      'مقارنة فترتين',
      'اختر أي فترتين من القائمتين، وتُعرض الفروق بينهما بنداً بنداً',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              periodPicker('الفترة الأولى', ia, (int v) => _cmpA = v),
              const SizedBox(width: 12),
              periodPicker('الفترة الثانية', ib, (int v) => _cmpB = v),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(flex: 3, child: Text('البند', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textMuted))),
              Expanded(flex: 2, child: Text(ca.longLabel, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textMuted))),
              Expanded(flex: 2, child: Text(cb.longLabel, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textMuted))),
              Expanded(flex: 2, child: Text('الفرق', textAlign: TextAlign.end, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textMuted))),
              Expanded(flex: 2, child: Text('النسبة', textAlign: TextAlign.end, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: palette.textMuted))),
            ],
          ),
          Divider(color: palette.divider, height: 12),
          cmpRow('الإيرادات', ca.income, cb.income, higherIsGood: true),
          cmpRow('المصروفات', ca.expense, cb.expense, higherIsGood: false),
          cmpRow('الصافي', ca.net, cb.net, higherIsGood: true, bold: true),
          if (cmpCats.isNotEmpty) ...<Widget>[
            Divider(color: palette.divider, height: 18),
            Text('المصروفات حسب البند (أكبر ٨ بنود)', style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
            for (final String id in cmpCats.take(8))
              cmpRow(catName(id), ca.byCategory[id] ?? 0, cb.byCategory[id] ?? 0, higherIsGood: false),
          ],
          const SizedBox(height: 6),
          Text('الفرق = الفترة الأولى ناقص الفترة الثانية. الأخضر يعني تحسّناً، والأحمر يعني تراجعاً.',
              style: TextStyle(fontSize: 11.5, color: palette.textMuted)),
        ],
      ),
    );

    // الرسم 5: الصافي التراكمي عبر الفترات
    final Widget cumulative = panel(
      'الصافي التراكمي',
      'مجموع الفرق بين الإيرادات والمصروفات حتى كل فترة',
      SizedBox(
        height: 220,
        child: _TapChart(
          count: buckets.length,
          onSelect: (int i) => setState(() => _selected = i),
          painter: _LinePainter(
            buckets: buckets,
            values: cumulativeValues,
            selected: sel,
            line: context.brand,
            grid: palette.divider,
            label: palette.textMuted,
            hideValues: context.walletRead.settings.hideAmounts,
          ),
        ),
      ),
    );

    // الرسم 6: متوسط الإيرادات والمصروفات حسب يوم الأسبوع
    const List<String> weekdayNames = <String>['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
    const List<int> weekdayNumbers = <int>[6, 7, 1, 2, 3, 4, 5]; // DateTime.weekday: الاثنين=1 ... الأحد=7
    final List<_Bucket> weekdays = <_Bucket>[for (final String n in weekdayNames) _Bucket(from, to, n, n)];
    final List<int> occurrences = List<int>.filled(7, 0);
    for (DateTime d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
      occurrences[weekdayNumbers.indexOf(d.weekday)]++;
    }
    for (final CompanyEntry e in all) {
      if (e.date.isBefore(from) || !e.date.isBefore(to)) continue;
      final _Bucket w = weekdays[weekdayNumbers.indexOf(e.date.weekday)];
      if (e.type == TxType.income) {
        w.income += e.amount;
      } else {
        w.expense += e.amount;
      }
    }
    for (int k = 0; k < 7; k++) {
      if (occurrences[k] == 0) continue;
      weekdays[k]
        ..income /= occurrences[k]
        ..expense /= occurrences[k];
    }
    final _Bucket busiest = weekdays.reduce((_Bucket a, _Bucket b) => b.expense > a.expense ? b : a);

    final Widget weekdayChart = panel(
      'متوسط الحركة حسب يوم الأسبوع',
      busiest.expense > 0 ? 'أكثر يوم إنفاقاً: ${busiest.label}' : 'لا توجد مصروفات في هذا المدى',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(spacing: 16, runSpacing: 6, children: <Widget>[
            legendDot(AppColors.income, tr('الإيرادات')),
            legendDot(AppColors.expense, tr('المصروفات')),
            legendDot(palette.textPrimary, tr('الصافي')),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 220,
            child: _TapChart(
              count: weekdays.length,
              onSelect: (int _) {},
              painter: _GroupedBarsPainter(
                buckets: weekdays,
                selected: -1,
                income: AppColors.income,
                expense: AppColors.expense,
                netColor: palette.textPrimary,
                grid: palette.divider,
                label: palette.textMuted,
                hideValues: context.walletRead.settings.hideAmounts,
              ),
            ),
          ),
        ],
      ),
    );

    // ترتيب الرسوم وإظهارها حسب ما اختاره المستخدم من «تخصيص الرسوم»
    final Map<String, Widget> slots = <String, Widget>{
      'compare': compare,
      'stacked': stacked,
      'cumulative': cumulative,
      'waterfall': waterfall,
      'margin': margin,
      'trend': trend,
      'breakdown': breakdown,
      'topIncome': topIncome,
      'weekday': weekdayChart,
      'budget': budget,
      'heatmap': heatmap,
      'table': table,
      'comparison': comparison,
    };
    final List<Widget> chartRows = <Widget>[];
    Widget? halfPending;
    for (final StatsChartPref p in _charts ?? StatsChartLayout.defaults()) {
      final Widget? w = slots[p.id];
      if (!p.visible || w == null) continue;
      if (!wide || kFullWidthStatsCharts.contains(p.id)) {
        if (halfPending != null) chartRows.add(_chartPair(halfPending, null));
        halfPending = null;
        chartRows.add(w);
      } else if (halfPending == null) {
        halfPending = w;
      } else {
        chartRows.add(_chartPair(halfPending, w));
        halfPending = null;
      }
    }
    if (halfPending != null) chartRows.add(_chartPair(halfPending, null));

    return _KeyboardScroll(
      builder: (ScrollController controller) => SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            controls,
            const SizedBox(height: 14),
            if (wide)
              Row(children: <Widget>[
                for (int i = 0; i < kpis.length; i++) ...<Widget>[if (i > 0) const SizedBox(width: 14), Expanded(child: kpis[i])],
              ])
            else
              ...kpis.map((Widget k) => Padding(padding: const EdgeInsets.only(bottom: 10), child: k)),
            const SizedBox(height: 14),
            for (final Widget w in chartRows) ...<Widget>[w, const SizedBox(height: 14)],
          ],
        ),
      ),
    );
  }
}

/// يحوّل موضع الضغط/المرور إلى رقم الفترة.
/// خط لقيم متتالية لكل فترة (الصافي التراكمي، وهامش الربح...) مع منطقة ملوّنة تحته.
class _LinePainter extends _ChartPainter {
  _LinePainter({
    required this.buckets,
    required this.values,
    required this.selected,
    required this.line,
    required this.grid,
    required this.label,
    required this.hideValues,
    this.fmt,
  });

  final List<_Bucket> buckets;
  final List<double> values;
  final int selected;
  final Color line, grid, label;
  final bool hideValues;
  final String Function(double)? fmt;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = plotRect(size);
    final int n = buckets.length;
    final List<double> cum = values;
    final double lo = math.min(0, cum.reduce((double a, double b) => math.min(a, b)));
    final double hi = math.max(0, cum.reduce((double a, double b) => math.max(a, b)));
    final double span = niceMax(hi - lo);
    double yOf(double v) => r.bottom - r.height * (v - lo) / span;

    for (int k = 0; k <= 4; k++) {
      final double v = lo + span * k / 4;
      final double y = yOf(v);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), Paint()..color = grid..strokeWidth = 1);
      final String shown = hideValues ? '••' : (fmt?.call(v) ?? short(v));
      text(canvas, shown, Offset(rtl ? r.right + 6 : r.left - 6, y), label, center: false, alignEnd: !rtl);
    }

    final double zero = yOf(0);
    canvas.drawLine(Offset(r.left, zero), Offset(r.right, zero), Paint()..color = label.withValues(alpha: 0.5)..strokeWidth = 1);

    final Path path = Path();
    final Path area = Path();
    for (int i = 0; i < n; i++) {
      final double x = slotX(r, i, n);
      final double y = yOf(cum[i]);
      if (i == 0) {
        path.moveTo(x, y);
        area.moveTo(x, zero);
      } else {
        path.lineTo(x, y);
      }
      area.lineTo(x, y);
    }
    area.lineTo(slotX(r, n - 1, n), zero);
    area.close();
    canvas.drawPath(area, Paint()..color = line.withValues(alpha: 0.12));
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2);

    if (selected >= 0 && selected < n) {
      canvas.drawCircle(Offset(slotX(r, selected, n), yOf(cum[selected])), 5, Paint()..color = line);
    }
    xLabels(canvas, r, buckets, label, selected);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// خطوة في مخطط الشلال: من قيمة إلى قيمة (الرصيد قبل البند وبعده).
class _WfStep {
  _WfStep(this.label, this.from, this.to, this.color);

  final String label;
  final double from;
  final double to;
  final Color color;
}

/// مخطط الشلال: أعمدة عائمة تبيّن أثر كل بند على الرصيد الجاري.
class _WaterfallPainter extends _ChartPainter {
  _WaterfallPainter({required this.steps, required this.grid, required this.label, required this.hideValues});

  final List<_WfStep> steps;
  final Color grid;
  final Color label;
  final bool hideValues;

  String _cut(String s) => s.characters.length > 9 ? '${s.characters.take(8)}…' : s;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = plotRect(size);
    final int n = steps.length;
    double lo = 0, hi = 0;
    for (final _WfStep s in steps) {
      lo = math.min(lo, math.min(s.from, s.to));
      hi = math.max(hi, math.max(s.from, s.to));
    }
    final double span = niceMax(hi - lo);
    double yOf(double v) => r.bottom - r.height * (v - lo) / span;

    for (int k = 0; k <= 4; k++) {
      final double v = lo + span * k / 4;
      final double y = yOf(v);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), Paint()..color = grid..strokeWidth = 1);
      text(canvas, hideValues ? '••' : short(v), Offset(rtl ? r.right + 6 : r.left - 6, y), label,
          center: false, alignEnd: !rtl);
    }

    final double slot = r.width / n;
    final double bw = math.min(36, slot * 0.6);
    final double dir = rtl ? -1 : 1; // اتجاه الخطوة التالية على المحور الأفقي
    final Paint connector = Paint()
      ..color = label.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (int i = 0; i < n; i++) {
      final _WfStep s = steps[i];
      final double cx = slotX(r, i, n);
      final double top = yOf(math.max(s.from, s.to));
      final double bottom = yOf(math.min(s.from, s.to));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - bw / 2, top, cx + bw / 2, math.max(bottom, top + 1.5)),
          const Radius.circular(4),
        ),
        Paint()..color = s.color,
      );
      if (i + 1 < n) {
        final double y = yOf(s.to);
        final double nx = slotX(r, i + 1, n);
        canvas.drawLine(Offset(cx + dir * bw / 2, y), Offset(nx - dir * bw / 2, y), connector);
      }
      text(canvas, _cut(s.label), Offset(cx, r.bottom + _kLabelHeight / 2 + 2), label);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

/// سلسلة بيانات في رسم الاتجاه.
class _LineSeries {
  _LineSeries(this.values, this.color, {this.width = 2});

  final List<double> values;
  final Color color;
  final double width;
}

/// رسم اتجاه بعدة سلاسل على محور مشترك.
class _TrendPainter extends _ChartPainter {
  _TrendPainter({
    required this.buckets,
    required this.selected,
    required this.series,
    required this.grid,
    required this.label,
    required this.hideValues,
  });

  final List<_Bucket> buckets;
  final int selected;
  final List<_LineSeries> series;
  final Color grid;
  final Color label;
  final bool hideValues;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = plotRect(size);
    final int n = buckets.length;
    double lo = 0, hi = 0;
    for (final _LineSeries s in series) {
      for (final double v in s.values) {
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    final double span = niceMax(hi - lo);
    double yOf(double v) => r.bottom - r.height * (v - lo) / span;

    for (int k = 0; k <= 4; k++) {
      final double v = lo + span * k / 4;
      final double y = yOf(v);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), Paint()..color = grid..strokeWidth = 1);
      text(canvas, hideValues ? '••' : short(v), Offset(rtl ? r.right + 6 : r.left - 6, y), label,
          center: false, alignEnd: !rtl);
    }

    for (final _LineSeries s in series) {
      final Path path = Path();
      for (int i = 0; i < n; i++) {
        final double x = slotX(r, i, n);
        final double y = yOf(s.values[i]);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.width
          ..strokeJoin = StrokeJoin.round,
      );
    }
    xLabels(canvas, r, buckets, label, selected);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _TapChart extends StatelessWidget {
  const _TapChart({required this.count, required this.onSelect, required this.painter});

  final int count;
  final ValueChanged<int> onSelect;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final bool rtl = Directionality.of(context) == TextDirection.rtl;
        int indexAt(double dx) {
          final double plot = c.maxWidth - _kAxisWidth;
          double x = dx - (rtl ? 0 : _kAxisWidth);
          if (rtl) x = plot - x;
          return (x / plot * count).floor().clamp(0, count - 1);
        }

        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTapDown: (TapDownDetails d) => onSelect(indexAt(d.localPosition.dx)),
            child: CustomPaint(size: Size(c.maxWidth, c.maxHeight), painter: _Directional(painter, rtl)),
          ),
        );
      },
    );
  }
}

const double _kAxisWidth = 56;
const double _kLabelHeight = 22;

/// يمرّر اتجاه الكتابة للرسّام (في العربية تبدأ الفترات من اليمين).
class _Directional extends CustomPainter {
  _Directional(this.inner, this.rtl);

  final CustomPainter inner;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (inner is _ChartPainter) (inner as _ChartPainter).rtl = rtl;
    inner.paint(canvas, size);
  }

  @override
  bool shouldRepaint(_Directional old) => true;
}

abstract class _ChartPainter extends CustomPainter {
  bool rtl = false;

  /// قيمة «مقربة» لأعلى المحور.
  double niceMax(double v) {
    if (v <= 0) return 1;
    final double p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final double m in <double>[1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) {
      if (m * p >= v) return m * p;
    }
    return 10 * p;
  }

  String short(double v) {
    final double a = v.abs();
    if (a >= 1e6) return '${Fmt.plain((v / 1e6 * 10).roundToDouble() / 10)}M';
    if (a >= 1e3) return '${Fmt.plain((v / 1e3 * 10).roundToDouble() / 10)}K';
    return Fmt.plain(v.roundToDouble());
  }

  void text(Canvas canvas, String s, Offset at, Color color, {double size = 10.5, bool center = true, bool alignEnd = false}) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size, fontFamily: kFontFamily)),
      textDirection: TextDirection.ltr,
    )..layout();
    final double dx = center ? at.dx - tp.width / 2 : (alignEnd ? at.dx - tp.width : at.dx);
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  /// منطقة الرسم: المحور الرأسي على اليسار في الإنجليزية وعلى اليمين في العربية.
  Rect plotRect(Size size) => rtl
      ? Rect.fromLTRB(0, 8, size.width - _kAxisWidth, size.height - _kLabelHeight)
      : Rect.fromLTRB(_kAxisWidth, 8, size.width, size.height - _kLabelHeight);

  double slotX(Rect r, int i, int n) {
    final double w = r.width / n;
    return rtl ? r.right - w * (i + 0.5) : r.left + w * (i + 0.5);
  }

  void axis(Canvas canvas, Size size, Rect r, double max, Color grid, Color label, {bool hide = false}) {
    final Paint g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (int k = 0; k <= 4; k++) {
      final double y = r.bottom - r.height * k / 4;
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), g);
      text(canvas, hide ? '••' : short(max * k / 4), Offset(rtl ? r.right + 6 : r.left - 6, y), label,
          center: false, alignEnd: !rtl);
    }
  }

  void xLabels(Canvas canvas, Rect r, List<_Bucket> b, Color label, int selected) {
    final int n = b.length;
    final int step = (n / 12).ceil().clamp(1, 100);
    for (int i = 0; i < n; i++) {
      if (i % step != 0 && i != selected && i != n - 1) continue;
      text(canvas, b[i].label, Offset(slotX(r, i, n), r.bottom + _kLabelHeight / 2 + 2), label);
    }
  }
}

class _GroupedBarsPainter extends _ChartPainter {
  _GroupedBarsPainter({
    required this.buckets,
    required this.selected,
    required this.income,
    required this.expense,
    required this.netColor,
    required this.grid,
    required this.label,
    required this.hideValues,
  });

  final List<_Bucket> buckets;
  final int selected;
  final Color income, expense, netColor, grid, label;
  final bool hideValues;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = plotRect(size);
    final int n = buckets.length;
    final double max = niceMax(buckets.fold<double>(0, (double m, _Bucket b) => math.max(m, math.max(b.income, b.expense))));
    axis(canvas, size, r, max, grid, label, hide: hideValues);
    final double slot = r.width / n;
    final double bw = math.min(22, slot * 0.36);
    final Paint sel = Paint()..color = grid.withValues(alpha: 0.6);
    final Path net = Path();
    for (int i = 0; i < n; i++) {
      final double cx = slotX(r, i, n);
      if (i == selected) canvas.drawRect(Rect.fromCenter(center: Offset(cx, r.center.dy), width: slot, height: r.height), sel);
      final double hi = r.height * buckets[i].income / max;
      final double he = r.height * buckets[i].expense / max;
      final double first = rtl ? cx + 1 : cx - bw - 1;
      final double second = rtl ? cx - bw - 1 : cx + 1;
      canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(first, r.bottom - hi, bw, hi), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..color = income);
      canvas.drawRRect(
          RRect.fromRectAndCorners(Rect.fromLTWH(second, r.bottom - he, bw, he), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..color = expense);
      final double ny = r.bottom - r.height * (buckets[i].net.clamp(0, max)) / max;
      if (i == 0) {
        net.moveTo(cx, ny);
      } else {
        net.lineTo(cx, ny);
      }
    }
    canvas.drawPath(
        net,
        Paint()
          ..color = netColor.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    xLabels(canvas, r, buckets, label, selected);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _StackedBarsPainter extends _ChartPainter {
  _StackedBarsPainter({
    required this.buckets,
    required this.selected,
    required this.categories,
    required this.colorOf,
    required this.other,
    required this.grid,
    required this.label,
  });

  final List<_Bucket> buckets;
  final int selected;
  final List<String> categories;
  final Color Function(String id) colorOf;
  final Color other, grid, label;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = plotRect(size);
    final int n = buckets.length;
    final double max = niceMax(buckets.fold<double>(0, (double m, _Bucket b) => math.max(m, b.expense)));
    axis(canvas, size, r, max, grid, label);
    final double slot = r.width / n;
    final double bw = math.min(34, slot * 0.6);
    for (int i = 0; i < n; i++) {
      final double cx = slotX(r, i, n);
      if (i == selected) {
        canvas.drawRect(Rect.fromCenter(center: Offset(cx, r.center.dy), width: slot, height: r.height),
            Paint()..color = grid.withValues(alpha: 0.6));
      }
      double y = r.bottom;
      double rest = buckets[i].expense;
      for (final String id in categories) {
        final double v = buckets[i].byCategory[id] ?? 0;
        if (v <= 0) continue;
        rest -= v;
        final double h = r.height * v / max;
        canvas.drawRect(Rect.fromLTWH(cx - bw / 2, y - h, bw, h), Paint()..color = colorOf(id));
        y -= h;
      }
      if (rest > 0.0001) {
        final double h = r.height * rest / max;
        canvas.drawRect(Rect.fromLTWH(cx - bw / 2, y - h, bw, h), Paint()..color = other.withValues(alpha: 0.6));
      }
    }
    xLabels(canvas, r, buckets, label, selected);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _CompanyDonutPainter extends CustomPainter {
  _CompanyDonutPainter({required this.values, required this.colors, required this.track});

  final List<double> values;
  final List<Color> colors;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final double total = values.fold<double>(0, (double s, double v) => s + v);
    final double radius = math.min(size.width, size.height) / 2 - 8;
    final Rect rect = Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    final double stroke = radius * 0.32;
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke);
    if (total <= 0) return;
    double start = -math.pi / 2;
    for (int i = 0; i < values.length; i++) {
      final double sweep = math.pi * 2 * values[i] / total;
      canvas.drawArc(rect, start, math.max(sweep - 0.02, 0.001), false, Paint()
        ..color = colors[i]
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_CompanyDonutPainter old) => true;
}
