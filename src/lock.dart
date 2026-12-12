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

  /// يوجد كلمة مرور للبرنامج.
  bool get hasPassword => _record?['hash'] is String;

  /// الدخول ببصمة الوجه / Windows Hello مفعّل (بجانب كلمة المرور أو وحده في الإصدارات السابقة).
  bool get bioEnabled => deviceMode || _record?['bio'] == true;

  Future<void> setBio(bool value) async {
    final Map<String, dynamic>? rec = _record;
    if (rec == null) return;
    rec['bio'] = value;
    await _save();
    notifyListeners();
  }

  static String get deviceAuthName => switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'Windows Hello',
        TargetPlatform.iOS => tr('بصمة الوجه'),
        TargetPlatform.macOS => 'Touch ID',
        _ => tr('البصمة'),
      };

  static IconData get deviceAuthIcon => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.windows
      ? Icons.face_retouching_natural_rounded
      : Icons.fingerprint_rounded;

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
        persistAcrossBackgrounding: true,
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
    final bool ok = await authenticateDevice('افتح Private');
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
  Future<String> setPassword(String password, {bool bio = false}) async {
    final String recovery = _newRecovery();
    final String salt = _randomBase64(16);
    final String recoverySalt = _randomBase64(16);
    _record = <String, dynamic>{
      'mode': 'password',
      if (bio) 'bio': true,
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
      // اللغة أيضاً: زر English/عربي في شاشة الدخول يعيد بناءها باللغة الجديدة فوراً.
      listenable: Listenable.merge(<Listenable>[appLock, appLanguage]),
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
                    key: ValueKey<String>('lock-${appLanguage.code}'),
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

  int _bioFails = 0;

  Future<void> _device() async {
    final bool ok = await appLock.unlockWithDevice();
    if (ok || !mounted) return;
    setState(() {
      _bioFails++;
      _error = _bioFails >= 3 && appLock.hasPassword
          ? tr('تعذر التحقق بالبصمة 3 مرات. اكتب كلمة المرور')
          : tr('لم يتم التحقق. حاول مرة أخرى');
    });
    if (_bioFails >= 3 && appLock.hasPassword) _focus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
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
              // الخانة تقبل كلمة المرور نفسها أو رمز الاسترداد.
              bool done = false;
              if (appLock.hasPassword && await appLock.unlock(code.text)) {
                if (dialogContext.mounted) Navigator.of(dialogContext).pop(false);
                return;
              }
              done = await appLock.recover(code.text);
              if (!dialogContext.mounted) return;
              if (done) {
                Navigator.of(dialogContext).pop(true);
              } else {
                setLocal(() {
                  busy = false;
                  error = appLock.hasPassword ? 'كلمة المرور أو رمز الاسترداد غير صحيح' : 'رمز الاسترداد غير صحيح';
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
                    Text(appLock.hasPassword
                        ? 'اكتب كلمة المرور لفتح البرنامج. وإن نسيتها، اكتب رمز الاسترداد الذي ظهر لك عند تفعيل القفل (سيُلغى القفل، وتضع كلمة مرور جديدة من الإعدادات).'
                        : 'أدخل رمز الاسترداد الذي ظهر لك عند تفعيل القفل. سيُلغى القفل، ويمكنك بعدها وضع كلمة مرور جديدة من الإعدادات.'),
                    const SizedBox(height: 14),
                    TextField(
                      controller: code,
                      autofocus: true,
                      obscureText: appLock.hasPassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.visiblePassword,
                      textCapitalization: appLock.hasPassword ? TextCapitalization.none : TextCapitalization.characters,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: appLock.hasPassword ? 'كلمة المرور أو رمز الاسترداد' : 'رمز الاسترداد',
                        hintText: appLock.hasPassword ? null : 'XXXX-XXXX-XXXX',
                        errorText: error,
                      ),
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
    final Duration wait = appLock.waitRemaining;
    final bool blocked = wait > Duration.zero;
    final bool dark = context.isDark;
    final bool password = appLock.hasPassword;
    final bool bio = appLock.bioEnabled;
    final Size size = MediaQuery.sizeOf(context);
    final double headerHeight = math.min(300, size.height * 0.32);
    final Color cardColor = dark ? const Color(0xFF141416) : Colors.white;
    final Color fieldColor = dark ? const Color(0xFF1C1C1F) : const Color(0xFFF7F7F8);
    final Color fieldBorder = dark ? const Color(0xFF2C2C30) : const Color(0xFFE2E2E5);
    final Color textMain = dark ? const Color(0xFFF2F2F2) : const Color(0xFF1C1C1E);
    final Color textSoft = dark ? const Color(0xFFA0A0A8) : const Color(0xFF6B6B73);
    const Color brand = AppColors.lapis;

    final bool canSubmit = _hasText && !_busy && !blocked;

    final Widget passwordField = TextField(
      controller: _password,
      focusNode: _focus,
      obscureText: _obscure,
      enabled: !blocked,
      enableSuggestions: false,
      autocorrect: false,
      keyboardType: TextInputType.visiblePassword,
      style: TextStyle(fontSize: 17, color: textMain),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        hintText: 'كلمة المرور',
        hintStyle: TextStyle(color: textSoft, fontSize: 16),
        filled: true,
        fillColor: fieldColor,
        contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: fieldBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: fieldBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: brand, width: 1.6)),
        suffixIcon: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: IconButton(
            tooltip: _obscure ? 'إظهار' : 'إخفاء',
            onPressed: () => setState(() => _obscure = !_obscure),
            icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: textSoft),
          ),
        ),
      ),
    );

    final Widget signInButton = SizedBox(
      height: 58,
      child: FilledButton(
        onPressed: canSubmit ? _submit : null,
        style: FilledButton.styleFrom(
          backgroundColor: brand,
          disabledBackgroundColor: fade(brand, dark ? 0.35 : 0.28),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.75),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        child: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : const Text('تسجيل الدخول'),
      ),
    );

    final Widget bioButton = SizedBox(
      height: 58,
      child: FilledButton.icon(
        onPressed: _busy ? null : _device,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.lapisDeep,
          foregroundColor: AppColors.gold,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          padding: const EdgeInsets.symmetric(horizontal: 18),
        ),
        icon: Icon(AppLock.deviceAuthIcon, size: 28),
        label: FittedBox(child: Text(AppLock.deviceAuthName)),
      ),
    );

    final Widget card = Container(
      padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.5 : 0.10), blurRadius: 30, offset: const Offset(0, 10))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('${tr('مرحبًا بك في')} Private', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: textMain)),
          const SizedBox(height: 6),
          Text(password ? 'أدخل كلمة المرور للمتابعة' : '${tr('افتح البرنامج بـ')} ${AppLock.deviceAuthName}',
              style: TextStyle(fontSize: 14, color: textSoft)),
          const SizedBox(height: 22),
          if (password) ...<Widget>[
            passwordField,
            if (blocked || _error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  blocked ? '${tr('محاولات خاطئة كثيرة. انتظر')} ${wait.inSeconds + 1} ${tr('ثانية')}' : _error!,
                  style: TextStyle(color: context.palette.expenseText, fontSize: 13.5),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _forgot,
                style: TextButton.styleFrom(foregroundColor: textSoft, padding: const EdgeInsets.symmetric(vertical: 12)),
                child: const Text('نسيت كلمة المرور؟', style: TextStyle(fontSize: 15)),
              ),
            ),
            const SizedBox(height: 6),
            if (bio)
              Row(
                children: <Widget>[
                  Expanded(flex: 11, child: signInButton),
                  const SizedBox(width: 12),
                  Expanded(flex: 9, child: bioButton),
                ],
              )
            else
              signInButton,
          ] else ...<Widget>[
            bioButton,
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: TextStyle(color: context.palette.expenseText, fontSize: 13.5)),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _forgot,
              style: TextButton.styleFrom(foregroundColor: textSoft),
              child: Text('${tr('لا يعمل')} ${AppLock.deviceAuthName}${tr('؟ استخدم رمز الاسترداد')}'),
            ),
          ],
        ],
      ),
    );

    final Widget header = ClipPath(
      clipper: _WaveClipper(),
      child: Container(
        height: headerHeight + 60,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: <Color>[AppColors.lapisDeep, AppColors.lapis, AppColors.lapisLight],
          ),
        ),
        child: Stack(
          children: <Widget>[
            // لمعة ذهبية خفيفة في الخلفية
            PositionedDirectional(
              end: -60,
              top: -40,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: <Color>[AppColors.gold.withValues(alpha: 0.22), Colors.transparent]),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    const AppLogo(size: 54),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const m.Text('Private',
                            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.5)),
                        m.Text(isEnglish ? 'PERSONAL & BUSINESS' : 'حساباتي',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.gold.withValues(alpha: 0.9), letterSpacing: 2)),
                      ],
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => appLanguage.setEnglish(!isEnglish),
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                      child: m.Text(isEnglish ? 'عربي' : 'English', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Material(
      color: dark ? const Color(0xFF050505) : const Color(0xFFF7F7F8),
      child: Stack(
        children: <Widget>[
          Positioned(top: 0, left: 0, right: 0, child: header),
          // علامة مائية يختارها المستخدم من الإعدادات ← خلفيات الأقسام.
          if (appBackgrounds.of(AppBackgrounds.lockMark).hasImage)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: size.height * 0.36,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (appBackgrounds.of(AppBackgrounds.lockMark).visibility * 0.6).clamp(0.05, 0.6),
                  child: ShaderMask(
                    // تتلاشى الصورة من أعلاها حتى لا تزاحم بطاقة الدخول
                    shaderCallback: (Rect r) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Colors.transparent, Colors.white, Colors.white],
                      stops: <double>[0, 0.35, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: Image(
                      image: ResizeImage(
                        FileImage(io.File(appBackgrounds.of(AppBackgrounds.lockMark).path!)),
                        width: 1400,
                        policy: ResizeImagePolicy.fit,
                      ),
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomCenter,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(18, headerHeight - 70, 18, 24),
                child: Center(
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: card),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool get _hasText => _password.text.isNotEmpty;
}

/// الحافة السفلية المنحنية لرأس شاشة الدخول.
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final double h = size.height;
    return Path()
      ..lineTo(0, h - 70)
      ..quadraticBezierTo(size.width * 0.30, h - 10, size.width * 0.62, h - 34)
      ..quadraticBezierTo(size.width * 0.85, h - 52, size.width, h - 96)
      ..lineTo(size.width, 0)
      ..close();
  }

  @override
  bool shouldReclip(_WaveClipper oldClipper) => false;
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

/// يسأل: هل يُضاف الدخول بالبصمة/Windows Hello بجانب كلمة المرور؟
Future<bool> _askBio(BuildContext context) async {
  final bool? yes = await showDialog<bool>(
    context: context,
    builder: (BuildContext d) => AlertDialog(
      icon: Icon(AppLock.deviceAuthIcon, size: 40),
      title: Text('${tr('الدخول بـ')} ${AppLock.deviceAuthName}'),
      content: Text('${tr('هل تريد إضافة زر')} «${AppLock.deviceAuthName}» ${tr('في شاشة الدخول؟ لن يُطلب إلا عند الضغط عليه، وتبقى كلمة المرور متاحة دائماً.')}'),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('ليس الآن')),
        FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('تفعيل')),
      ],
    ),
  );
  if (yes != true) return false;
  return AppLock.authenticateDevice('تأكيد تفعيل قفل Private');
}

Future<void> enableAppLock(BuildContext context) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final String? password = await askNewPassword(context);
  if (password == null || !context.mounted) return;
  final bool bio = await AppLock.deviceSupported() && context.mounted && await _askBio(context);
  final String code = await appLock.setPassword(password, bio: bio);
  if (!context.mounted) return;
  await showRecoveryCode(context, code);
  messenger.showSnackBar(const SnackBar(
    duration: Duration(seconds: 3),
    persist: false,
    content: Text('تم تفعيل القفل. اضغط Ctrl+L في أي وقت لقفل البرنامج.'),
  ));
}

