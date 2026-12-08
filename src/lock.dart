part of '../main.dart';

// -----------------------------------------------------------------------------
// security/lock.dart — قفل البرنامج بكلمة مرور
// عند التفعيل لا تظهر أي بيانات قبل إدخال كلمة المرور: عند فتح البرنامج، وبعد 10 دقائق
// بلا استخدام، وعند العودة للبرنامج بعد تركه في الخلفية، أو عند الضغط على «قفل الآن».
// كلمة المرور لا تُحفظ نفسها: يُحفظ ناتج PBKDF2-SHA256 لها مع ملح عشوائي.
// عند التفعيل يُعرض «رمز استرداد» يفتح البرنامج إذا نُسيت كلمة المرور.
// -----------------------------------------------------------------------------

class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  static const String _key = 'hesabati.lock.v1';
  static const int _iterations = 60000;
  static const Duration idleTimeout = Duration(minutes: 10);
  static const Duration backgroundGrace = Duration(minutes: 1);

  Map<String, dynamic>? _record;
  bool _locked = false;
  int _failures = 0;
  DateTime? _blockedUntil;
  DateTime? _backgroundSince;
  Timer? _idle;

  bool get enabled => _record != null;
  bool get locked => enabled && _locked;

  /// المدة المتبقية قبل السماح بمحاولة جديدة بعد محاولات خاطئة متتالية.
  Duration get waitRemaining {
    final DateTime? until = _blockedUntil;
    if (until == null) return Duration.zero;
    final Duration left = until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  Future<void> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map && (decoded['hash'] is String || decoded['mode'] == 'device')) {
          _record = Map<String, dynamic>.from(decoded);
        }
      }
    } catch (e) {
      debugPrint('Hesabati: failed to read lock: $e');
    }
    _locked = enabled;
    WidgetsBinding.instance.addObserver(this);
  }

  static String _randomBase64(int bytes) {
    final math.Random r = math.Random.secure();
    return base64Encode(List<int>.generate(bytes, (_) => r.nextInt(256)));
  }

  static String _pbkdf2(String secret, String salt, int iterations) {
    final Hmac hmac = Hmac(sha256, utf8.encode(secret));
    final List<int> block = <int>[...base64Decode(salt), 0, 0, 0, 1];
    List<int> u = hmac.convert(block).bytes;
    final List<int> out = List<int>.of(u);
    for (int i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (int j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return base64Encode(out);
  }

  static bool _equals(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _normalizeRecovery(String code) =>
      Fmt.normalizeDigits(code).toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// قفل الجهاز نفسه: Windows Hello على الكمبيوتر، وFace ID أو البصمة على الهاتف.
  bool get deviceMode => _record?['mode'] == 'device';

  static String get deviceAuthName => switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'Windows Hello',
        TargetPlatform.iOS => 'Face ID',
        TargetPlatform.macOS => 'Touch ID',
        _ => 'بصمة الجهاز',
      };

  static Future<bool> deviceSupported() async {
    if (kIsWeb) return false;
    try {
      return await LocalAuthentication().isDeviceSupported();
    } catch (e) {
      debugPrint('Hesabati: device auth unavailable: $e');
      return false;
    }
  }

  /// يطلب من النظام التحقق من صاحب الجهاز (وجه، بصمة، أو رمز PIN الخاص بالجهاز).
  static Future<bool> authenticateDevice(String reason) async {
    try {
      return await LocalAuthentication().authenticate(
        localizedReason: tr(reason),
        options: const AuthenticationOptions(stickyAuth: true),
      );
    } catch (e) {
      debugPrint('Hesabati: device auth failed: $e');
      return false;
    }
  }

  bool _deviceBusy = false;

  Future<bool> unlockWithDevice() async {
    if (_deviceBusy || !locked) return false;
    _deviceBusy = true;
    final bool ok = await authenticateDevice('افتح حساباتي');
    _deviceBusy = false;
    if (ok) {
      _failures = 0;
      _blockedUntil = null;
      _locked = false;
      _restartIdle();
      notifyListeners();
    }
    return ok;
  }

  static String _newRecovery() {
    const String alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final math.Random r = math.Random.secure();
    return List<String>.generate(12, (_) => alphabet[r.nextInt(alphabet.length)]).join();
  }

  static String _formatRecovery(String c) => '${c.substring(0, 4)}-${c.substring(4, 8)}-${c.substring(8)}';

  /// يفعّل القفل بـ Windows Hello / Face ID. يعيد رمز استرداد لحالة تعطل التحقق على الجهاز.
  Future<String> enableDevice() async {
    final String recovery = _newRecovery();
    final String recoverySalt = _randomBase64(16);
    _record = <String, dynamic>{
      'mode': 'device',
      'iterations': _iterations,
      'recoverySalt': recoverySalt,
      'recoveryHash': await compute(_hashArgs, <Object>[recovery, recoverySalt, _iterations]),
    };
    _locked = false;
    _failures = 0;
    _blockedUntil = null;
    await _save();
    _restartIdle();
    notifyListeners();
    return _formatRecovery(recovery);
  }

  /// يفعّل القفل أو يغيّر كلمة المرور. يعيد رمز الاسترداد الجديد ليحفظه المستخدم.
  Future<String> setPassword(String password) async {
    final String recovery = _newRecovery();
    final String salt = _randomBase64(16);
    final String recoverySalt = _randomBase64(16);
    _record = <String, dynamic>{
      'mode': 'password',
      'salt': salt,
      'iterations': _iterations,
      'hash': await compute(_hashArgs, <Object>[password, salt, _iterations]),
      'recoverySalt': recoverySalt,
      'recoveryHash': await compute(_hashArgs, <Object>[recovery, recoverySalt, _iterations]),
    };
    _locked = false;
    _failures = 0;
    _blockedUntil = null;
    await _save();
    _restartIdle();
    notifyListeners();
    return _formatRecovery(recovery);
  }

  static String _hashArgs(List<Object> a) => _pbkdf2(a[0] as String, a[1] as String, a[2] as int);

  Future<bool> _check(String secret, String saltKey, String hashKey) async {
    final Map<String, dynamic>? rec = _record;
    if (rec == null || rec[saltKey] is! String || rec[hashKey] is! String) return false;
    final int iterations = rec['iterations'] is int ? rec['iterations'] as int : _iterations;
    final String hash = await compute(_hashArgs, <Object>[secret, rec[saltKey] as String, iterations]);
    return _equals(hash, rec[hashKey] as String);
  }

  Future<bool> verify(String password) => _check(password, 'salt', 'hash');

  /// محاولة فتح البرنامج. بعد 5 محاولات خاطئة يُطلب الانتظار ويتضاعف وقته.
  Future<bool> unlock(String password) async {
    if (waitRemaining > Duration.zero) return false;
    final bool ok = await verify(password);
    if (ok) {
      _failures = 0;
      _blockedUntil = null;
      _locked = false;
      _restartIdle();
    } else {
      _failures++;
      if (_failures >= 5) {
        _blockedUntil = DateTime.now().add(Duration(seconds: 30 * (1 << math.min(_failures - 5, 5))));
      }
    }
    notifyListeners();
    return ok;
  }

  /// يفتح البرنامج برمز الاسترداد ويلغي القفل، ليضع المستخدم كلمة مرور جديدة.
  Future<bool> recover(String code) async {
    if (waitRemaining > Duration.zero) return false;
    final bool ok = await _check(_normalizeRecovery(code), 'recoverySalt', 'recoveryHash');
    if (ok) {
      await disable();
    } else {
      _failures++;
      if (_failures >= 5) {
        _blockedUntil = DateTime.now().add(Duration(seconds: 30 * (1 << math.min(_failures - 5, 5))));
      }
      notifyListeners();
    }
    return ok;
  }

  Future<void> disable() async {
    _record = null;
    _locked = false;
    _failures = 0;
    _blockedUntil = null;
    _idle?.cancel();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (e) {
      debugPrint('Hesabati: failed to remove lock: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_record));
    } catch (e) {
      debugPrint('Hesabati: failed to save lock: $e');
    }
  }

  void lockNow() {
    if (!enabled || _locked) return;
    _locked = true;
    _idle?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    notifyListeners();
  }

  /// يُستدعى مع كل لمسة أو حركة أو ضغطة مفتاح.
  void activity() {
    if (enabled && !_locked) _restartIdle();
  }

  void _restartIdle() {
    _idle?.cancel();
    if (enabled) _idle = Timer(idleTimeout, lockNow);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _backgroundSince ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final DateTime? since = _backgroundSince;
      _backgroundSince = null;
      if (since != null && DateTime.now().difference(since) >= backgroundGrace) lockNow();
    }
  }
}

final AppLock appLock = AppLock();

// -----------------------------------------------------------------------------
// بوابة القفل: تخفي التطبيق كله خلف شاشة كلمة المرور
// -----------------------------------------------------------------------------

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool _onKey(KeyEvent event) {
    appLock.activity();
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyL &&
        HardwareKeyboard.instance.isControlPressed) {
      appLock.lockNow();
      return appLock.enabled;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    appLock.activity();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appLock,
      builder: (BuildContext context, Widget? child) {
        final bool locked = appLock.locked;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => appLock.activity(),
          onPointerHover: (_) => appLock.activity(),
          onPointerSignal: (_) => appLock.activity(),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // التطبيق يبقى في مكانه (فلا يضيع ما كنت تعمل عليه) لكنه مخفي ولا يستقبل أي إدخال.
              Offstage(
                offstage: locked,
                child: TickerMode(
                  enabled: !locked,
                  child: ExcludeFocus(excluding: locked, child: child!),
                ),
              ),
              // للشاشة Navigator خاص بها حتى تعمل نوافذها (نسيت كلمة المرور) فوق كل شيء.
              if (locked)
                HeroControllerScope.none(
                  child: Navigator(
                    onGenerateRoute: (RouteSettings settings) =>
                        PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const LockScreen()),
                  ),
                ),
            ],
          ),
        );
      },
      child: widget.child,
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _password = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  Timer? _ticker;

  Future<void> _device() async {
    final bool ok = await appLock.unlockWithDevice();
    if (!ok && mounted) setState(() => _error = 'لم يتم التحقق. حاول مرة أخرى');
  }

  @override
  void initState() {
    super.initState();
    if (appLock.deviceMode) WidgetsBinding.instance.addPostFrameCallback((_) => _device());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && appLock.waitRemaining > Duration.zero) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _password.text.isEmpty || appLock.waitRemaining > Duration.zero) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final bool ok = await appLock.unlock(_password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _error = 'كلمة المرور غير صحيحة';
        _password.clear();
      }
    });
    if (!ok) _focus.requestFocus();
  }

  Future<void> _forgot() async {
    final TextEditingController code = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        String? error;
        bool busy = false;
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            Future<void> go() async {
              if (busy) return;
              setLocal(() {
                busy = true;
                error = null;
              });
              final bool done = await appLock.recover(code.text);
              if (!dialogContext.mounted) return;
              if (done) {
                Navigator.of(dialogContext).pop(true);
              } else {
                setLocal(() {
                  busy = false;
                  error = 'رمز الاسترداد غير صحيح';
                });
              }
            }

            return AlertDialog(
              title: const Text('نسيت كلمة المرور؟'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text('أدخل رمز الاسترداد الذي ظهر لك عند تفعيل القفل. سيُلغى القفل، ويمكنك بعدها وضع كلمة مرور جديدة من الإعدادات.'),
                    const SizedBox(height: 14),
                    TextField(
                      controller: code,
                      autofocus: true,
                      textCapitalization: TextCapitalization.characters,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: 'رمز الاسترداد', hintText: 'XXXX-XXXX-XXXX', errorText: error),
                      onSubmitted: (_) => go(),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('إلغاء')),
                FilledButton(onPressed: busy ? null : go, child: const Text('فتح البرنامج')),
              ],
            );
          },
        );
      },
    );
    code.dispose();
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(seconds: 4),
        persist: false,
        content: Text('أُلغي القفل. ضع كلمة مرور جديدة من الإعدادات.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppPalette palette = context.palette;
    final Duration wait = appLock.waitRemaining;
    final bool blocked = wait > Duration.zero;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[AppColors.lapisLight, AppColors.lapisDeep],
                        ),
                        border: Border.all(color: fade(AppColors.gold, 0.85), width: 2),
                      ),
                      child: const Icon(Icons.lock_rounded, color: Colors.white, size: 36),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('حساباتي',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: palette.textPrimary)),
                  const SizedBox(height: 4),
                  Text(
                      appLock.deviceMode
                          ? '${tr('البرنامج مقفل. افتحه بـ')} ${AppLock.deviceAuthName}'
                          : 'البرنامج مقفل. أدخل كلمة المرور للمتابعة',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: palette.textMuted)),
                  if (appLock.deviceMode) ...<Widget>[
                    const SizedBox(height: 26),
                    FilledButton.icon(
                      onPressed: _device,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      icon: Icon(defaultTargetPlatform == TargetPlatform.windows
                          ? Icons.face_retouching_natural_rounded
                          : Icons.fingerprint_rounded),
                      label: Text('${tr('فتح بـ')} ${AppLock.deviceAuthName}'),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(_error!,
                            textAlign: TextAlign.center, style: TextStyle(color: palette.expenseText, fontSize: 13)),
                      ),
                    const SizedBox(height: 8),
                  ] else ...<Widget>[
                  const SizedBox(height: 26),
                  TextField(
                    controller: _password,
                    focusNode: _focus,
                    autofocus: true,
                    obscureText: _obscure,
                    enabled: !blocked,
                    enableSuggestions: false,
                    autocorrect: false,
                    keyboardType: TextInputType.visiblePassword,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: const Icon(Icons.key_rounded),
                      errorText: blocked ? 'محاولات خاطئة كثيرة. انتظر ${wait.inSeconds + 1} ثانية' : _error,
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'إظهار' : 'إخفاء',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy || blocked ? null : _submit,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.lock_open_rounded),
                    label: const Text('فتح'),
                  ),
                  const SizedBox(height: 8),
                  ],
                  TextButton(
                    onPressed: _forgot,
                    child: Text(appLock.deviceMode
                        ? '${tr('لا يعمل')} ${AppLock.deviceAuthName}${tr('؟ استخدم رمز الاسترداد')}'
                        : 'نسيت كلمة المرور؟'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// إعداد القفل من الإعدادات
// -----------------------------------------------------------------------------

/// يطلب كلمة مرور جديدة مرتين. يعيدها أو null عند الإلغاء.
Future<String?> askNewPassword(BuildContext context) {
  final TextEditingController first = TextEditingController();
  final TextEditingController second = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) {
      String? error;
      bool obscure = true;
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          void save() {
            final String a = first.text;
            if (a.length < 4) {
              setLocal(() => error = 'كلمة المرور يجب ألا تقل عن 4 أحرف أو أرقام');
            } else if (a != second.text) {
              setLocal(() => error = 'كلمتا المرور غير متطابقتين');
            } else {
              Navigator.of(dialogContext).pop(a);
            }
          }

          return AlertDialog(
            title: const Text('كلمة مرور البرنامج'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: first,
                    autofocus: true,
                    obscureText: obscure,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور الجديدة',
                      helperText: '4 أحرف أو أرقام على الأقل',
                      suffixIcon: IconButton(
                        tooltip: obscure ? 'إظهار' : 'إخفاء',
                        onPressed: () => setLocal(() => obscure = !obscure),
                        icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: second,
                    obscureText: obscure,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: 'تأكيد كلمة المرور', errorText: error),
                    onSubmitted: (_) => save(),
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
      );
    },
  ).whenComplete(() {
    first.dispose();
    second.dispose();
  });
}

/// يطلب كلمة المرور الحالية (لإلغاء القفل أو تغييرها). يعيد true إن كانت صحيحة.
Future<bool> confirmCurrentPassword(BuildContext context, {required String title}) async {
  final TextEditingController controller = TextEditingController();
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      String? error;
      bool busy = false;
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          Future<void> go() async {
            if (busy) return;
            setLocal(() => busy = true);
            final bool valid = await appLock.verify(controller.text);
            if (!dialogContext.mounted) return;
            if (valid) {
              Navigator.of(dialogContext).pop(true);
            } else {
              setLocal(() {
                busy = false;
                error = 'كلمة المرور غير صحيحة';
              });
            }
          }

          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              child: TextField(
                controller: controller,
                autofocus: true,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(labelText: 'كلمة المرور الحالية', errorText: error),
                onSubmitted: (_) => go(),
              ),
            ),
            actions: <Widget>[
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('إلغاء')),
              FilledButton(onPressed: busy ? null : go, child: const Text('متابعة')),
            ],
          );
        },
      );
    },
  );
  controller.dispose();
  return ok ?? false;
}

