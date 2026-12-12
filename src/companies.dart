part of '../main.dart';

// -----------------------------------------------------------------------------
// companies/companies.dart — الشركات
// ملف لكل شركة، وفيه الإيرادات والمصروفات، وبنود خاصة بكل شركة (رواتب، إيجار...)
// يضيفها المستخدم ويعدّلها، مع إجماليات وتحليل حسب البند لأي شهر أو سنة.
// -----------------------------------------------------------------------------

/// أقصى حجم للشعار قبل ترميزه (يُحفظ داخل بيانات الشركة فيُزامَن معها).
const int kMaxLogoBytes = 300 * 1024;

class Company {
  Company({
    String? id,
    required this.name,
    this.colorIndex = 14,
    this.note = '',
    this.address = '',
    this.activity = '',
    this.capital = 0,
    this.logo = '',
    DateTime? createdAt,
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now();

  factory Company.fromJson(Map<String, dynamic> json) => Company(
        id: json['id'] is String ? json['id'] as String : null,
        name: jsonString(json['name'], 'شركة'),
        colorIndex: jsonInt(json['color'], 14),
        note: jsonString(json['note']),
        address: jsonString(json['address']),
        activity: jsonString(json['activity']),
        capital: jsonDouble(json['capital']),
        logo: jsonString(json['logo']),
        createdAt: jsonDate(json['createdAt']),
      );

  final String id;
  String name;
  int colorIndex;
  String note;
  String address;
  String activity;

  /// رأس مال التأسيس.
  double capital;

  /// الشعار مرمّزاً بـ base64 (فارغ إن لم يُرفع شعار).
  String logo;
  final DateTime createdAt;

  String get initial => name.trim().isEmpty ? '؟' : name.trim().characters.first;

  bool get hasDetails => activity.isNotEmpty || address.isNotEmpty || capital > 0;

  Uint8List? _logoBytes;
  String? _logoSource;

  /// بايتات الشعار بعد فكّ الترميز، مع التخزين المؤقت حتى لا يُفكّ في كل إعادة رسم.
  Uint8List? get logoBytes {
    if (logo.isEmpty) return null;
    if (!identical(_logoSource, logo)) {
      _logoSource = logo;
      try {
        _logoBytes = base64Decode(logo);
      } catch (_) {
        _logoBytes = null;
      }
    }
    return _logoBytes;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'color': colorIndex,
        'note': note,
        'address': address,
        'activity': activity,
        'capital': capital,
        'logo': logo,
        'createdAt': createdAt.toIso8601String(),
      };
}

class CompanyCategory {
  CompanyCategory({
    String? id,
    required this.companyId,
    required this.type,
    required this.name,
    this.colorIndex = 11,
    this.isOther = false,
    this.order = 0,
  }) : id = id ?? newId();

  factory CompanyCategory.fromJson(Map<String, dynamic> json) => CompanyCategory(
        id: json['id'] is String ? json['id'] as String : null,
        companyId: jsonString(json['companyId']),
        type: jsonString(json['type']) == 'income' ? TxType.income : TxType.expense,
        name: jsonString(json['name'], 'بند'),
        colorIndex: jsonInt(json['color'], 11),
        isOther: jsonBool(json['isOther']),
        order: jsonInt(json['order']),
      );

  final String id;
  final String companyId;
  final TxType type;
  String name;
  int colorIndex;
  final bool isOther;
  int order;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'companyId': companyId,
        'type': type == TxType.income ? 'income' : 'expense',
        'name': name,
        'color': colorIndex,
        'isOther': isOther,
        'order': order,
      };
}

class CompanyEntry {
  CompanyEntry({
    String? id,
    required this.companyId,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.date,
    this.note = '',
    this.party = '',
    DateTime? createdAt,
  })  : id = id ?? newId(),
        createdAt = createdAt ?? DateTime.now();

  factory CompanyEntry.fromJson(Map<String, dynamic> json) => CompanyEntry(
        id: json['id'] is String ? json['id'] as String : null,
        companyId: jsonString(json['companyId']),
        type: jsonString(json['type']) == 'income' ? TxType.income : TxType.expense,
        amount: jsonDouble(json['amount']),
        categoryId: jsonString(json['categoryId']),
        date: jsonDate(json['date']) ?? DateTime.now(),
        note: jsonString(json['note']),
        party: jsonString(json['party']),
        createdAt: jsonDate(json['createdAt']),
      );

  final String id;
  final String companyId;
  TxType type;
  double amount;
  String categoryId;
  DateTime date;
  String note;
  String party;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'companyId': companyId,
        'type': type == TxType.income ? 'income' : 'expense',
        'amount': amount,
        'categoryId': categoryId,
        'date': AppDates.isoDate(date),
        'note': note,
        'party': party,
        'createdAt': createdAt.toIso8601String(),
      };
}

class CompanyTotals {
  const CompanyTotals({this.income = 0, this.expense = 0, this.incomeCount = 0, this.expenseCount = 0});

  final double income;
  final double expense;
  final int incomeCount;
  final int expenseCount;

  double get net => income - expense;
}

/// ميزانية شهرية لبند مصروفات في شركة. البند الواحد له ميزانية واحدة كحد أقصى.
class CompanyBudget {
  CompanyBudget({required this.companyId, required this.categoryId, required this.monthly});

  factory CompanyBudget.fromJson(Map<String, dynamic> json) => CompanyBudget(
        companyId: jsonString(json['companyId']),
        categoryId: jsonString(json['categoryId']),
        monthly: jsonDouble(json['monthly']),
      );

  final String companyId;
  final String categoryId;

  /// المبلغ المخصص للبند في الشهر الواحد.
  double monthly;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'companyId': companyId,
        'categoryId': categoryId,
        'monthly': monthly,
      };
}

class CompaniesStore extends JsonSectionStore {
  CompaniesStore() : super('hesabati.companies.v1');

  /// البنود التي تبدأ بها كل شركة جديدة (يمكن تعديلها وحذفها وإضافة غيرها).
  static const List<String> defaultExpenseCategories = <String>[
    'رواتب وأجور',
    'إيجار',
    'كهرباء ومياه وغاز',
    'إنترنت واتصالات',
    'مستلزمات تشغيل',
    'صيانة وإصلاحات',
    'نقل ومواصلات',
    'تسويق وإعلان',
    'رسوم حكومية وضرائب',
    'أتعاب مهنية',
    'ضيافة ونظافة',
    'مصروفات بنكية',
  ];

  static const List<String> defaultIncomeCategories = <String>['مبيعات وخدمات'];

  final List<Company> _companies = <Company>[];
  final List<CompanyCategory> _categories = <CompanyCategory>[];
  final List<CompanyEntry> _entries = <CompanyEntry>[];
  final List<CompanyBudget> _budgets = <CompanyBudget>[];

  List<Company> get companies => List<Company>.unmodifiable(_companies);