/// يتحقق من صاحب البرنامج بطريقة القفل الحالية.
Future<bool> _confirmOwner(BuildContext context, String title) => !appLock.hasPassword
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
                  ? '${appLock.hasPassword ? tr('كلمة مرور') : AppLock.deviceAuthName}${appLock.hasPassword && appLock.bioEnabled ? ' + ${AppLock.deviceAuthName}' : ''} · ${tr('يُطلب عند الفتح وبعد 10 دقائق بلا استخدام')}'
                  : 'لا يفتح أحد البرنامج إلا بكلمة المرور',
              trailing: Switch(
                value: on,
                onChanged: (bool v) => v ? enableAppLock(context) : disableAppLock(context),
              ),
              onTap: () => on ? disableAppLock(context) : enableAppLock(context),
            ),
            if (on && appLock.hasPassword)
              FutureBuilder<bool>(
                future: AppLock.deviceSupported(),
                builder: (BuildContext context, AsyncSnapshot<bool> s) => s.data != true
                    ? const SizedBox.shrink()
                    : _SettingsTile(
                        icon: AppLock.deviceAuthIcon,
                        color: AppSwatches.at(14),
                        title: '${tr('الدخول بـ')} ${AppLock.deviceAuthName}',
                        subtitle: 'زر في شاشة الدخول، لا يُطلب إلا عند الضغط عليه',
                        trailing: Switch(
                          value: appLock.bioEnabled,
                          onChanged: (bool v) async {
                            if (v && !await AppLock.authenticateDevice('تأكيد تفعيل قفل Private')) return;
                            await appLock.setBio(v);
                          },
                        ),
                        onTap: () async {
                          final bool v = !appLock.bioEnabled;
                          if (v && !await AppLock.authenticateDevice('تأكيد تفعيل قفل Private')) return;
                          await appLock.setBio(v);
                        },
                      ),
              ),
            if (on) ...<Widget>[
              _SettingsTile(
                icon: Icons.password_rounded,
                color: AppSwatches.at(5),
                title: appLock.hasPassword ? 'تغيير كلمة المرور' : 'تعيين كلمة مرور',
                subtitle: 'ويُصدر رمز استرداد جديد',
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