/// يعرض رمز الاسترداد مرة واحدة مع زر نسخ.
Future<void> showRecoveryCode(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext dialogContext) {
      final AppPalette palette = dialogContext.palette;
      return AlertDialog(
        title: const Text('احفظ رمز الاسترداد'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('إذا نسيت كلمة المرور فهذا الرمز وحده يفتح البرنامج دون فقد بياناتك. اكتبه في مكان آمن خارج الجهاز؛ لن يظهر مرة أخرى.'),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: BoxDecoration(
                  color: palette.chip,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.cardBorder),
                ),
                child: SelectableText(
                  code,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    color: palette.textPrimary,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            icon: const Icon(Icons.copy_rounded),
            label: const Text('نسخ'),
          ),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('حفظته')),
        ],
      );
    },
  );
}

/// يعرض طريقتي القفل: قفل الجهاز (موصى به) أو كلمة مرور خاصة بالبرنامج.
Future<bool?> _chooseDeviceLock(BuildContext context) {
  final String name = AppLock.deviceAuthName;
  return showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => SimpleDialog(
      title: const Text('طريقة فتح البرنامج'),
      children: <Widget>[
        SimpleDialogOption(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: ListTile(
            leading: const Icon(Icons.fingerprint_rounded, size: 30),
            title: Text('$name ${tr('(موصى به)')}'),
            subtitle: const Text('بالوجه أو البصمة أو رمز PIN الخاص بالجهاز، بدون كلمة مرور جديدة تحفظها'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const ListTile(
            leading: Icon(Icons.password_rounded, size: 30),
            title: Text('كلمة مرور خاصة بالبرنامج'),
            subtitle: Text('تكتبها في كل مرة تفتح فيها البرنامج'),
          ),
        ),
      ],
    ),
  );
}

Future<void> enableAppLock(BuildContext context) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  String code;
  final bool device = await AppLock.deviceSupported();
  if (!context.mounted) return;
  final bool? useDevice = device ? await _chooseDeviceLock(context) : false;
  if (useDevice == null || !context.mounted) return;
  if (useDevice) {
    if (!await AppLock.authenticateDevice('تأكيد تفعيل قفل حساباتي')) {
      messenger.showSnackBar(const SnackBar(duration: Duration(seconds: 3), persist: false, content: Text('لم يتم التحقق، فلم يُفعَّل القفل')));
      return;
    }
    code = await appLock.enableDevice();
  } else {
    final String? password = await askNewPassword(context);
    if (password == null || !context.mounted) return;
    code = await appLock.setPassword(password);
  }
  if (!context.mounted) return;
  await showRecoveryCode(context, code);
  messenger.showSnackBar(const SnackBar(
    duration: Duration(seconds: 3),
    persist: false,
    content: Text('تم تفعيل القفل. اضغط Ctrl+L في أي وقت لقفل البرنامج.'),
  ));
}