  @override
  void clear() {
    _companies.clear();
    _categories.clear();
    _entries.clear();
    _budgets.clear();
  }

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': 1,
        'companies': _companies.map((Company c) => c.toJson()).toList(),
        'categories': _categories.map((CompanyCategory c) => c.toJson()).toList(),
        'entries': _entries.map((CompanyEntry e) => e.toJson()).toList(),
        'budgets': _budgets.map((CompanyBudget b) => b.toJson()).toList(),
      };

  @override
  void readJson(Map<String, dynamic> json) {
    _companies.addAll(jsonList(json['companies']).map(Company.fromJson));
    final Set<String> ids = _companies.map((Company c) => c.id).toSet();
    _categories.addAll(jsonList(json['categories']).map(CompanyCategory.fromJson).where((CompanyCategory c) => ids.contains(c.companyId)));
    _entries.addAll(jsonList(json['entries']).map(CompanyEntry.fromJson).where((CompanyEntry e) => ids.contains(e.companyId)));
    _budgets.addAll(jsonList(json['budgets']).map(CompanyBudget.fromJson).where((CompanyBudget b) => ids.contains(b.companyId)));
  }

  @override
  void afterLoad() {
    // كل عملية يجب أن يكون لها بند موجود من نوعها؛ وإلا تنتقل إلى «أخرى».
    for (final CompanyEntry e in _entries) {
      final CompanyCategory? c = categoryById(e.categoryId);
      if (c == null || c.companyId != e.companyId || c.type != e.type) {
        e.categoryId = otherCategory(e.companyId, e.type).id;
      }
    }
    // الميزانية لبند موجود فقط.
    _budgets.removeWhere((CompanyBudget b) => categoryById(b.categoryId) == null);
  }

  // ---------------------------------------------------------------------------
  // الميزانيات
  // ---------------------------------------------------------------------------

  List<CompanyBudget> budgetsOf(String companyId) =>
      _budgets.where((CompanyBudget b) => b.companyId == companyId).toList();

  double? monthlyBudget(String categoryId) {
    for (final CompanyBudget b in _budgets) {
      if (b.categoryId == categoryId) return b.monthly;
    }
    return null;
  }

  /// يضبط الميزانية الشهرية للبند؛ القيمة صفر أو أقل تلغي الميزانية.
  void setMonthlyBudget(String companyId, String categoryId, double monthly) {
    _budgets.removeWhere((CompanyBudget b) => b.categoryId == categoryId);
    if (monthly > 0) {
      _budgets.add(CompanyBudget(companyId: companyId, categoryId: categoryId, monthly: monthly));
    }
    changed();
  }

  Company? byId(String? id) {
    for (final Company c in _companies) {
      if (c.id == id) return c;
    }
    return null;
  }

  Company addCompany(String name, {int colorIndex = 14, String note = ''}) {
    final Company company = Company(name: name.trim(), colorIndex: colorIndex, note: note.trim());
    _companies.add(company);
    int order = 0;
    for (final String n in defaultExpenseCategories) {
      _categories.add(CompanyCategory(
        companyId: company.id,
        type: TxType.expense,
        name: n,
        colorIndex: order % AppSwatches.all.length,
        order: order,
      ));
      order++;
    }
    for (final String n in defaultIncomeCategories) {
      _categories.add(CompanyCategory(companyId: company.id, type: TxType.income, name: n, colorIndex: 13, order: order++));
    }
    otherCategory(company.id, TxType.expense);
    otherCategory(company.id, TxType.income);
    changed();
    return company;
  }

  void updateCompany(Company company) => changed();

  void deleteCompany(Company company) {
    _companies.remove(company);
    _categories.removeWhere((CompanyCategory c) => c.companyId == company.id);
    _entries.removeWhere((CompanyEntry e) => e.companyId == company.id);
    _budgets.removeWhere((CompanyBudget b) => b.companyId == company.id);
    changed();
  }

  // ---------------------------------------------------------------------------
  // البنود
  // ---------------------------------------------------------------------------

  CompanyCategory? categoryById(String? id) {
    for (final CompanyCategory c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<CompanyCategory> categories(String companyId, TxType type) {
    final List<CompanyCategory> list =
        _categories.where((CompanyCategory c) => c.companyId == companyId && c.type == type).toList();
    list.sort((CompanyCategory a, CompanyCategory b) {
      if (a.isOther != b.isOther) return a.isOther ? 1 : -1;
      return a.order.compareTo(b.order);
    });
    return list;
  }

  /// بند «أخرى» (أو «إيرادات أخرى») الذي تنتقل إليه عمليات البنود المحذوفة.
  CompanyCategory otherCategory(String companyId, TxType type) {
    for (final CompanyCategory c in _categories) {
      if (c.companyId == companyId && c.type == type && c.isOther) return c;
    }
    final CompanyCategory other = CompanyCategory(
      companyId: companyId,
      type: type,
      name: type == TxType.income ? 'إيرادات أخرى' : 'أخرى',
      colorIndex: 11,
      isOther: true,
      order: 9999,
    );
    _categories.add(other);
    return other;
  }

  CompanyCategory addCategory(String companyId, TxType type, String name, {int colorIndex = 2}) {
    final int order = _categories
            .where((CompanyCategory c) => c.companyId == companyId && !c.isOther)
            .fold<int>(0, (int m, CompanyCategory c) => math.max(m, c.order)) +
        1;
    final CompanyCategory category =
        CompanyCategory(companyId: companyId, type: type, name: name.trim(), colorIndex: colorIndex, order: order);
    _categories.add(category);
    changed();
    return category;
  }

  void updateCategory(CompanyCategory category) => changed();

  /// يحذف البند وينقل عملياته إلى «أخرى». يعيد عدد العمليات المنقولة.
  int deleteCategory(CompanyCategory category) {
    if (category.isOther) return 0;
    final CompanyCategory other = otherCategory(category.companyId, category.type);
    int moved = 0;
    for (final CompanyEntry e in _entries) {
      if (e.categoryId == category.id) {
        e.categoryId = other.id;
        moved++;
      }
    }
    _categories.remove(category);
    _budgets.removeWhere((CompanyBudget b) => b.categoryId == category.id);
    changed();
    return moved;
  }

  int entryCount(String categoryId) => _entries.where((CompanyEntry e) => e.categoryId == categoryId).length;

  // ---------------------------------------------------------------------------
  // العمليات
  // ---------------------------------------------------------------------------

  List<CompanyEntry> entries(
    String companyId, {
    TxType? type,
    Period? period,
    String? categoryId,
    String query = '',
  }) {
    final String q = Fmt.normalizeArabic(query.trim());
    final List<CompanyEntry> list = _entries.where((CompanyEntry e) {
      if (e.companyId != companyId) return false;
      if (type != null && e.type != type) return false;
      if (period != null && !period.contains(e.date)) return false;
      if (categoryId != null && e.categoryId != categoryId) return false;
      if (q.isNotEmpty) {
        final String text = Fmt.normalizeArabic('${e.note} ${e.party} ${categoryById(e.categoryId)?.name ?? ''}');
        if (!text.contains(q) && !Fmt.plain(e.amount).contains(q)) return false;
      }
      return true;
    }).toList();
    list.sort((CompanyEntry a, CompanyEntry b) {
      final int c = b.date.compareTo(a.date);
      return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  CompanyEntry addEntry(CompanyEntry entry) {
    _entries.add(entry);
    changed();
    return entry;
  }

  void updateEntry(CompanyEntry entry) => changed();

  void deleteEntry(CompanyEntry entry) {
    _entries.remove(entry);
    changed();
  }

  void restoreEntry(CompanyEntry entry) {
    if (byId(entry.companyId) == null) return;
    if (categoryById(entry.categoryId) == null) entry.categoryId = otherCategory(entry.companyId, entry.type).id;
    _entries.add(entry);
    changed();
  }

  CompanyTotals totals(String companyId, Period? period) {
    double income = 0, expense = 0;
    int incomeCount = 0, expenseCount = 0;
    for (final CompanyEntry e in _entries) {
      if (e.companyId != companyId || (period != null && !period.contains(e.date))) continue;
      if (e.type == TxType.income) {
        income += e.amount;
        incomeCount++;
      } else {
        expense += e.amount;
        expenseCount++;
      }
    }
    return CompanyTotals(income: income, expense: expense, incomeCount: incomeCount, expenseCount: expenseCount);
  }

  Map<String, double> categoryTotals(String companyId, TxType type, Period? period) {
    final Map<String, double> totals = <String, double>{};
    for (final CompanyEntry e in _entries) {
      if (e.companyId != companyId || e.type != type || (period != null && !period.contains(e.date))) continue;
      totals[e.categoryId] = (totals[e.categoryId] ?? 0) + e.amount;
    }
    return totals;
  }
}

// -----------------------------------------------------------------------------
// أدوات مشتركة
// -----------------------------------------------------------------------------

/// يقرأ مبلغاً مكتوباً بأرقام عربية أو لاتينية، ويقبل عمليات بسيطة مثل 1500+250.
double? parseAmountInput(String raw) {
  String text = Fmt.normalizeDigits(raw).replaceAll(' ', '').replaceAll(',', '').replaceAll('٬', '');
  text = text.replaceAll('٫', '.').replaceAll('*', '×').replaceAll('x', '×').replaceAll('X', '×').replaceAll('/', '÷');
  if (text.isEmpty || !RegExp(r'^[0-9.+\-×÷]+$').hasMatch(text)) return null;
  final double? value = Calculator.evaluate(text);
  if (value == null || value.isNaN || value.isInfinite) return null;
  return (value * 100).roundToDouble() / 100;
}

class CompanyAvatar extends StatelessWidget {
  const CompanyAvatar({super.key, required this.company, this.size = 44});

  final Company company;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Color color = AppSwatches.at(company.colorIndex);
    final Uint8List? logo = company.logoBytes;
    if (logo != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.32),
        child: Image.memory(logo, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fade(color, context.isDark ? 0.28 : 0.15),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: fade(color, 0.45)),
      ),
      child: Text(
        company.initial,
        style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w700, color: color, height: 1.1),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.colorIndex, this.size = 12});

  final int colorIndex;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: AppSwatches.at(colorIndex), shape: BoxShape.circle),
      );
}

