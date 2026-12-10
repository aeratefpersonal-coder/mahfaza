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
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(flex: 3, child: Column(children: <Widget>[compare, const SizedBox(height: 14), stacked])),
                  const SizedBox(width: 14),
                  Expanded(flex: 2, child: breakdown),
                ],
              )
            else ...<Widget>[compare, const SizedBox(height: 14), stacked, const SizedBox(height: 14), breakdown],
            const SizedBox(height: 14),
            table,
          ],
        ),
      ),
    );
  }
}

/// يحوّل موضع الضغط/المرور إلى رقم الفترة.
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
