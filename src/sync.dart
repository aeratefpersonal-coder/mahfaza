part of '../main.dart';

// -----------------------------------------------------------------------------
// sync/sync.dart — المزامنة بين الأجهزة (ويندوز والآيفون)
// كل قسم (الشركات، الملاحظات، المهام) يُحفظ كمستند واحد لكل مستخدم في Supabase
// (جدول sync_docs، محمي بـ RLS فلا يرى أحد غير صاحب الحساب بياناته).
// الدمج ثلاثي على مستوى السجل: نقارن النسخة المحلية والنسخة على الخادم بآخر نسخة
// تمت مزامنتها (الأساس)، فيُحفظ ما تغيّر في أي جهاز، وتنتقل الإضافات والحذف بين الأجهزة،
// ولا يضيع شيء عند ربط جهاز جديد فيه بيانات (تُدمج مع الموجود على الخادم).
// -----------------------------------------------------------------------------

// مشروع Supabase «Private». المفتاح العام (publishable) مصمم ليكون داخل التطبيق؛ الحماية من سياسات RLS
// التي لا تسمح لأي حساب إلا بقراءة وكتابة صفوفه. يمكن تغييرهما وقت البناء بـ --dart-define.
const String kSyncUrl = String.fromEnvironment('SYNC_URL', defaultValue: 'https://zqtuwboonwilwkvgqhsp.supabase.co');
const String kSyncKey = String.fromEnvironment('SYNC_KEY', defaultValue: 'sb_publishable_D_oezX4f1hs481AZJ6KVMg_P0Ib64tg');

bool get syncConfigured => kSyncUrl.isNotEmpty && kSyncKey.isNotEmpty;

class SyncException implements Exception {
  SyncException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// نص JSON بترتيب ثابت للمفاتيح، حتى تتطابق نسختان متساويتان مهما اختلف ترتيبهما
/// (قاعدة البيانات تعيد ترتيب مفاتيح jsonb).
String canonicalJson(Object? v) => jsonEncode(_canon(v));

Object? _canon(Object? v) {
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => '$k').toList()..sort();
    return <String, Object?>{for (final String k in keys) k: _canon(v[k])};
  }
  if (v is List) return v.map(_canon).toList();
  return v;
}

/// دمج ثلاثي لمستند قسم: لكل قائمة سجلات (كل سجل له id) نحدد ما تغيّر محلياً وما تغيّر على الخادم.
Map<String, dynamic> mergeSectionDocs(Map<String, dynamic>? base, Map<String, dynamic> local, Map<String, dynamic>? remote) {
  if (remote == null) return local;
  final Map<String, dynamic> out = <String, dynamic>{...remote, ...local};
  final Set<String> keys = <String>{...local.keys, ...remote.keys};
  for (final String key in keys) {
    final Object? l = local[key], r = remote[key], b = base?[key];
    if (l is List || r is List) {
      out[key] = _mergeRecordLists(
        b is List ? b : const <dynamic>[],
        l is List ? l : const <dynamic>[],
        r is List ? r : const <dynamic>[],
      );
    }
  }
  return out;
}