enum CompanyPeriodMode { week, month, year, all }

/// مبلغ يحترم إعداد «إخفاء الأرصدة».
String _money(BuildContext context, double value, String currency) =>
    context.walletRead.settings.hideAmounts ? '••••' : Fmt.money(value, currency);

/// زر العين لإظهار المبالغ أو إخفائها.
class HideAmountsButton extends StatelessWidget {
  const HideAmountsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final WalletStore store = context.walletRead;
    final bool hidden = store.settings.hideAmounts;
    return IconButton(
      tooltip: hidden ? 'إظهار الأرصدة' : 'إخفاء الأرصدة',
      onPressed: store.toggleHideAmounts,
      icon: Icon(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: context.palette.textSecondary),
    );
  }
}

// -----------------------------------------------------------------------------
// قائمة الشركات
// -----------------------------------------------------------------------------

class CompaniesPage extends StatefulWidget {
  const CompaniesPage({super.key});

  @override
  State<CompaniesPage> createState() => _CompaniesPageState();
}

class _CompaniesPageState extends State<CompaniesPage> {
  String? _openId;

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    return StoreBuilder(
      stores: <Listenable>[store, context.walletRead],
      builder: (BuildContext context) {
        final Company? open = store.byId(_openId);
        if (open != null) {
          return CompanyProfile(
            key: ValueKey<String>(open.id),
            company: open,
            onBack: () => setState(() => _openId = null),
          );
        }
        return _CompanyList(onOpen: (Company c) => setState(() => _openId = c.id));
      },
    );
  }
}

class _CompanyList extends StatelessWidget {
  const _CompanyList({required this.onOpen});

  final ValueChanged<Company> onOpen;

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final List<Company> companies = store.companies;
    final AppPalette palette = context.palette;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;

    Future<void> create() async {
      final Company? c = await showCompanyEditor(context);
      if (c != null) onOpen(c);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DeskHeader(
          title: 'الشركات',
          subtitle: companies.isEmpty ? 'أنشئ ملفاً لكل شركة وسجّل إيراداتها ومصروفاتها' : '${companies.length} شركة',
          actions: <Widget>[
            const HideAmountsButton(),
            wide
                ? FilledButton.icon(
                    onPressed: create,
                    icon: const Icon(Icons.add_business_rounded),
                    label: const Text('شركة جديدة'),
                  )
                : IconButton.filled(
                    tooltip: 'شركة جديدة',
                    onPressed: create,
                    icon: const Icon(Icons.add_business_rounded),
                  ),
          ],
        ),
        Expanded(
          child: companies.isEmpty
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: EmptyState(
                      icon: Icons.business_center_outlined,
                      title: 'لا توجد شركات بعد',
                      message: 'أنشئ ملف شركة، ثم سجّل فيه الإيرادات والمصروفات موزعة على بنود مثل الرواتب والإيجار.',
                      actions: <Widget>[
                        FilledButton.icon(
                          onPressed: create,
                          icon: const Icon(Icons.add_business_rounded),
                          label: const Text('إنشاء أول شركة'),
                        ),
                      ],
                    ),
                  ),
                )
              : GridView.builder(
                  padding: EdgeInsets.fromLTRB(wide ? 28 : 14, 4, wide ? 28 : 14, 28),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 420,
                    mainAxisExtent: 212,
                    crossAxisSpacing: 18,
                    mainAxisSpacing: 18,
                  ),
                  itemCount: companies.length,
                  itemBuilder: (BuildContext context, int i) => _CompanyCard(
                    company: companies[i],
                    onTap: () => onOpen(companies[i]),
                  ),
                ),
        ),
        if (companies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'الأرقام على البطاقات لهذا الشهر',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: palette.textMuted),
            ),
          ),
      ],
    );
  }
}

class _CompanyCard extends StatelessWidget {
  const _CompanyCard({required this.company, required this.onTap});

  final Company company;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final WalletStore wallet = context.walletRead;
    final AppPalette palette = context.palette;
    final Period month = AppDates.monthPeriod(DateTime.now(), 1);
    final CompanyTotals t = store.totals(company.id, month);
    final String cur = wallet.currency;