/// يتحقق من صاحب البرنامج بطريقة القفل الحالية.
Future<bool> _confirmOwner(BuildContext context, String title) => appLock.deviceMode
    ? AppLock.authenticateDevice(title)
    : confirmCurrentPassword(context, title: title);

Future<void> changeAppLockPassword(BuildContext context) async {
  if (!await _confirmOwner(context, 'تغيير طريقة القفل')) return;
  if (!context.mounted) return;
  await enableAppLock(context);
}

Future<void> disableAppLock(BuildContext context) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  if (!await _confirmOwner(context, 'إلغاء قفل البرنامج')) return;
  await appLock.disable();
  messenger.showSnackBar(const SnackBar(duration: kSnackDuration, persist: false, content: Text('أُلغي قفل البرنامج')));
}

/// مجموعة «الأمان» في الإعدادات.
class LockSettingsGroup extends StatelessWidget {
  const LockSettingsGroup({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appLock,
      builder: (BuildContext context, Widget? _) {
        final bool on = appLock.enabled;
        return _SettingsGroup(
          title: 'الأمان',
          children: <Widget>[
            _SettingsTile(
              icon: Icons.lock_rounded,
              color: AppSwatches.at(0),
              title: 'قفل البرنامج',
              subtitle: on
                  ? '${appLock.deviceMode ? AppLock.deviceAuthName : tr('كلمة مرور')} · ${tr('يُطلب عند الفتح وبعد 10 دقائق بلا استخدام')}'
                  : '${tr('لا يفتح أحد البرنامج إلا بـ')} ${AppLock.deviceAuthName} ${tr('أو كلمة مرور')}',
              trailing: Switch(
                value: on,
                onChanged: (bool v) => v ? enableAppLock(context) : disableAppLock(context),
              ),
              onTap: () => on ? disableAppLock(context) : enableAppLock(context),
            ),
            if (on) ...<Widget>[
              _SettingsTile(
                icon: Icons.password_rounded,
                color: AppSwatches.at(5),
                title: 'تغيير طريقة القفل',
                subtitle: 'أو كلمة المرور، ويُصدر رمز استرداد جديد',
                onTap: () => changeAppLockPassword(context),
              ),
              _SettingsTile(
                icon: Icons.lock_clock_rounded,
                color: AppSwatches.at(9),
                title: 'قفل الآن',
                subtitle: 'Ctrl+L',
                onTap: appLock.lockNow,
              ),
            ],
          ],
        );
      },
    );
  }
}
