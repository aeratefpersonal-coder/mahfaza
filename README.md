# حساباتي (Hesabati)

تطبيق لتسجيل المصروفات والدخل وإدارة حسابات المشاريع، مكتوب بـ Flutter، للآيفون وويندوز (وأندرويد عند الطلب). كان اسمه «محفظتي».

- `main.dart`: كود التطبيق كاملًا.
- `supabase/`: قاعدة البيانات السحابية واختباراتها (انظر `supabase/README.md`).
- `.github/workflows/build.yml`: مع كل تعديل على `main` يرفع نسخة الآيفون إلى **TestFlight**، وينشر نسخة ويندوز في صفحة **Releases** باسم `Hesabati-Setup.exe`. نسخة أندرويد تُبنى عند الطلب.
- `.github/ios/asc.py`: يجهّز توقيع الآيفون عبر App Store Connect API (المعرّف، والشهادة، وملف التوزيع، ومجموعة TestFlight).
- `.github/workflows/app-check.yml`: يتحقق من أن التطبيق يُبنى في كل طلب دمج، قبل أن يصل إلى `main`.

## الآيفون (TestFlight)

### الإعداد مرة واحدة
1. **مفتاح API:** في [App Store Connect](https://appstoreconnect.apple.com) افتح **Users and Access ← Integrations ← App Store Connect API ← Team Keys**، واضغط **+**، واختر الصلاحية **Admin**، ثم نزّل ملف ‎`.p8` (يُنزَّل مرة واحدة فقط). سجّل **Key ID** و**Issuer ID** الظاهرين في الصفحة.
2. **الأسرار:** في المستودع على GitHub افتح **Settings ← Secrets and variables ← Actions ← New repository secret** وأضف:
   - `ASC_KEY_ID`: قيمة Key ID.
   - `ASC_ISSUER_ID`: قيمة Issuer ID.
   - `ASC_KEY_P8`: محتوى ملف ‎`.p8` كاملاً، بما فيه سطرا `BEGIN PRIVATE KEY` و`END PRIVATE KEY`.
3. **معرّف التطبيق:** في [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) اضغط **+** ثم **App IDs** ثم **App**، واكتب الوصف `Hesabati` والمعرّف `com.mahfazti.mahfazti`. (إن لم تفعل، يسجّله أول تشغيل تلقائياً.)
4. **سجل التطبيق:** في App Store Connect افتح **Apps ← + ← New App**: المنصة iOS، والاسم «حساباتي»، واللغة الأساسية العربية، والمعرّف `com.mahfazti.mahfazti`، وSKU مثل `hesabati`.

بعدها يتولى البناء الباقي: شهادة التوزيع وملف التوزيع يُنشآن ويُجدَّدان تلقائياً، والشهادة تُحفظ في مسودة الإصدار **«مفتاح توقيع آيفون»** مشفّرة بكلمة مشتقة من مفتاح الـ API، وتُنشأ مجموعة اختبار داخلية ويُضاف إليها صاحب الحساب.

### التثبيت
1. نزّل تطبيق **TestFlight** من App Store، وادخل بحساب Apple نفسه.
2. يظهر «حساباتي» بعد أول بناء ناجح ومعالجة Apple له، فاضغط **Install**.
3. كل تحديث لاحق يصل إلى TestFlight تلقائياً.

## ويندوز
1. من صفحة **Releases** افتح أحدث إصدار وحمّل `Hesabati-Setup.exe`.
2. شغّل الملف. إذا ظهرت رسالة **Windows protected your PC** فاضغط **More info** ثم **Run anyway** (تظهر لأن البرنامج غير موقَّع بشهادة مدفوعة).
3. يُثبَّت البرنامج لحسابك دون صلاحيات مدير، ويظهر في قائمة ابدأ باسم «حساباتي».
4. التحديثات تُثبَّت فوق النسخة السابقة، والبيانات محفوظة في `%APPDATA%\Hesabati` فلا يمسّها التحديث.

## أندرويد (عند الطلب)
**Actions ← Build Hesabati ← Run workflow** ثم اختر `android`، وبعدها حمّل `Hesabati.apk` من صفحة **Releases** وثبّته فوق النسخة القديمة مع الاحتفاظ بالبيانات.

## ملاحظات
- المسودتان **«مفتاح توقيع أندرويد»** و**«مفتاح توقيع آيفون»** في صفحة Releases تحفظان مفاتيح التوقيع؛ لا تحذفهما ولا تنشرهما.
- الإصدارات تُنشر من `main` وحده؛ تشغيل البناء على فرع آخر يختبر البناء فقط وتبقى ملفاته في **Artifacts**.
- دقائق البناء على macOS تُحسب بعشرة أضعاف من رصيد GitHub الشهري، لذلك يُبنى الآيفون فقط حين يتغير التطبيق.