    Widget stat(String label, double value, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: TextStyle(fontSize: 12, color: palette.textMuted)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(_money(context, value, cur),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
              ),
            ],
          ),
        );

    return Material(
      color: palette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: palette.cardBorder)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  CompanyAvatar(company: company, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(company.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.textPrimary)),
                        Text(
                          company.note.isEmpty ? '${t.incomeCount + t.expenseCount} عملية هذا الشهر' : company.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: palette.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_left_rounded, color: palette.textMuted),
                ],
              ),
              const Spacer(),
              Divider(color: palette.divider, height: 22),
              Row(
                children: <Widget>[
                  stat('الإيرادات', t.income, palette.incomeText),
                  stat('المصروفات', t.expense, palette.expenseText),
                  stat('الصافي', t.net, t.net >= 0 ? palette.incomeText : palette.expenseText),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Uint8List? _decodeLogo(String logo) {
  if (logo.isEmpty) return null;
  try {
    return base64Decode(logo);
  } catch (_) {
    return null;
  }
}

/// تحديد الميزانية الشهرية لكل بند مصروفات في الشركة.
Future<void> showBudgetEditor(BuildContext context, Company company) {
  final CompaniesStore store = context.workspace.companies;
  final List<CompanyCategory> cats = store.categories(company.id, TxType.expense);
  final Map<String, TextEditingController> controllers = <String, TextEditingController>{
    for (final CompanyCategory c in cats)
      c.id: TextEditingController(
        text: (store.monthlyBudget(c.id) ?? 0) > 0 ? Fmt.plain(store.monthlyBudget(c.id)!) : '',
      ),
  };
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('الميزانية الشهرية للبنود'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: ListView(
          children: <Widget>[
            Text('اكتب المبلغ المخصص لكل بند في الشهر الواحد. اترك الحقل فارغاً لإلغاء ميزانية البند.',
                style: TextStyle(fontSize: 12.5, color: dialogContext.palette.textMuted)),
            const SizedBox(height: 12),
            for (final CompanyCategory c in cats)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: controllers[c.id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: c.name, suffixText: dialogContext.walletRead.currency),
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            for (final CompanyCategory c in cats) {
              final double value = double.tryParse(controllers[c.id]!.text.trim().replaceAll(',', '')) ?? 0;
              store.setMonthlyBudget(company.id, c.id, value);
            }
            Navigator.of(dialogContext).pop();
          },
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
}

/// شريط بيانات الشركة التفصيلية (النشاط، العنوان، رأس المال) داخل ملفها.
class _CompanyDetailsStrip extends StatelessWidget {
  const _CompanyDetailsStrip({required this.company, required this.currency});

  final Company company;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    Widget item(String label, String value) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('${tr(label)}: ', style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
            Flexible(
              child: Text(value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.textPrimary)),
            ),
          ],
        );
    return Wrap(
      spacing: 24,
      runSpacing: 8,
      children: <Widget>[
        if (company.activity.isNotEmpty) item('النشاط', company.activity),
        if (company.address.isNotEmpty) item('عنوان الشركة', company.address),
        if (company.capital > 0) item('رأس مال التأسيس', _money(context, company.capital, currency)),
      ],
    );
  }
}

/// إنشاء شركة أو تعديل بياناتها.
Future<Company?> showCompanyEditor(BuildContext context, {Company? company}) async {
  final CompaniesStore store = context.workspace.companies;
  final TextEditingController name = TextEditingController(text: company?.name ?? '');
  final TextEditingController note = TextEditingController(text: company?.note ?? '');
  final TextEditingController address = TextEditingController(text: company?.address ?? '');
  final TextEditingController activity = TextEditingController(text: company?.activity ?? '');
  final TextEditingController capital = TextEditingController(
      text: (company?.capital ?? 0) > 0 ? Fmt.plain(company!.capital) : '');
  int color = company?.colorIndex ?? 14;
  String logo = company?.logo ?? '';
  String? logoError;
  return showDialog<Company>(
    context: context,
    builder: (BuildContext dialogContext) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setState) {
        double parseCapital() => double.tryParse(capital.text.trim().replaceAll(',', '')) ?? 0;

        void applyDetails(Company c) {
          c
            ..name = name.text.trim()
            ..note = note.text.trim()
            ..colorIndex = color
            ..address = address.text.trim()
            ..activity = activity.text.trim()
            ..capital = parseCapital()
            ..logo = logo;
        }

        void save() {
          if (name.text.trim().isEmpty) return;
          if (company == null) {
            final Company created = store.addCompany(name.text, colorIndex: color, note: note.text);
            applyDetails(created);
            store.updateCompany(created);
            Navigator.of(dialogContext).pop(created);
          } else {
            applyDetails(company);
            store.updateCompany(company);
            Navigator.of(dialogContext).pop(company);
          }
        }

        Future<void> pickLogo() async {
          try {
            final List<PlatformFile> files = await FilePicker.pickFiles(type: FileType.image);
            if (files.isEmpty) return;
            final String? path = files.first.path;
            if (path == null) {
              setState(() => logoError = 'تعذّر قراءة الصورة');
              return;
            }
            final io.File source = io.File(path);
            if (await source.length() > kMaxLogoBytes) {
              setState(() => logoError = 'حجم الشعار أكبر من 300 كيلوبايت، اختر صورة أصغر');
              return;
            }
            final Uint8List bytes = await source.readAsBytes();
            setState(() {
              logo = base64Encode(bytes);
              logoError = null;
            });
          } catch (e) {
            debugPrint('Hesabati: failed to pick company logo: $e');
            setState(() => logoError = 'تعذّر فتح الصورة');
          }
        }

        final AppPalette palette = context.palette;
        final Uint8List? logoPreview = _decodeLogo(logo);

        return AlertDialog(
          title: Text(company == null ? 'شركة جديدة' : 'بيانات الشركة'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: palette.chip,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: palette.cardBorder),
                      ),
                      child: logoPreview == null
                          ? Icon(Icons.image_outlined, color: palette.textMuted)
                          : Image.memory(logoPreview, width: 64, height: 64, fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          TextButton.icon(
                            onPressed: pickLogo,
                            icon: const Icon(Icons.upload_rounded, size: 18),
                            label: Text(logo.isEmpty ? 'رفع شعار' : 'تغيير الشعار'),
                          ),
                          if (logo.isNotEmpty)
                            TextButton(
                              onPressed: () => setState(() {
                                logo = '';
                                logoError = null;
                              }),
                              child: const Text('إزالة'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (logoError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(logoError!, style: TextStyle(fontSize: 12.5, color: palette.expenseText)),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'اسم الشركة'),
                  onSubmitted: (_) => save(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'وصف مختصر (اختياري)', hintText: 'الفرع، ملاحظة...'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: activity,
                  decoration: const InputDecoration(labelText: 'النشاط', hintText: 'مثال: معمل تحاليل طبية'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: address,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: capital,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: 'رأس مال التأسيس', suffixText: context.walletRead.currency),
                ),
                const SizedBox(height: 16),
                const Text('اللون'),
                const SizedBox(height: 8),
                ColorPickerRow(selected: color, onSelected: (int i) => setState(() => color = i)),
                if (company == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      'تبدأ الشركة ببنود جاهزة (رواتب، إيجار، كهرباء...) يمكنك تعديلها وإضافة غيرها.',
                      style: TextStyle(fontSize: 12.5, color: context.palette.textMuted),
                    ),
                  ),
              ],
            ),
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
            FilledButton(onPressed: save, child: Text(company == null ? 'إنشاء' : 'حفظ')),
          ],
        );
      },
    ),
  );
}

// -----------------------------------------------------------------------------
// ملف الشركة
// -----------------------------------------------------------------------------

class CompanyProfile extends StatefulWidget {
  const CompanyProfile({super.key, required this.company, required this.onBack});

  final Company company;
  final VoidCallback onBack;

  @override
  State<CompanyProfile> createState() => _CompanyProfileState();
}