List<dynamic> _mergeRecordLists(List<dynamic> base, List<dynamic> local, List<dynamic> remote) {
  String? idOf(Object? v) => v is Map && v['id'] is String ? v['id'] as String : null;
  Map<String, Object?> index(List<dynamic> list) => <String, Object?>{
        for (final Object? v in list)
          if (idOf(v) != null) idOf(v)!: v,
      };
  final Map<String, Object?> b = index(base), l = index(local), r = index(remote);
  String enc(Object? v) => canonicalJson(v);
  DateTime? stamp(Object? v) =>
      v is Map ? DateTime.tryParse('${v['updatedAt'] ?? v['createdAt'] ?? ''}') : null;

  // الترتيب: ترتيب الجهاز المحلي، ثم الجديد القادم من الخادم.
  final List<String> order = <String>[
    ...l.keys,
    for (final String id in r.keys)
      if (!l.containsKey(id)) id,
  ];
  final List<dynamic> result = <dynamic>[];
  for (final String id in order) {
    final bool inB = b.containsKey(id), inL = l.containsKey(id), inR = r.containsKey(id);
    final String? eb = inB ? enc(b[id]) : null;
    final bool localChanged = inL ? (!inB || enc(l[id]) != eb) : inB;
    final bool remoteChanged = inR ? (!inB || enc(r[id]) != eb) : inB;
    Object? pick;
    if (inL && inR) {
      if (localChanged && remoteChanged) {
        // تعديل في الجهازين: الأحدث تاريخاً يفوز (وعند التساوي المحلي).
        final DateTime? tl = stamp(l[id]), tr = stamp(r[id]);
        pick = (tl != null && tr != null && tr.isAfter(tl)) ? r[id] : l[id];
      } else {
        pick = remoteChanged ? r[id] : l[id];
      }
    } else if (inL) {
      // غير موجود على الخادم: إما جديد محلياً، أو حُذف من جهاز آخر.
      if (!inB || localChanged && enc(l[id]) != eb) pick = l[id];
    } else if (inR) {
      // غير موجود محلياً: إما جديد من جهاز آخر، أو حذفناه هنا.
      if (!inB || remoteChanged && enc(r[id]) != eb) pick = r[id];
    }
    if (pick != null) result.add(pick);
  }
  return result;
}

class SyncService extends ChangeNotifier with WidgetsBindingObserver {
  static const String _sessionKey = 'hesabati.sync.session.v1';
  static const String _basePrefix = 'hesabati.sync.base.';

  final Map<String, JsonSectionStore> _stores = <String, JsonSectionStore>{};
  String? _email;
  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;
  bool _busy = false;
  bool _again = false;
  bool _applying = false;
  String? _lastError;
  DateTime? _lastSync;
  Timer? _debounce;
  Timer? _periodic;

  String? get email => _email;
  bool get signedIn => _refreshToken != null;
  bool get busy => _busy;
  String? get lastError => _lastError;
  DateTime? get lastSync => _lastSync;

