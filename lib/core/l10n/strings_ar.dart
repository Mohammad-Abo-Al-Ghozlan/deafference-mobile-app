import 'strings.dart';

class StringsAr extends AppStrings {
  const StringsAr();

  static const List<String> _months = <String>['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];

  @override
  bool get isArabic => true;

  @override
  String get tabCounter => 'الاستقبال';
  @override
  String get tabPhrasebook => 'العبارات';
  @override
  String get tabSignToMe => 'قراءة الإشارة';
  @override
  String get tabSettings => 'الإعدادات';
  @override
  String get close => 'إغلاق';

  @override
  String get playerStarting => 'جارٍ تجهيز الشخصية الافتراضية…';
  @override
  String get playerRestarting => 'جارٍ إعادة تشغيل الشخصية الافتراضية…';
  @override
  String get playerFailed => 'توقفت الشخصية الافتراضية عن العمل.';
  @override
  String get playerRetry => 'حاول مرة أخرى';
  @override
  String get captionsOnlyDevice => 'لا يستطيع هذا الجهاز عرض الشخصية الافتراضية. ستظهر العبارات نصًا.';
  @override
  String get stageLabel => 'شخصية افتراضية تؤدي لغة الإشارة';
  @override
  String signProgress(int index, int total) => 'الإشارة $index من $total';
  @override
  String get replay => 'إعادة';
  @override
  String get stop => 'إيقاف';
  @override
  String get showToVisitor => 'اعرض للزائر';
  @override
  String get prototypeBadge => 'نموذج أولي، لم يراجعه أشخاص صم';
  @override
  String get prototypeNote =>
      'هذه الإشارات مأخوذة من مجموعة بيانات بحثية، ولم يراجعها أشخاص صم بعد، لذا قد تكون خاطئة أو غير طبيعية.';

  @override
  String unplayable(String code, double? coverage) {
    switch (code) {
      case 'coverage':
        final share = ((coverage ?? 0) * 100).round();
        return 'صُممت هذه الإشارة لشخصية افتراضية مختلفة (تتطابق $share% من مفاصلها)، لذا تُعرض نصًا.';
      case 'clip_format':
        return 'نوع ملف هذه الإشارة غير مدعوم بعد، لذا تُعرض نصًا.';
      case 'no_clips':
        return 'لا تتوفر إشارات لهذه العبارة بعد، لذا تُعرض نصًا.';
      case 'webgl':
        return captionsOnlyDevice;
      default:
        return 'ملف هذه الإشارة مفقود أو تالف، لذا تُعرض نصًا.';
    }
  }

  @override
  String get counterHint =>
      'تحدّث أو اكتب عبارة. يعرض Deafference بلغة الإشارة العبارات الموجودة في مكتبته، ولا يترجم الكلام الحر.';
  @override
  String get inputLanguageLabel => 'لغة التحدث';
  @override
  String get englishWordsOnly => 'كلمات إنجليزية فقط (نموذج أولي)';
  @override
  String get tapToSpeak => 'اضغط للتحدث';
  @override
  String get listeningTapToStop => 'جارٍ الاستماع. اضغط للإيقاف';
  @override
  String get preparingMic => 'جارٍ تشغيل الميكروفون…';
  @override
  String get typePhrase => 'اكتب عبارة';
  @override
  String get signIt => 'اعرض بالإشارة';
  @override
  String get typeInstead => 'اكتب بدلًا من ذلك';
  @override
  String libraryRelease(int version, int phrases) => 'المكتبة الإصدار $version، عدد العبارات: $phrases';
  @override
  String libraryPrototype(int words) => 'مكتبة النموذج الأولي، عدد الكلمات الإنجليزية: $words';
  @override
  String get matchStrong => 'تطابق قوي';
  @override
  String get matchOk => 'تطابق';
  @override
  String get matchUnsure => 'غير مؤكد';
  @override
  String get matchNone => 'لا يوجد تطابق';
  @override
  String get didYouMean => 'هل تقصد…';
  @override
  String get noneOfThese => 'لا شيء مما سبق';
  @override
  String get noMatchTitle => 'لا توجد عبارة مطابقة في المكتبة';
  @override
  String get noMatchBody => 'جرّب قائمة العبارات، أو قلها بطريقة أخرى.';
  @override
  String get openPhrasebook => 'افتح العبارات';
  @override
  String get prototypeArabicRejected =>
      'النموذج الأولي يعرف كلمات إنجليزية فقط. تعمل العربية بعد تثبيت مكتبة مراجَعة.';
  @override
  String notInPrototype(List<String> words) => 'غير موجودة في النموذج الأولي: ${words.join('، ')}';
  @override
  String get prototypeNoWords => 'لا توجد أي من هذه الكلمات في النموذج الأولي.';
  @override
  String get emergency => 'طوارئ';

  @override
  String sector(String sector) {
    switch (sector) {
      case 'healthcare':
        return 'الرعاية الصحية';
      case 'pharmacy':
        return 'الصيدلية';
      case 'government':
        return 'الخدمات الحكومية';
      case 'transport':
        return 'النقل';
      case 'banking':
        return 'الخدمات المصرفية';
      case 'general':
        return 'عام';
      default:
        return sector;
    }
  }

  @override
  String get micPermission => 'الوصول إلى الميكروفون أو التعرّف على الكلام متوقف.';
  @override
  String get micOffline => 'التعرّف على الكلام دون اتصال غير متاح لهذه اللغة على هذا الجهاز. اكتب بدلًا من ذلك.';
  @override
  String get micNoSpeech => 'لم يُلتقط الكلام. حاول مرة أخرى.';
  @override
  String get micFailed => 'توقف التعرّف على الكلام. حاول مرة أخرى أو اكتب.';
  @override
  String get openSettings => 'افتح الإعدادات';

  @override
  String get searchPhrases => 'ابحث في العبارات';
  @override
  String get searchWords => 'ابحث في الكلمات';
  @override
  String get noResults => 'لا توجد نتائج مطابقة لبحثك.';
  @override
  String get captionsOnlyTag => 'نص فقط';
  @override
  String get prototypeWordsTitle => 'كلمات النموذج الأولي';
  @override
  String get playingTag => 'قيد العرض';

  @override
  String get cameraIntro => 'اطلب من الزائر أن يواجه الكاميرا ويؤدي إشارة كلمة واحدة في كل مرة.';
  @override
  String get cameraPrivacy => 'يبقى الفيديو على هذا الجهاز ولا يُحفظ أبدًا.';
  @override
  String get startCamera => 'تشغيل الكاميرا';
  @override
  String get stopCamera => 'إيقاف الكاميرا';
  @override
  String get pauseCamera => 'إيقاف مؤقت';
  @override
  String get resumeCamera => 'استئناف';

  @override
  String cameraState(String state) {
    switch (state) {
      case 'starting':
        return 'جارٍ تشغيل الكاميرا…';
      case 'ready':
        return 'جاهز. أدِّ إشارة كلمة.';
      case 'signing':
        return 'تُرى إشارة الآن…';
      case 'reading':
        return 'جارٍ قراءة الإشارة…';
      case 'paused':
        return 'متوقف مؤقتًا';
      default:
        return 'الكاميرا متوقفة';
    }
  }

  @override
  String cameraError(String? code) {
    switch (code) {
      case 'camera_denied':
        return 'الوصول إلى الكاميرا متوقف. اسمح به من الإعدادات لقراءة الإشارات.';
      case 'camera_missing':
        return 'لم يتم العثور على كاميرا.';
      case 'camera_busy':
        return 'تطبيق آخر يستخدم الكاميرا.';
      case 'camera_unsupported':
        return 'لا يمكن استخدام الكاميرا على هذا الجهاز هنا.';
      case 'model_missing':
      case 'model_failed':
        return 'تعذّر تحميل قارئ الإشارات.';
      case 'tracking_failed':
        return 'توقف تتبّع اليدين. شغّل الكاميرا مرة أخرى.';
      case 'too_slow':
        return 'هذا الجهاز أبطأ من أن يقرأ الإشارات بدقة.';
      default:
        return 'تعذّر تشغيل الكاميرا.';
    }
  }

  @override
  String coachTip(String tip) {
    switch (tip) {
      case 'dark':
        return 'نحتاج إلى إضاءة أكثر';
      case 'no-person':
        return 'ادخل إلى الصورة';
      case 'shoulders':
        return 'أظهر الكتفين';
      case 'too-close':
        return 'ابتعد قليلًا';
      case 'too-far':
        return 'اقترب قليلًا';
      case 'off-center':
        return 'تحرّك إلى المنتصف';
      default:
        return '';
    }
  }

  @override
  String get handsVisible => 'اليدان ظاهرتان';
  @override
  String get handsNotVisible => 'لا تظهر اليدان';

  @override
  String modelAccuracy(int labels, double? top1, double? top5) {
    if (top1 == null || top5 == null) return 'يقرأ $labels إشارة من لغة الإشارة الأمريكية.';
    return 'يقرأ $labels إشارة من لغة الإشارة الأمريكية. نتيجة الاختبار: ${percent(top1)} صحيحة من التخمين الأول، و${percent(top5)} ضمن أول خمسة.';
  }

  @override
  String get modelLoading => 'جارٍ تحميل قارئ الإشارات…';
  @override
  String get signingHand => 'يد الإشارة';
  @override
  String get handAuto => 'تلقائي';
  @override
  String get handRight => 'اليمنى';
  @override
  String get handLeft => 'اليسرى';
  @override
  String resultAdded(String label) => 'أُضيفت: $label';
  @override
  String get resultChoose => 'أي إشارة كانت؟';
  @override
  String get resultRetry => 'تعذّرت قراءة هذه الإشارة. حاول مرة أخرى.';

  @override
  String? recognitionReason(String? reason) {
    if (reason == null) return null;
    if (reason.contains('no_hands')) return 'لم تظهر اليدان.';
    if (reason.contains('no_shoulders')) return 'لم يظهر الكتفان في الصورة.';
    if (reason.contains('too_short')) return 'كانت الإشارة قصيرة جدًا.';
    return null;
  }

  @override
  String get dismiss => 'تجاهل';
  @override
  String get sentenceTitle => 'قال الزائر';
  @override
  String get sentenceEmpty => 'تظهر الكلمات المقروءة هنا.';
  @override
  String get speakAloud => 'انطقها بصوت';
  @override
  String get deleteLast => 'احذف الأخيرة';
  @override
  String get clearSentence => 'امسح';
  @override
  String deleteWord(String label) => 'احذف $label';
  @override
  String get wordsInEnglish => 'تظهر الكلمات باللغة الإنجليزية.';
  @override
  String get ttsUnavailable => 'النطق غير متاح على هذا الجهاز.';

  @override
  String get visitorExitHint => 'للموظف: اضغط مطولًا في أي مكان للإغلاق';

  @override
  String get settingsLanguage => 'لغة التطبيق';
  @override
  String get settingsSpeed => 'سرعة الإشارة';
  @override
  String get speedNormal => 'عادية';
  @override
  String get speedSlow => 'بطيئة';
  @override
  String get settingsReduceMotion => 'تقليل الحركة';
  @override
  String get settingsReduceMotionSub => 'إيقاف حركات الواجهة. يُطبَّق إعداد جهازك أيضًا.';
  @override
  String get settingsLibrary => 'مكتبة العبارات';
  @override
  String get autoUpdates => 'البحث عن عبارات جديدة يوميًا';
  @override
  String get autoUpdatesSub => 'ينزّل العبارات المراجَعة، ولا يرسل أي شيء عنك.';
  @override
  String get checkNow => 'ابحث الآن';
  @override
  String get updatesNotConfigured => 'التحديثات غير مفعّلة في هذا الإصدار. يستخدم التطبيق العبارات المتوفرة لديه.';

  @override
  String lastChecked(DateTime? at) => at == null ? 'لم يتم البحث بعد' : 'آخر بحث: ${formatDateTime(at)}';

  @override
  String get syncChecking => 'جارٍ البحث عن عبارات جديدة…';
  @override
  String get syncUpToDate => 'المكتبة محدّثة';
  @override
  String syncInstalled(int version) => 'تم تثبيت المكتبة الإصدار $version';
  @override
  String syncOffline(int? version) => version == null
      ? 'لا يوجد اتصال. يتم استخدام مكتبة النموذج الأولي.'
      : 'يتم استخدام المكتبة الإصدار $version (دون اتصال)';
  @override
  String get syncNotPublished => 'لم تُنشر مكتبة مراجَعة بعد.';
  @override
  String get syncNeedsAppUpdate => 'حدّث التطبيق للحصول على أحدث العبارات.';
  @override
  String get syncStorageFull => 'لا توجد مساحة تخزين كافية للتحديث.';
  @override
  String get syncDamaged => 'وصل التحديث تالفًا، لذا لم يُثبَّت.';
  @override
  String get syncFailed => 'تعذّر البحث عن عبارات جديدة.';
  @override
  String get settingsPrivacy => 'الخصوصية';
  @override
  String get privacyBody =>
      'لا يغادر هذا الجهاز أي شيء عنك أو عن زوارك. لا يوجد حساب ولا تحليلات. '
      'يتم التعرّف على الكلام على الجهاز نفسه، ولا يُحفظ فيديو الكاميرا ولا يُرسل أبدًا.';
  @override
  String get settingsAbout => 'حول التطبيق';
  @override
  String get versionLabel => 'الإصدار';
  @override
  String get licences => 'التراخيص';
  @override
  String get diagnostics => 'التشخيص';

  @override
  String get diagnosticsIntro =>
      'لأغراض الدعم. يبقى هذا التقرير على الجهاز حتى تنسخه، ولا يحتوي أبدًا على ما قيل أو كُتب أو أُشير به.';
  @override
  String get copyReport => 'انسخ التقرير';
  @override
  String get copied => 'تم النسخ';
  @override
  String get clearLog => 'امسح الأخطاء';
  @override
  String get noErrors => 'لم تُسجَّل أي أخطاء.';
  @override
  String get recentErrors => 'الأخطاء الأخيرة';
  @override
  String get systemFacts => 'النظام';

  @override
  String formatDateTime(DateTime at) {
    final local = at.toLocal();
    final time = '${AppStrings.twoDigits(local.hour)}:${AppStrings.twoDigits(local.minute)}';
    return '${local.day} ${_months[local.month - 1]}، $time';
  }
}