class _CompanyProfileState extends State<CompanyProfile> {
  CompanyPeriodMode _mode = CompanyPeriodMode.month;
  Period _period = AppDates.monthPeriod(DateTime.now(), 1);
  int _tab = 0;
  String? _categoryFilter;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  Period? get _range => _mode == CompanyPeriodMode.all ? null : _period;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setMode(CompanyPeriodMode mode) {
    setState(() {
      _mode = mode;
      final DateTime now = DateTime.now();
      if (mode == CompanyPeriodMode.week) _period = AppDates.weekPeriod(now);
      if (mode == CompanyPeriodMode.month) _period = AppDates.monthPeriod(now, 1);
      if (mode == CompanyPeriodMode.year) _period = AppDates.yearPeriod(now);
    });
  }

  void _shift(int offset) => setState(() => _period = AppDates.shiftPeriod(_period, offset, 1));

  Future<void> _menu(String action) async {
    final CompaniesStore store = context.workspace.companies;
    final Company company = widget.company;
    if (action == 'edit') {
      await showCompanyEditor(context, company: company);
    } else if (action == 'delete') {
      final bool ok = await confirmDialog(
        context,
        title: 'حذف الشركة',
        message: 'ستُحذف شركة «${company.name}» وكل إيراداتها ومصروفاتها وبنودها نهائياً.',
        confirmLabel: 'حذف نهائي',
        destructive: true,
      );
      if (ok) {
        widget.onBack();
        store.deleteCompany(company);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final AppPalette palette = context.palette;
    final Company company = widget.company;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final CompanyTotals t = store.totals(company.id, _range);

    final Widget periodControls = Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        SizedBox(
          width: 330,
          child: SegmentedTabs<CompanyPeriodMode>(
            values: CompanyPeriodMode.values,
            selected: _mode,
            height: 40,
            labelOf: (CompanyPeriodMode m) => switch (m) {
              CompanyPeriodMode.week => 'أسبوع',
              CompanyPeriodMode.month => 'شهر',
              CompanyPeriodMode.year => 'سنة',
              CompanyPeriodMode.all => 'الكل',
            },
            onChanged: _setMode,
          ),
        ),
        if (_mode != CompanyPeriodMode.all)
          SizedBox(
            width: 250,
            child: PeriodNavigator(
              label: AppDates.periodLabel(_period, 1),
              onPrevious: () => _shift(-1),
              onNext: () => _shift(1),
            ),
          ),
      ],
    );

    final List<Widget> stats = <Widget>[
      DeskStatCard(
        label: 'الإيرادات',
        value: _money(context, t.income, cur),
        icon: Icons.south_west_rounded,
        color: AppColors.income,
        caption: '${t.incomeCount} عملية',
      ),
      DeskStatCard(
        label: 'المصروفات',
        value: _money(context, t.expense, cur),
        icon: Icons.north_east_rounded,
        color: AppColors.expense,
        caption: '${t.expenseCount} عملية',
      ),
      DeskStatCard(
        label: 'الصافي',
        value: _money(context, t.net, cur),
        icon: Icons.account_balance_rounded,
        color: t.net >= 0 ? AppColors.transfer : AppColors.expense,
        caption: t.net >= 0 ? 'ربح' : 'خسارة',
      ),
    ];

    final Widget header = DeskHeader(
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(tooltip: 'كل الشركات', onPressed: widget.onBack, icon: const BackButtonIcon()),
              const SizedBox(width: 4),
              CompanyAvatar(company: company, size: 44),
            ],
          ),
          title: company.name,
          subtitle: company.note.isEmpty ? 'ملف الشركة' : company.note,
          actions: <Widget>[
            if (wide) periodControls,
            const HideAmountsButton(),
            PopupMenuButton<String>(
              tooltip: 'خيارات الشركة',
              icon: Icon(Icons.more_vert_rounded, color: palette.textSecondary),
              onSelected: _menu,
              itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(value: 'edit', child: Text('تعديل بيانات الشركة')),
                PopupMenuItem<String>(value: 'delete', child: Text('حذف الشركة')),
              ],
            ),
          ],
          bottom: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (company.hasDetails) ...<Widget>[
                _CompanyDetailsStrip(company: company, currency: context.walletRead.currency),
                const SizedBox(height: 12),
              ],
              if (!wide) ...<Widget>[periodControls, const SizedBox(height: 12)],
              if (wide)
                Row(
                  children: <Widget>[
                    for (int i = 0; i < stats.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(child: stats[i]),
                    ],
                  ],
                )
              else
                Column(
                  children: <Widget>[
                    for (final Widget s in stats) Padding(padding: const EdgeInsets.only(bottom: 10), child: s),
                  ],
                ),
              const SizedBox(height: 16),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: SegmentedTabs<int>(
                    values: const <int>[0, 1, 2, 3],
                    selected: _tab,
                    height: 42,
                    labelOf: (int i) => const <String>['الإيرادات', 'المصروفات', 'البنود', 'الإحصائيات'][i],
                    iconOf: (int i) => const <IconData>[
                      Icons.south_west_rounded,
                      Icons.north_east_rounded,
                      Icons.category_outlined,
                      Icons.insights_rounded,
                    ][i],
                    onChanged: (int i) => setState(() {
                      _tab = i;
                      _categoryFilter = null;
                    }),
                  ),
                ),
              ),
            ],
          ),
        );
    final Widget content = Padding(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 12, 0, wide ? 28 : 12, wide ? 24 : 12),
            child: _tab == 3
                ? CompanyStatsView(company: company)
                : _tab == 2
                ? _CategoriesManager(company: company, period: _range)
                : _EntriesView(
                    company: company,
                    type: _tab == 0 ? TxType.income : TxType.expense,
                    period: _range,
                    categoryFilter: _categoryFilter,
                    onCategoryFilter: (String? id) => setState(() => _categoryFilter = id),
                    search: _search,
                    query: _query,
                    onQuery: (String q) => setState(() => _query = q),
                  ),
          );
    if (wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[header, Expanded(child: content)],
      );
    }
    // على الهاتف تتحرك الصفحة كلها مع التمرير: الجزء العلوي يصعد ويترك الشاشة كاملة للمحتوى.
    return NestedScrollView(
      headerSliverBuilder: (BuildContext context, bool _) => <Widget>[SliverToBoxAdapter(child: header)],
      body: content,
    );
  }
}

class _EntriesView extends StatelessWidget {
  const _EntriesView({
    required this.company,
    required this.type,
    required this.period,
    required this.categoryFilter,
    required this.onCategoryFilter,
    required this.search,
    required this.query,
    required this.onQuery,
  });

  final Company company;
  final TxType type;
  final Period? period;
  final String? categoryFilter;
  final ValueChanged<String?> onCategoryFilter;
  final TextEditingController search;
  final String query;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final Widget table = _EntriesTable(
      company: company,
      type: type,
      period: period,
      categoryFilter: categoryFilter,
      onClearFilter: () => onCategoryFilter(null),
      search: search,
      query: query,
      onQuery: onQuery,
    );
    final Widget breakdown = _CategoryBreakdown(
      company: company,
      type: type,
      period: period,
      selected: categoryFilter,
      onSelect: onCategoryFilter,
    );
    if (!wide) return table;
    // التحليل بجوار الجدول فقط إذا اتسعت المساحة، وإلا ينتقل تحته حتى لا يضيق الجدول.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        if (c.maxWidth >= 1080) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: table),
              const SizedBox(width: 18),
              SizedBox(width: 320, child: SingleChildScrollView(child: breakdown)),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: table),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: math.min(260, c.maxHeight * 0.35)),
              child: SingleChildScrollView(child: breakdown),
            ),
          ],
        );
      },
    );
  }
}