  Future<void> init(Workspace ws) async {
    _stores
      ..['companies'] = ws.companies
      ..['notes'] = ws.notes
      ..['tasks'] = ws.tasks
      ..['drive'] = ws.drive;
    for (final JsonSectionStore s in _stores.values) {
      s.addListener(_onLocalChange);
    }
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_sessionKey);
      if (raw != null) {
        final Object? m = jsonDecode(raw);
        if (m is Map) {
          _email = m['email'] as String?;
          _refreshToken = m['refresh'] as String?;
          _userId = m['user'] as String?;
        }
      }
    } catch (e) {
      debugPrint('Hesabati: failed to read sync session: $e');
    }
    WidgetsBinding.instance.addObserver(this);
    if (signedIn && syncConfigured) {
      _periodic = Timer.periodic(const Duration(seconds: 45), (_) => syncNow());
      unawaited(syncNow());
    }
  }

  void _onLocalChange() {
    if (_applying || !signedIn || !syncConfigured) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), syncNow);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && signedIn) unawaited(syncNow());
    if (state == AppLifecycleState.paused && signedIn) unawaited(syncNow());
  }

  // ---------------------------------------------------------------------------
  // الحساب
  // ---------------------------------------------------------------------------

  Map<String, String> get _baseHeaders => <String, String>{'apikey': kSyncKey, 'Content-Type': 'application/json'};

  Future<Map<String, dynamic>> _authCall(String path, Map<String, dynamic> body) async {
    final http.Response res = await http
        .post(Uri.parse('$kSyncUrl/auth/v1/$path'), headers: _baseHeaders, body: jsonEncode(body))
        .timeout(const Duration(seconds: 20));
    final Object? data = res.body.isEmpty ? null : jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final String msg = data is Map ? '${data['msg'] ?? data['error_description'] ?? data['message'] ?? data['error'] ?? ''}' : '';
      throw SyncException(_authError(msg, res.statusCode));
    }
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  String _authError(String msg, int code) {
    final String m = msg.toLowerCase();
    if (m.contains('invalid login')) return tr('البريد أو كلمة المرور غير صحيحة');
    if (m.contains('already registered') || m.contains('already been registered')) return tr('هذا البريد مسجّل بالفعل، استخدم «تسجيل الدخول»');
    if (m.contains('email not confirmed')) return tr('أكّد بريدك أولاً من الرسالة التي وصلتك، ثم سجّل الدخول');
    if (m.contains('password')) return tr('كلمة المرور يجب ألا تقل عن 6 أحرف');
    if (m.contains('rate limit')) return tr('محاولات كثيرة، حاول بعد قليل');
    return msg.isEmpty ? '${tr('تعذر الاتصال بالخادم')} ($code)' : msg;
  }

  String? _userId;

  /// معرّف المستخدم على الخادم (يُستخدم في مسارات ملفات «بيانات»).
  String? get userId => _userId;

  Future<void> _takeSession(Map<String, dynamic> s, String email) async {
    final Object? user = s['user'];
    if (user is Map && user['id'] is String) _userId = user['id'] as String;
    _accessToken = s['access_token'] as String?;
    _refreshToken = s['refresh_token'] as String?;
    final int expires = s['expires_in'] is int ? s['expires_in'] as int : 3600;
    _expiresAt = DateTime.now().add(Duration(seconds: expires - 60));
    _email = email;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode(<String, dynamic>{'email': email, 'refresh': _refreshToken, 'user': _userId}));
  }

  /// تسجيل الدخول أو إنشاء حساب. يعيد رسالة لو احتاج الحساب تأكيد البريد.
  Future<String?> signIn(String email, String password, {required bool create}) async {
    if (!syncConfigured) throw SyncException(tr('المزامنة غير مفعّلة في هذا الإصدار'));
    email = email.trim().toLowerCase();
    if (create) {
      final Map<String, dynamic> res = await _authCall('signup', <String, dynamic>{'email': email, 'password': password});
      if (res['access_token'] == null) return tr('أرسلنا رسالة تأكيد إلى بريدك. افتحها واضغط الرابط، ثم سجّل الدخول هنا.');
      await _takeSession(res, email);
    } else {
      await _takeSession(await _authCall('token?grant_type=password', <String, dynamic>{'email': email, 'password': password}), email);
    }
    // أول مزامنة لهذا الجهاز: لا أساس مشترك، فتُدمج بياناته مع ما على الخادم.
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (final String key in _stores.keys) {
      await prefs.remove('$_basePrefix$key');
    }
    _periodic?.cancel();
    _periodic = Timer.periodic(const Duration(seconds: 45), (_) => syncNow());
    notifyListeners();
    await syncNow();
    return null;
  }

  Future<void> signOut() async {
    _debounce?.cancel();
    _periodic?.cancel();
    _accessToken = null;
    _refreshToken = null;
    _email = null;
    _lastSync = null;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
    for (final String key in _stores.keys) {
      await prefs.remove('$_basePrefix$key');
    }
    notifyListeners();
  }

  Future<String> _token() async {
    if (_accessToken != null && _expiresAt != null && DateTime.now().isBefore(_expiresAt!)) return _accessToken!;
    final String? refresh = _refreshToken;
    if (refresh == null) throw SyncException(tr('سجّل الدخول أولاً'));
    try {
      await _takeSession(await _authCall('token?grant_type=refresh_token', <String, dynamic>{'refresh_token': refresh}), _email ?? '');
    } on SyncException {
      await signOut();
      throw SyncException(tr('انتهت جلسة المزامنة، سجّل الدخول مرة أخرى'));
    }
    return _accessToken!;
  }

  // ---------------------------------------------------------------------------
  // المزامنة
  // ---------------------------------------------------------------------------

  /// ترويسات طلب موثّق (للمخزن)؛ null إن لم يكن المستخدم مسجّلاً.
  Future<Map<String, String>?> authHeaders() async {
    if (!signedIn || !syncConfigured) return null;
    try {
      return <String, String>{'apikey': kSyncKey, 'Authorization': 'Bearer ${await _token()}'};
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> _restHeaders() async => <String, String>{
        ..._baseHeaders,
        'Authorization': 'Bearer ${await _token()}',
        'Prefer': 'return=representation',
      };

  Future<void> syncNow() async {
    if (!signedIn || !syncConfigured) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      for (final MapEntry<String, JsonSectionStore> e in _stores.entries) {
        await _syncOne(e.key, e.value);
      }
      _lastSync = DateTime.now();
      final JsonSectionStore? drive = _stores['drive'];
      if (drive is DriveStore) await drive.pumpTransfers();
    } on SyncException catch (e) {
      _lastError = e.message;
    } catch (e) {
      _lastError = tr('تعذر الاتصال بالخادم، ستُعاد المحاولة تلقائياً');
      debugPrint('Hesabati: sync failed: $e');
    } finally {
      _busy = false;
      notifyListeners();
      if (_again) {
        _again = false;
        unawaited(syncNow());
      }
    }
  }

  Future<void> _syncOne(String key, JsonSectionStore store) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (int attempt = 0; attempt < 4; attempt++) {
      final Map<String, String> headers = await _restHeaders();
      // فهرس «بيانات» في جدول مستقل (sync_docs_drive) بلا عمود key.
      final bool own = key == 'drive';
      final String table = own ? 'sync_docs_drive' : 'sync_docs';
      final String filter = own ? '' : 'key=eq.$key&';
      final http.Response get = await http
          .get(Uri.parse('$kSyncUrl/rest/v1/$table?${filter}select=data,version'), headers: headers)
          .timeout(const Duration(seconds: 20));
      if (get.statusCode >= 400) throw SyncException('${tr('خطأ من الخادم')} (${get.statusCode})');
      final List<dynamic> rows = jsonDecode(get.body) as List<dynamic>;
      final Map<String, dynamic>? remote =
          rows.isEmpty ? null : Map<String, dynamic>.from(rows.first['data'] as Map);
      final int version = rows.isEmpty ? 0 : (rows.first['version'] as num).toInt();

      final String? rawBase = prefs.getString('$_basePrefix$key');
      final Map<String, dynamic>? base = rawBase == null ? null : Map<String, dynamic>.from(jsonDecode(rawBase) as Map);
      final Map<String, dynamic> local = jsonDecode(jsonEncode(store.toJson())) as Map<String, dynamic>;
      final Map<String, dynamic> merged = mergeSectionDocs(base, local, remote);
      final String mergedText = canonicalJson(merged);

      if (remote == null || canonicalJson(remote) != mergedText) {
        final http.Response put = remote == null
            ? await http
                .post(Uri.parse('$kSyncUrl/rest/v1/$table'),
                    headers: headers,
                    body: jsonEncode(<String, dynamic>{if (!own) 'key': key, 'data': merged, 'version': 1}))
                .timeout(const Duration(seconds: 20))
            : await http
                .patch(Uri.parse('$kSyncUrl/rest/v1/$table?${filter}version=eq.$version'),
                    headers: headers,
                    body: jsonEncode(<String, dynamic>{'data': merged, 'version': version + 1, 'updated_at': DateTime.now().toUtc().toIso8601String()}))
                .timeout(const Duration(seconds: 20));
        final bool conflict = put.statusCode == 409 || (put.statusCode < 300 && (jsonDecode(put.body) as List<dynamic>).isEmpty);
        if (conflict) continue; // جهاز آخر كتب في نفس اللحظة: نعيد القراءة والدمج.
        if (put.statusCode >= 400) throw SyncException('${tr('خطأ من الخادم')} (${put.statusCode})');
      }
      if (canonicalJson(local) != mergedText) {
        _applying = true;
        try {
          store.restore(merged);
          await store.save();
        } finally {
          _applying = false;
        }
      }
      await prefs.setString('$_basePrefix$key', mergedText);
      return;
    }
    throw SyncException(tr('تعارض متكرر في المزامنة، ستُعاد المحاولة'));
  }
}