class _EntriesTable extends StatelessWidget {
  const _EntriesTable({
    required this.company,
    required this.type,
    required this.period,
    required this.categoryFilter,
    required this.onClearFilter,
    required this.search,
    required this.query,
    required this.onQuery,
  });

  final Company company;
  final TxType type;
  final Period? period;
  final String? categoryFilter;
  final VoidCallback onClearFilter;
  final TextEditingController search;
  final String query;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final AppPalette palette = context.palette;
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final bool income = type == TxType.income;
    final List<CompanyEntry> list =
        store.entries(company.id, type: type, period: period, categoryId: categoryFilter, query: query);
    final CompanyCategory? filter = store.categoryById(categoryFilter);
    final double total = list.fold<double>(0, (double s, CompanyEntry e) => s + e.amount);
    final TextStyle head = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.textMuted);

    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
    final _TableMode mode = !wide || c.maxWidth < 520
        ? _TableMode.compact
        : (c.maxWidth < 760 ? _TableMode.noParty : _TableMode.full);
    return DeskPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: <Widget>[
                SizedBox(
                  width: wide ? 300 : double.infinity,
                  child: DeskSearchField(
                    controller: search,
                    hint: income ? 'ابحث في الإيرادات' : 'ابحث في المصروفات',
                    onChanged: onQuery,
                  ),
                ),
                if (filter != null)
                  InputChip(
                    avatar: _ColorDot(colorIndex: filter.colorIndex),
                    label: Text(filter.name),
                    onDeleted: onClearFilter,
                  ),
                FilledButton.icon(
                  onPressed: () => showCompanyEntryDialog(context, company: company, type: type, categoryId: categoryFilter),
                  style: FilledButton.styleFrom(backgroundColor: income ? AppColors.income : AppColors.expense),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(income ? 'إضافة إيراد' : 'إضافة مصروف'),
                ),
              ],
            ),
          ),
          if (mode != _TableMode.compact && list.isNotEmpty)
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 6, 10),
              color: palette.chip,
              child: _EntryColumns(
                showParty: mode == _TableMode.full,
                date: Text('التاريخ', style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                category: Text('البند', style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                note: Text('البيان', style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                party: Text(income ? 'العميل / الجهة' : 'المورد / الجهة', style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                amount: Text('المبلغ', style: head, textAlign: TextAlign.end, maxLines: 1),
                menu: const SizedBox(),
              ),
            ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(income ? Icons.savings_outlined : Icons.receipt_long_outlined,
                              size: 60, color: fade(palette.textMuted, 0.45)),
                          const SizedBox(height: 10),
                          Text(
                            query.isNotEmpty || filter != null
                                ? 'لا توجد نتائج مطابقة'
                                : (income ? 'لا توجد إيرادات في هذه الفترة' : 'لا توجد مصروفات في هذه الفترة'),
                            style: TextStyle(fontSize: 16, color: palette.textSecondary, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: palette.divider),
                    itemBuilder: (BuildContext context, int i) =>
                        _EntryRow(entry: list[i], mode: mode, currency: cur),
                  ),
          ),
          if (list.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: palette.divider))),
              child: Row(
                children: <Widget>[
                  Text('${list.length} عملية', style: TextStyle(color: palette.textMuted)),
                  const Spacer(),
                  Text('الإجمالي: ', style: TextStyle(color: palette.textSecondary)),
                  Text(
                    _money(context, total, cur),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15.5,
                      color: income ? palette.incomeText : palette.expenseText,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    });
  }
}

class _EntryRow extends StatefulWidget {
  const _EntryRow({required this.entry, required this.mode, required this.currency});

  final CompanyEntry entry;
  final _TableMode mode;
  final String currency;

  @override
  State<_EntryRow> createState() => _EntryRowState();
}

class _EntryRowState extends State<_EntryRow> {
  bool _hover = false;

  Future<void> _action(String action) async {
    final CompaniesStore store = context.workspace.companies;
    final CompanyEntry e = widget.entry;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case 'edit':
        await showCompanyEntryDialog(context, entry: e);
      case 'copy':
        store.addEntry(CompanyEntry(
          companyId: e.companyId,
          type: e.type,
          amount: e.amount,
          categoryId: e.categoryId,
          date: DateTime.now(),
          note: e.note,
          party: e.party,
        ));
        messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, content: Text('أُضيفت نسخة بتاريخ اليوم')));
      case 'delete':
        store.deleteEntry(e);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
          content: const Text('حُذفت العملية'),
          action: SnackBarAction(label: 'تراجع', onPressed: () => store.restoreEntry(e)),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final AppPalette palette = context.palette;
    final CompanyEntry e = widget.entry;
    final CompanyCategory? cat = store.categoryById(e.categoryId);
    final bool income = e.type == TxType.income;
    final Color amountColor = income ? palette.incomeText : palette.expenseText;
    final Widget menu = PopupMenuButton<String>(
      tooltip: 'خيارات',
      icon: Icon(Icons.more_horiz_rounded, color: palette.textMuted, size: 20),
      onSelected: _action,
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'edit', child: Text('تعديل')),
        PopupMenuItem<String>(value: 'copy', child: Text('تكرار بتاريخ اليوم')),
        PopupMenuItem<String>(value: 'delete', child: Text('حذف')),
      ],
    );

    if (widget.mode == _TableMode.compact) {
      return ListTile(
        onTap: () => _action('edit'),
        leading: CircleAvatar(
          backgroundColor: fade(AppSwatches.at(cat?.colorIndex ?? 11), 0.15),
          child: _ColorDot(colorIndex: cat?.colorIndex ?? 11, size: 14),
        ),
        title: Text(e.note.isEmpty ? (cat?.name ?? '') : e.note, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${cat?.name ?? ''} · ${AppDates.dayMonth(e.date)}${e.party.isEmpty ? '' : ' · ${e.party}'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(_money(context, e.amount, widget.currency),
            style: TextStyle(fontWeight: FontWeight.w700, color: amountColor)),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: () => _action('edit'),
        child: Container(
          color: _hover ? fade(palette.textMuted, 0.06) : Colors.transparent,
          padding: const EdgeInsetsDirectional.fromSTEB(18, 6, 6, 6),
          child: _EntryColumns(
            showParty: widget.mode == _TableMode.full,
            date: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(AppDates.dayMonthYear(e.date), maxLines: 1, style: TextStyle(fontSize: 13.5, color: palette.textSecondary)),
            ),
            category: Row(
              children: <Widget>[
                _ColorDot(colorIndex: cat?.colorIndex ?? 11, size: 10),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(cat?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: palette.textPrimary, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            note: Text(e.note.isEmpty ? '—' : e.note,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: palette.textPrimary)),
            party: Text(e.party.isEmpty ? '—' : e.party,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: palette.textSecondary)),
            amount: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Text(_money(context, e.amount, widget.currency),
                  maxLines: 1, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: amountColor)),
            ),
            menu: menu,
          ),
        ),
      ),
    );
  }
}

class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({
    required this.company,
    required this.type,
    required this.period,
    required this.selected,
    required this.onSelect,
  });

  final Company company;
  final TxType type;
  final Period? period;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final AppPalette palette = context.palette;
    final Map<String, double> totals = store.categoryTotals(company.id, type, period);
    final double sum = totals.values.fold<double>(0, (double s, double v) => s + v);
    final List<MapEntry<String, double>> rows = totals.entries.toList()
      ..sort((MapEntry<String, double> a, MapEntry<String, double> b) => b.value.compareTo(a.value));

    return DeskPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(type == TxType.income ? 'الإيرادات حسب البند' : 'المصروفات حسب البند',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.textPrimary)),
          const SizedBox(height: 4),
          Text('اضغط بنداً لعرض عملياته فقط', style: TextStyle(fontSize: 12.5, color: palette.textMuted)),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('لا توجد عمليات في هذه الفترة',
                  textAlign: TextAlign.center, style: TextStyle(color: palette.textMuted)),
            ),
          for (final MapEntry<String, double> row in rows)
            Builder(
              builder: (BuildContext context) {
                final CompanyCategory? cat = store.categoryById(row.key);
                final double share = sum <= 0 ? 0 : row.value / sum;
                final bool isSelected = selected == row.key;
                final Color color = AppSwatches.at(cat?.colorIndex ?? 11);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: isSelected ? fade(color, 0.12) : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onSelect(isSelected ? null : row.key),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                _ColorDot(colorIndex: cat?.colorIndex ?? 11, size: 10),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(cat?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary)),
                                ),
                                Text(_money(context, row.value, cur),
                                    style: TextStyle(fontWeight: FontWeight.w700, color: palette.textPrimary, fontSize: 13.5)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: <Widget>[
                                Expanded(child: ProgressBar(value: share, color: color, height: 6)),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 44,
                                  child: Text(Fmt.percent(share),
                                      textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: palette.textMuted)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _CategoriesManager extends StatelessWidget {
  const _CategoriesManager({required this.company, required this.period});

  final Company company;
  final Period? period;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
    final Widget expense = _CategoryColumn(company: company, type: TxType.expense, period: period);
    final Widget income = _CategoryColumn(company: company, type: TxType.income, period: period);
    // قابلة للتمرير بالعجلة وأسهم لوحة المفاتيح وشريط التمرير مهما زاد عدد البنود.
    if (wide) {
      return _KeyboardScroll(
        builder: (ScrollController controller) => SingleChildScrollView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 24),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: expense),
              const SizedBox(width: 18),
              Expanded(child: income),
            ],
          ),
        ),
      );
    }
    return ListView(children: <Widget>[expense, const SizedBox(height: 14), income]);
  }
}

class _CategoryColumn extends StatelessWidget {
  const _CategoryColumn({required this.company, required this.type, required this.period});

  final Company company;
  final TxType type;
  final Period? period;

  Future<void> _add(BuildContext context) async {
    final CompaniesStore store = context.workspace.companies;
    final String? name = await promptText(
      context,
      title: type == TxType.income ? 'بند إيراد جديد' : 'بند مصروف جديد',
      hint: type == TxType.income ? 'مثل: عقود صيانة' : 'مثل: رواتب، إيجار',
      confirmLabel: 'إضافة',
    );
    if (name != null) {
      store.addCategory(company.id, type, name, colorIndex: store.categories(company.id, type).length % AppSwatches.all.length);
    }
  }