final SyncService appSync = SyncService();

// -----------------------------------------------------------------------------
// واجهة المزامنة في الإعدادات
// -----------------------------------------------------------------------------

class SyncSettingsGroup extends StatelessWidget {
  const SyncSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appSync,
      builder: (BuildContext context, Widget? _) {
        final bool on = appSync.signedIn;
        final String status = !syncConfigured
            ? tr('غير مفعّلة في هذا الإصدار')
            : !on
                ? tr('سجّل الدخول لمزامنة الكمبيوتر والآيفون')
                : appSync.busy
                    ? tr('جارٍ المزامنة…')
                    : appSync.lastError ??
                        (appSync.lastSync == null
                            ? appSync.email!
                            : '${appSync.email} · ${tr('آخر مزامنة')} ${AppDates.time(appSync.lastSync!)}');
        return _SettingsGroup(
          title: 'المزامنة بين الأجهزة',
          children: <Widget>[
            _SettingsTile(
              icon: on ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
              color: on ? AppColors.income : AppSwatches.at(11),
              title: on ? 'المزامنة مفعّلة' : 'تفعيل المزامنة',
              subtitle: status,
              onTap: !syncConfigured ? () {} : (on ? () => appSync.syncNow() : () => showSyncSignIn(context)),
              trailing: on && appSync.busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : null,
            ),
            if (on)
              _SettingsTile(
                icon: Icons.logout_rounded,
                color: AppSwatches.at(0),
                title: 'تسجيل الخروج من المزامنة',
                subtitle: 'تبقى البيانات على هذا الجهاز',
                onTap: () async {
                  final bool ok = await confirmDialog(
                    context,
                    title: 'تسجيل الخروج من المزامنة',
                    message: 'سيتوقف هذا الجهاز عن المزامنة، وتبقى بياناته عليه كما هي.',
                    confirmLabel: 'تسجيل الخروج',
                  );
                  if (ok) await appSync.signOut();
                },
              ),
          ],
        );
      },
    );
  }
}