  Future<void> _action(BuildContext context, CompanyCategory cat, String action) async {
    final CompaniesStore store = context.workspace.companies;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case 'rename':
        final String? name = await promptText(context, title: 'إعادة تسمية البند', initial: cat.name);
        if (name != null) {
          cat.name = name;
          store.updateCategory(cat);
        }
      case 'color':
        final int? color = await showDialog<int>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text('لون «${cat.name}»'),
            content: SizedBox(
              width: 420,
              child: ColorPickerRow(selected: cat.colorIndex, onSelected: (int i) => Navigator.of(dialogContext).pop(i)),
            ),
          ),
        );
        if (color != null) {
          cat.colorIndex = color;
          store.updateCategory(cat);
        }
      case 'delete':
        final int count = store.entryCount(cat.id);
        final bool ok = await confirmDialog(
          context,
          title: 'حذف البند',
          message: count == 0
              ? 'سيُحذف بند «${cat.name}».'
              : 'سيُحذف بند «${cat.name}» وتنتقل عملياته ($count) إلى «${store.otherCategory(cat.companyId, cat.type).name}».',
          confirmLabel: 'حذف',
          destructive: true,
        );
        if (ok) {
          store.deleteCategory(cat);
          messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, content: Text('حُذف بند «${cat.name}»')));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final AppPalette palette = context.palette;
    final List<CompanyCategory> cats = store.categories(company.id, type);
    final Map<String, double> totals = store.categoryTotals(company.id, type, period);
    final bool income = type == TxType.income;

    return DeskPanel(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 10, 10),
            child: Row(
              children: <Widget>[
                Icon(income ? Icons.south_west_rounded : Icons.north_east_rounded,
                    color: income ? palette.incomeText : palette.expenseText, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(income ? 'بنود الإيرادات' : 'بنود المصروفات',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.textPrimary)),
                ),
                TextButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('بند جديد'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.divider),
          for (final CompanyCategory cat in cats)
            ListTile(
              dense: true,
              leading: _ColorDot(colorIndex: cat.colorIndex, size: 14),
              title: Text(cat.name, style: TextStyle(fontWeight: FontWeight.w600, color: palette.textPrimary, fontSize: 14.5)),
              subtitle: Text('${store.entryCount(cat.id)} عملية · ${_money(context, totals[cat.id] ?? 0, cur)} في الفترة'),
              trailing: PopupMenuButton<String>(
                tooltip: 'خيارات البند',
                icon: Icon(Icons.more_vert_rounded, color: palette.textMuted, size: 20),
                onSelected: (String a) => _action(context, cat, a),
                itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(value: 'rename', child: Text('إعادة تسمية')),
                  const PopupMenuItem<String>(value: 'color', child: Text('تغيير اللون')),
                  if (!cat.isOther) const PopupMenuItem<String>(value: 'delete', child: Text('حذف البند')),
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// تسجيل/تعديل عملية للشركة
// -----------------------------------------------------------------------------

Future<void> showCompanyEntryDialog(
  BuildContext context, {
  Company? company,
  TxType type = TxType.expense,
  String? categoryId,
  CompanyEntry? entry,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => CompanyEntryDialog(
      companyId: entry?.companyId ?? company!.id,
      initialType: entry?.type ?? type,
      initialCategoryId: categoryId,
      entry: entry,
    ),
  );
}

class CompanyEntryDialog extends StatefulWidget {
  const CompanyEntryDialog({
    super.key,
    required this.companyId,
    required this.initialType,
    this.initialCategoryId,
    this.entry,
  });

  final String companyId;
  final TxType initialType;
  final String? initialCategoryId;
  final CompanyEntry? entry;

  @override
  State<CompanyEntryDialog> createState() => _CompanyEntryDialogState();
}

class _CompanyEntryDialogState extends State<CompanyEntryDialog> {
  static const String _newCategory = '__new__';

  late TxType _type = widget.initialType;
  late final TextEditingController _amount =
      TextEditingController(text: widget.entry == null ? '' : Fmt.plain(widget.entry!.amount));
  late final TextEditingController _note = TextEditingController(text: widget.entry?.note ?? '');
  late final TextEditingController _party = TextEditingController(text: widget.entry?.party ?? '');
  late DateTime _date = widget.entry?.date ?? DateTime.now();
  String? _categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.entry?.categoryId ?? widget.initialCategoryId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _party.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5),
      helpText: tr('تاريخ العملية'),
      cancelText: tr('إلغاء'),
      confirmText: tr('تم'),
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _categoryChanged(String? value) async {
    if (value != _newCategory) {
      setState(() => _categoryId = value);
      return;
    }
    final CompaniesStore store = context.workspace.companies;
    final String? name = await promptText(
      context,
      title: _type == TxType.income ? 'بند إيراد جديد' : 'بند مصروف جديد',
      hint: 'اسم البند',
      confirmLabel: 'إضافة',
    );
    if (!mounted) return;
    if (name == null) {
      setState(() {});
      return;
    }
    final CompanyCategory cat = store.addCategory(widget.companyId, _type, name,
        colorIndex: store.categories(widget.companyId, _type).length % AppSwatches.all.length);
    setState(() => _categoryId = cat.id);
  }

  void _save() {
    final CompaniesStore store = context.workspace.companies;
    final double? amount = parseAmountInput(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغاً صحيحاً أكبر من صفر');
      return;
    }
    final List<CompanyCategory> cats = store.categories(widget.companyId, _type);
    final String categoryId = cats.any((CompanyCategory c) => c.id == _categoryId)
        ? _categoryId!
        : store.otherCategory(widget.companyId, _type).id;
    final CompanyEntry? existing = widget.entry;
    if (existing == null) {
      store.addEntry(CompanyEntry(
        companyId: widget.companyId,
        type: _type,
        amount: amount,
        categoryId: categoryId,
        date: _date,
        note: _note.text.trim(),
        party: _party.text.trim(),
      ));
    } else {
      existing
        ..type = _type
        ..amount = amount
        ..categoryId = categoryId
        ..date = _date
        ..note = _note.text.trim()
        ..party = _party.text.trim();
      store.updateEntry(existing);
    }
    Navigator.of(context).pop();
  }

  void _delete() {
    final CompaniesStore store = context.workspace.companies;
    final CompanyEntry entry = widget.entry!;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    store.deleteEntry(entry);
    Navigator.of(context).pop();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(duration: kSnackDuration, persist: false, 
      content: const Text('حُذفت العملية'),
      action: SnackBarAction(label: 'تراجع', onPressed: () => store.restoreEntry(entry)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final CompaniesStore store = context.workspace.companies;
    final String cur = context.walletRead.currency;
    final List<CompanyCategory> cats = store.categories(widget.companyId, _type);
    final String? selected = cats.any((CompanyCategory c) => c.id == _categoryId) ? _categoryId : null;
    final bool income = _type == TxType.income;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
      },
      child: AlertDialog(
        title: Text(widget.entry == null ? (income ? 'إيراد جديد' : 'مصروف جديد') : 'تعديل العملية'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SegmentedTabs<TxType>(
                  values: const <TxType>[TxType.expense, TxType.income],
                  selected: _type,
                  height: 42,
                  labelOf: (TxType t) => t == TxType.income ? 'إيراد' : 'مصروف',
                  colorOf: (TxType t) => t == TxType.income ? AppColors.income : AppColors.expense,
                  onChanged: (TxType t) => setState(() {
                    _type = t;
                    _categoryId = null;
                  }),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _amount,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    labelText: 'المبلغ',
                    suffixText: cur,
                    errorText: _error,
                    helperText: 'يمكنك كتابة عملية حسابية مثل 1500+250',
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey<String>('cat-${_type.name}-${cats.length}-$selected'),
                  initialValue: selected,
                  isExpanded: true,
                  menuMaxHeight: 380,
                  decoration: const InputDecoration(labelText: 'البند'),
                  hint: const Text('اختر البند'),
                  items: <DropdownMenuItem<String>>[
                    for (final CompanyCategory c in cats)
                      DropdownMenuItem<String>(
                        value: c.id,
                        child: Row(
                          children: <Widget>[
                            _ColorDot(colorIndex: c.colorIndex),
                            const SizedBox(width: 10),
                            Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
                    const DropdownMenuItem<String>(
                      value: _newCategory,
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.add_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('بند جديد…'),
                        ],
                      ),
                    ),
                  ],
                  onChanged: _categoryChanged,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _note,
                  decoration: const InputDecoration(labelText: 'البيان', hintText: 'مثل: رواتب شهر يناير'),
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _party,
                        decoration: InputDecoration(
                          labelText: income ? 'العميل / الجهة' : 'المورد / الجهة',
                          hintText: 'اختياري',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18)),
                      icon: const Icon(Icons.event_outlined, size: 19),
                      label: Text(AppDates.dayMonthYear(_date)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          if (widget.entry != null)
            TextButton.icon(
              onPressed: _delete,
              style: TextButton.styleFrom(foregroundColor: AppColors.expense),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('حذف'),
            ),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(backgroundColor: income ? AppColors.income : AppColors.expense),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

/// يجعل المحتوى يتمرّر بأسهم لوحة المفاتيح وPage Up/Down، مع شريط تمرير ظاهر.
class _KeyboardScroll extends StatefulWidget {
  const _KeyboardScroll({required this.builder});

  final Widget Function(ScrollController controller) builder;

  @override
  State<_KeyboardScroll> createState() => _KeyboardScrollState();
}

class _KeyboardScrollState extends State<_KeyboardScroll> {
  final ScrollController _controller = ScrollController();
  final FocusNode _focus = FocusNode(debugLabel: 'categories-scroll');

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _by(double delta) {
    if (!_controller.hasClients) return;
    final ScrollPosition p = _controller.position;
    _controller.animateTo(
      (p.pixels + delta).clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    // على الهاتف: بلا متحكم خاص، حتى يتحرك مع الصفحة كلها (NestedScrollView).
    if (MediaQuery.sizeOf(context).width < kDesktopBreakpoint) {
      return widget.builder(PrimaryScrollController.of(context));
    }
    final double page = MediaQuery.sizeOf(context).height * 0.8;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _by(60),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _by(-60),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _by(page),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _by(-page),
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: Listener(
          onPointerDown: (_) => _focus.requestFocus(),
          child: Scrollbar(
            controller: _controller,
            thumbVisibility: true,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: widget.builder(_controller),
            ),
          ),
        ),
      ),
    );
  }
}

enum _TableMode { full, noParty, compact }

/// أعمدة جدول العمليات بنسب مرنة، فتتسع وتضيق مع النافذة دون أن يتكسر الكلام.
class _EntryColumns extends StatelessWidget {
  const _EntryColumns({
    required this.showParty,
    required this.date,
    required this.category,
    required this.note,
    required this.party,
    required this.amount,
    required this.menu,
  });

  final bool showParty;
  final Widget date, category, note, party, amount, menu;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(flex: 13, child: date),
        const SizedBox(width: 10),
        Expanded(flex: 17, child: category),
        const SizedBox(width: 10),
        Expanded(flex: 24, child: note),
        if (showParty) ...<Widget>[const SizedBox(width: 10), Expanded(flex: 16, child: party)],
        const SizedBox(width: 10),
        Expanded(flex: 15, child: amount),
        SizedBox(width: 44, child: menu),
      ],
    );
  }
}