Future<void> showSyncSignIn(BuildContext context) {
  final TextEditingController email = TextEditingController();
  final TextEditingController password = TextEditingController();
  bool create = false;
  bool busy = false;
  bool obscure = true;
  String? error;
  String? info;
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setLocal) {
        Future<void> go() async {
          if (busy) return;
          if (!email.text.contains('@') || password.text.length < 6) {
            setLocal(() => error = tr('اكتب بريداً صحيحاً وكلمة مرور من 6 أحرف على الأقل'));
            return;
          }
          setLocal(() {
            busy = true;
            error = null;
            info = null;
          });
          try {
            final String? msg = await appSync.signIn(email.text, password.text, create: create);
            if (!dialogContext.mounted) return;
            if (msg != null) {
              setLocal(() {
                busy = false;
                info = msg;
                create = false;
              });
            } else {
              Navigator.of(dialogContext).pop();
            }
          } on SyncException catch (e) {
            setLocal(() {
              busy = false;
              error = e.message;
            });
          } catch (_) {
            setLocal(() {
              busy = false;
              error = tr('تعذر الاتصال بالخادم. تأكد من الإنترنت');
            });
          }
        }

        return AlertDialog(
          title: Text(create ? 'إنشاء حساب مزامنة' : 'تسجيل الدخول للمزامنة'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text('استخدم نفس البريد وكلمة المرور على الكمبيوتر والآيفون، فتظهر بياناتك على الجهازين.'),
                const SizedBox(height: 14),
                TextField(
                  controller: email,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'كلمة المرور',
                    helperText: create ? '6 أحرف أو أرقام على الأقل' : null,
                    errorText: error,
                    suffixIcon: IconButton(
                      tooltip: obscure ? 'إظهار' : 'إخفاء',
                      onPressed: () => setLocal(() => obscure = !obscure),
                      icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    ),
                  ),
                  onSubmitted: (_) => go(),
                ),
                if (info != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(info!, style: TextStyle(color: context.palette.incomeText)),
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: busy ? null : () => setLocal(() {
                      create = !create;
                      error = null;
                    }),
                    child: Text(create ? 'عندي حساب بالفعل — تسجيل الدخول' : 'أول مرة؟ إنشاء حساب'),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: busy ? null : () => Navigator.of(dialogContext).pop(), child: const Text('إلغاء')),
            FilledButton(
              onPressed: busy ? null : go,
              child: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(create ? 'إنشاء الحساب' : 'تسجيل الدخول'),
            ),
          ],
        );
      },
    ),
  ).whenComplete(() {
    email.dispose();
    password.dispose();
  });
}
