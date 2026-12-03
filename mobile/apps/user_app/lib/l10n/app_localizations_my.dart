// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Burmese (`my`).
class L10nMy extends L10n {
  L10nMy([String locale = 'my']) : super(locale);

  @override
  String get appTitle => 'Event 360';

  @override
  String get home => 'ပင်မ';

  @override
  String get explore => 'ရှာဖွေ';

  @override
  String get myTickets => 'လက်မှတ်များ';

  @override
  String get profile => 'ပရိုဖိုင်';

  @override
  String get tabDiscover => 'စူးစမ်းရန်';

  @override
  String get tabTickets => 'လက်မှတ်များ';

  @override
  String get tabAccount => 'အကောင့်';

  @override
  String get findThingsToDo => 'လုပ်စရာများ ရှာဖွေပါ';

  @override
  String inCity(String city) {
    return '$city တွင်';
  }

  @override
  String get inMyanmar => 'မြန်မာနိုင်ငံတွင်';

  @override
  String get popular => 'ရေပန်းစား';

  @override
  String get filters => 'စစ်ထုတ်ရန်';

  @override
  String get reservedSeating => 'ထိုင်ခုံ ကြိုတင်ရွေးချယ်ရောင်းချမှု';

  @override
  String get switchLanguage => 'ဘာသာစကား ပြောင်းရန်';

  @override
  String get searchHint => 'ပွဲများ ရှာဖွေရန်';

  @override
  String get allCategories => 'အားလုံး';

  @override
  String get upcoming => 'လာမည့်ပွဲများ';

  @override
  String get freeEvents => 'အခမဲ့ပွဲများ';

  @override
  String get seeAll => 'အားလုံးကြည့်ရန်';

  @override
  String get noEvents => 'ပွဲ မတွေ့ပါ။';

  @override
  String get loadError => 'ဖွင့်၍မရပါ။ အင်တာနက်ကို စစ်ဆေးပါ။';

  @override
  String get retry => 'ထပ်ကြိုးစားမည်';

  @override
  String get free => 'အခမဲ့';

  @override
  String get freeTicketsAvailable => 'အခမဲ့လက်မှတ် ရနိုင်သည်';

  @override
  String get soldOut => 'ကုန်သွားပါပြီ';

  @override
  String fromPrice(String price) {
    return '$price မှစ၍';
  }

  @override
  String mmk(String amount) {
    return '$amount ကျပ်';
  }

  @override
  String get register => 'စာရင်းသွင်းမည်';

  @override
  String get registerFree => 'အခမဲ့ စာရင်းသွင်းမည်';

  @override
  String get quantity => 'လက်မှတ်';

  @override
  String perPersonLimit(int n) {
    return 'တစ်ဦးလျှင် $n စောင်အထိ';
  }

  @override
  String remaining(String n) {
    return '$n စောင် ကျန်';
  }

  @override
  String remainingTables(int count, String n) {
    return 'စားပွဲ $n လုံး ကျန်';
  }

  @override
  String tableLimitOrder(String n) {
    return 'ဤပွဲအတွက် စားပွဲ $n လုံးအထိ ဝယ်နိုင်ပါသည်';
  }

  @override
  String get waitlistNoTables => 'စားပွဲများအတွက် စောင့်ဆိုင်းစာရင်း မရှိပါ';

  @override
  String get tickets => 'လက်မှတ်များ';

  @override
  String get about => 'အကြောင်း';

  @override
  String get organizer => 'စီစဉ်သူ';

  @override
  String get verified => 'အတည်ပြုထားသော စီစဉ်သူ';

  @override
  String get venue => 'နေရာ';

  @override
  String get formatOnline => 'အွန်လိုင်း';

  @override
  String get formatInPerson => 'တိုက်ရိုက်တက်ရောက်';

  @override
  String get formatHybrid => 'တိုက်ရိုက် + အွန်လိုင်း';

  @override
  String get paidSoon => 'ငွေပေးလက်မှတ်များကို မကြာမီ ဝယ်ယူနိုင်ပါမည်။';

  @override
  String get signIn => 'ဝင်ရန်';

  @override
  String get signInToRegister => 'စာရင်းသွင်းရန် ဖုန်းနံပါတ်ဖြင့် ဝင်ပါ။';

  @override
  String get phoneNumber => 'ဖုန်းနံပါတ်';

  @override
  String get phoneHint => '09xxxxxxxxx';

  @override
  String get sendCode => 'ကုဒ်ပို့မည်';

  @override
  String codeSentTo(String phone) {
    return '$phone သို့ ပို့ထားသော ဂဏန်း ၆ လုံး ကုဒ်ကို ထည့်ပါ';
  }

  @override
  String get code => 'ကုဒ်';

  @override
  String get verify => 'အတည်ပြုမည်';

  @override
  String get changeNumber => 'နံပါတ်ပြောင်းမည်';

  @override
  String devCode(String code) {
    return 'စမ်းသပ်ကုဒ်: $code';
  }

  @override
  String get invalidPhone => 'မှန်ကန်သော မိုဘိုင်းနံပါတ် ထည့်ပါ (09…)';

  @override
  String get invalidCode => 'ဂဏန်း ၆ လုံး ကုဒ်ကို ထည့်ပါ';

  @override
  String get tooManyCodes =>
      'ကုဒ်တောင်းဆိုမှု များလွန်းပါသည်။ မိနစ်အနည်းငယ် စောင့်ပါ။';

  @override
  String get signOut => 'ထွက်မည်';

  @override
  String get language => 'ဘာသာစကား';

  @override
  String signedInAs(String phone) {
    return '$phone ဖြင့် ဝင်ထားသည်';
  }

  @override
  String get notSignedIn => 'မဝင်ရသေးပါ။';

  @override
  String get registered => 'စာရင်းသွင်းပြီးပါပြီ! 🎉';

  @override
  String get viewTickets => 'လက်မှတ်များ ကြည့်မည်';

  @override
  String get showAtEntrance => 'ဝင်ပေါက်တွင် ဤ QR ကုဒ်ကို ပြပါ';

  @override
  String get offlineReady => 'အင်တာနက်မရှိလည်း ကြည့်နိုင်သည်';

  @override
  String get noTickets => 'လက်မှတ် မရှိသေးပါ။ ပွဲတစ်ခု ရှာဖွေလိုက်ပါ!';

  @override
  String get past => 'ပြီးခဲ့သော';

  @override
  String get upcomingTickets => 'လာမည့်';

  @override
  String get ticketCancelled => 'ဤလက်မှတ် အသုံးမပြုနိုင်တော့ပါ';

  @override
  String get share => 'မျှဝေမည်';

  @override
  String get freeOnly => 'အခမဲ့သာ';

  @override
  String get city => 'မြို့';

  @override
  String get anyCity => 'မြို့အားလုံး';

  @override
  String get clearFilters => 'ရှင်းမည်';

  @override
  String get eventCancelled => 'ဤပွဲကို ဖျက်သိမ်းလိုက်ပါပြီ';

  @override
  String get eventEnded => 'ဤပွဲ ပြီးဆုံးသွားပါပြီ';

  @override
  String get chooseLanguage => 'ဘာသာစကား ရွေးချယ်ပါ';

  @override
  String get continueLabel => 'ဆက်လက်မည်';

  @override
  String get addToCalendar => 'ပြက္ခဒိန်တွင် ထည့်မည်';

  @override
  String get openInMaps => 'မြေပုံတွင် ဖွင့်မည်';

  @override
  String get schedule => 'အစီအစဉ်';

  @override
  String get lineup => 'တင်ဆက်သူများ';

  @override
  String get gallery => 'ဓာတ်ပုံများ';

  @override
  String get practicalInfo => 'အသုံးဝင်သော အချက်အလက်';

  @override
  String ageLimit(int n) {
    return 'အသက် $n နှစ်နှင့်အထက်';
  }

  @override
  String get dressCode => 'ဝတ်စားဆင်ယင်မှု';

  @override
  String get languages => 'ဘာသာစကား';

  @override
  String get parking => 'ကားရပ်နားရန်';

  @override
  String get accessibility => 'အဆင်ပြေမှု';

  @override
  String get whatToBring => 'ယူဆောင်လာရန်';

  @override
  String get faq => 'မေးလေ့ရှိသော မေးခွန်းများ';

  @override
  String get terms => 'စည်းကမ်းချက်များ';

  @override
  String get refundPolicy => 'ငွေပြန်အမ်းမူဝါဒ';

  @override
  String get directions => 'သွားရောက်ပုံ';

  @override
  String get viewOrganizer => 'စီစဉ်သူကို ကြည့်မည်';

  @override
  String get organizerEvents => 'လာမည့်ပွဲများ';

  @override
  String get website => 'ဝက်ဘ်ဆိုက်';

  @override
  String get facebook => 'Facebook';

  @override
  String get contact => 'ဆက်သွယ်ရန်';

  @override
  String get noUpcomingEvents => 'လောလောဆယ် လာမည့်ပွဲ မရှိသေးပါ။';

  @override
  String get watch => 'ကြည့်ရှုရန်';

  @override
  String get liveNow => 'တိုက်ရိုက်';

  @override
  String get watchLive => 'တိုက်ရိုက် ကြည့်ရန်';

  @override
  String get recordingsTitle => 'မှတ်တမ်းများ';

  @override
  String startsAtTime(String time) {
    return '$time တွင် စမည်';
  }

  @override
  String availableUntil(String date) {
    return '$date အထိ ကြည့်နိုင်';
  }

  @override
  String get needTicketToWatch => 'ကြည့်ရှုရန် ဤပွဲအတွက် စာရင်းသွင်းပါ။';

  @override
  String get notLiveNow => 'ယခု တိုက်ရိုက်ထုတ်လွှင့်မနေပါ။';

  @override
  String get otherDevice =>
      'အခြားစက်တွင် ကြည့်ရှုနေသဖြင့် ဤနေရာတွင် ရပ်လိုက်ပါသည်။';

  @override
  String get videoError =>
      'ဗီဒီယို ဖွင့်၍ မရပါ။ အင်တာနက် စစ်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get liveEnded =>
      'တိုက်ရိုက်ထုတ်လွှင့်မှု ပြီးဆုံးပါပြီ။ မှတ်တမ်း မကြာမီ ရနိုင်ပါသည်။';

  @override
  String get getTickets => 'လက်မှတ်ယူမည်';

  @override
  String get checkout => 'ငွေပေးချေရန်';

  @override
  String get total => 'စုစုပေါင်း';

  @override
  String get payWith => 'ငွေပေးနည်း';

  @override
  String payNow(String amount) {
    return '$amount ပေးချေမည်';
  }

  @override
  String holdExpiresIn(String time) {
    return 'လက်မှတ်များကို $time ထိန်းထားပါသည်';
  }

  @override
  String get waitingForPayment => 'ငွေပေးချေမှုကို စောင့်နေပါသည်…';

  @override
  String get waitingHint =>
      'ပိုက်ဆံအိတ် App တွင် ငွေပေးချေပြီး ဤနေရာသို့ ပြန်လာပါ။ ဤစာမျက်နှာ အလိုအလျောက် ပြောင်းပါမည်။';

  @override
  String get openWalletAgain => 'ငွေပေးစာမျက်နှာ ပြန်ဖွင့်မည်';

  @override
  String get scanToPay => 'ပိုက်ဆံအိတ် App ဖြင့် ဤ QR ကို စကင်ဖတ်ပါ';

  @override
  String get paymentReceived =>
      'ငွေလက်ခံရရှိပါပြီ။ လက်မှတ်များ အသင့်ဖြစ်ပါပြီ။';

  @override
  String get holdExpired =>
      'ငွေမရောက်မီ ထိန်းထားချိန် ကုန်သွားပါပြီ။ ငွေပေးပြီးပါက မကြာမီ လက်မှတ်ရရှိမည် သို့မဟုတ် ငွေပြန်အမ်းပါမည်။';

  @override
  String get startAgain => 'ပြန်စမည်';

  @override
  String get cancelOrder => 'အော်ဒါ ပယ်ဖျက်မည်';

  @override
  String get orderCancelled => 'အော်ဒါ ပယ်ဖျက်ပြီးပါပြီ။';

  @override
  String get paymentNotAvailable => 'လောလောဆယ် ငွေပေးနည်း မရှိပါ။';

  @override
  String get continuePayment => 'ငွေဆက်ပေးမည်';

  @override
  String get pendingPayments => 'ငွေပေးရန် ကျန်';

  @override
  String get ticketRefunded => 'ဤလက်မှတ်ကို ငွေပြန်အမ်းပြီးပါပြီ။';

  @override
  String get choosePayment => 'ငွေပေးနည်း ရွေးပါ';

  @override
  String orderSummary(String qty, String name) {
    return '$qty × $name';
  }

  @override
  String get notifications => 'အသိပေးချက်များ';

  @override
  String get markAllRead => 'အားလုံး ဖတ်ပြီး';

  @override
  String get noNotifications =>
      'အသိပေးချက် မရှိသေးပါ။ လက်မှတ်အခြေအနေ၊ သတိပေးချက်နှင့် စီစဉ်သူ ကြေညာချက်များ ဤနေရာတွင် ပေါ်ပါမည်။';

  @override
  String get promoCode => 'ပရိုမိုကုဒ်';

  @override
  String get apply => 'သုံးမည်';

  @override
  String get addPromoCode => 'ပရိုမိုကုဒ် ထည့်ရန်';

  @override
  String get removePromo => 'ဖယ်ရှားမည်';

  @override
  String get promoInvalid => 'ဤကုဒ် မမှန်ကန်ပါ';

  @override
  String get promoUsedUp => 'ဤကုဒ်ကို အသုံးပြုမှု ပြည့်သွားပါပြီ';

  @override
  String get promoExpired => 'ဤကုဒ် သက်တမ်းကုန်သွားပါပြီ';

  @override
  String get promoNotStarted => 'ဤကုဒ်ကို မစတင်သေးပါ';

  @override
  String get promoNotApplicable => 'ဤကုဒ်သည် ဤလက်မှတ်များနှင့် မသက်ဆိုင်ပါ';

  @override
  String priceRisesTo(String price, String date) {
    return '$date တွင် ဈေးနှုန်း $price သို့ တက်မည်';
  }

  @override
  String groupDiscountLine(String amount) {
    return 'အုပ်စုလျှော့စျေး −$amount';
  }

  @override
  String groupDiscountHint(int n, String percent) {
    return 'လက်မှတ် $n စောင်နှင့်အထက် ဝယ်လျှင် $percent% ချွေတာနိုင်သည်';
  }

  @override
  String get promoLostToGroup =>
      'သင့်ကုဒ်ကို မသုံးပါ — အုပ်စုလျှော့စျေးက ပိုများသည်';

  @override
  String get promoChecking => 'သင့်ကုဒ်ကို စစ်ဆေးနေသည်…';

  @override
  String promoApplied(String amount) {
    return 'ကုဒ်သုံးပြီး — $amount လျှော့';
  }

  @override
  String get discount => 'လျှော့စျေး';

  @override
  String get transferTicket => 'တစ်ယောက်ယောက်ထံ ပို့မည်';

  @override
  String get transferHint =>
      'ဤလက်မှတ်ကို အသုံးပြုမည့်သူ၏ မြန်မာဖုန်းနံပါတ်ကို ထည့်ပါ။ သင်၏ QR အသုံးမပြုနိုင်တော့ဘဲ ၎င်းတို့သည် ထိုနံပါတ်ဖြင့် ဝင်ပြီးနောက် App ထဲတွင် လက်မှတ်ကို တွေ့ပါမည်။';

  @override
  String get send => 'ပို့မည်';

  @override
  String get cancel => 'မလုပ်တော့ပါ';

  @override
  String get eventGuide => 'ပွဲလမ်းညွှန်';

  @override
  String get happeningToday => 'ယနေ့ ကျင်းပမည့်ပွဲ';

  @override
  String get openGuide => 'လမ်းညွှန်ကို ဖွင့်ကြည့်ပါ';

  @override
  String todayMore(int count, String n) {
    return 'နောက်ထပ် $n ပွဲ';
  }

  @override
  String get checkedIn => 'ဝင်ပြီးပါပြီ';

  @override
  String checkedInAt(String time) {
    return '$time တွင် ဝင်ပြီးပါပြီ';
  }

  @override
  String get ticketUsed => 'ဤလက်မှတ်ဖြင့် ဝင်ပြီးဖြစ်ပါသည်';

  @override
  String get ticketStatusCancelled => 'ပယ်ဖျက်ပြီး';

  @override
  String get ticketStatusRefunded => 'ငွေပြန်အမ်းပြီး';

  @override
  String transferDone(String phone) {
    return 'လက်မှတ်ကို $phone ထံ ပို့ပြီးပါပြီ';
  }

  @override
  String get chooseSeats => 'ထိုင်ခုံ ရွေးမည်';

  @override
  String get seatPickerTitle => 'ထိုင်ခုံ ရွေးပါ';

  @override
  String get standingTickets => 'ရပ်ကြည့် လက်မှတ်များ';

  @override
  String get chooseTicketKind => 'လက်မှတ် အမျိုးအစား ရွေးပါ';

  @override
  String get tapSeatHint => 'ရွေးလိုသော ခုံကို ထိပါ';

  @override
  String get zoomToPick =>
      'ထိုင်ခုံရွေးရန် ချဲ့ကြည့်ပါ သို့မဟုတ် ပိုင်းကို ထိပါ';

  @override
  String get bestAvailable => 'အကောင်းဆုံး ခုံများ';

  @override
  String get bestAvailableHint =>
      'လက်ကျန်ထဲမှ အတူတကွ အကောင်းဆုံး ခုံများကို ရွေးပေးပါမည်။';

  @override
  String get findSeats => 'ခုံရှာမည်';

  @override
  String get ticketTypeLabel => 'လက်မှတ်အမျိုးအစား';

  @override
  String seatLimit(int n) {
    return 'ခုံ $n ခုအထိ ရွေးနိုင်ပါသည်';
  }

  @override
  String seatsJustTaken(String seats) {
    return 'ယခုပင် ယူသွားပြီ - $seats။ သင့်ရွေးချယ်မှုမှ ဖယ်ထားပါသည်။ ဆက်သွားရန် အခြားခုံများ ရွေးပါ။';
  }

  @override
  String get seatNotAvailable => 'ဤခုံ မရနိုင်ပါ';

  @override
  String seatsChosen(int n) {
    return 'ခုံ $n ခု';
  }

  @override
  String moreSeats(int n) {
    return 'နောက်ထပ် $n ခု';
  }

  @override
  String get legendYours => 'သင်ရွေးထား';

  @override
  String get legendTaken => 'ယူပြီး';

  @override
  String get legendWheelchair => 'ဘီးတပ်ကုလားထိုင် နေရာ';

  @override
  String get legendRestricted => 'မြင်ကွင်းကန့်သတ်';

  @override
  String get complimentary => 'အခမဲ့';

  @override
  String complimentaryLabel(String label) {
    return 'အခမဲ့ · $label';
  }

  @override
  String get cancelTicket => 'လက်မှတ် ပယ်ဖျက်မည်';

  @override
  String get cancelTicketTitle => 'ဤလက်မှတ်ကို ပယ်ဖျက်မလား။';

  @override
  String get cancelTicketBody =>
      'သင့်ခုံကို ပြန်လည်ရောင်းချပါမည်။ ပြန်လည်ပြင်၍ မရပါ။';

  @override
  String get keepTicket => 'ဆက်ထားမည်';

  @override
  String get ticketCancelledDone => 'လက်မှတ်ကို ပယ်ဖျက်ပြီးပါပြီ';

  @override
  String get joinWaitlist => 'စောင့်ဆိုင်းစာရင်း ဝင်ရန်';

  @override
  String get waitlistSheetTitle => 'စောင့်ဆိုင်းစာရင်းသို့ ဝင်မည်';

  @override
  String get waitlistHint =>
      'လက်မှတ်များ ပြန်ရလာလျှင် အသိပေးပါမည်။ ဝယ်ယူရန် 30 မိနစ် ရပါမည်။';

  @override
  String get waitlistJoinAction => 'တန်းစီစာရင်း ဝင်မည်';

  @override
  String waitlistPosition(int n) {
    return 'သင်သည် တန်းစီစာရင်း အမှတ် $n ဖြစ်သည်';
  }

  @override
  String get leaveWaitlist => 'ထွက်မည်';

  @override
  String get waitlistLeft => 'စောင့်ဆိုင်းစာရင်းမှ ထွက်လိုက်ပါပြီ';

  @override
  String get waitlistOfferedInline => 'သင့်အတွက် လက်မှတ်များ ထိန်းထားသည်';

  @override
  String get buyNow => 'ယခု ဝယ်မည်';

  @override
  String offerBanner(String time) {
    return 'သင့်အတွက် လက်မှတ်များ စောင့်နေသည် — $time ကျန်သည်';
  }

  @override
  String get offerSheetTitle => 'သင့်အတွက် ထိန်းထားသော လက်မှတ်များ';

  @override
  String offerSheetHint(int n, String time) {
    return 'ယခု $n စောင်အထိ ဝယ်နိုင်သည် · $time ကျန်သည်';
  }

  @override
  String get offerEnded => 'ကမ်းလှမ်းချက် ပြီးဆုံးသွားပါပြီ';

  @override
  String get reservedForYou => 'သင့်အတွက် ထိန်းထားသည်';

  @override
  String reservedForYouLeft(String time) {
    return 'သင့်အတွက် ထိန်းထားသည် · $time ကျန်သည်';
  }

  @override
  String get waitlistClosed => 'စောင့်ဆိုင်းစာရင်း ပိတ်ပါပြီ';

  @override
  String get waitlistPaused =>
      'ပွဲကို စစ်ဆေးနေစဉ် စောင့်ဆိုင်းစာရင်းကို ခေတ္တရပ်ထားပါသည်';

  @override
  String get waitlistAlreadyIn =>
      'သင်သည် ဤစောင့်ဆိုင်းစာရင်းတွင် ရှိပြီးသားဖြစ်သည်';

  @override
  String get waitlistNotSoldOut =>
      'ဤလက်မှတ်များ မကုန်သေးပါ — ယခု ဝယ်နိုင်ပါသည်';

  @override
  String get waitlistLimit =>
      'ဤလက်မှတ်အမျိုးအစားအတွက် တစ်ဦးလျှင် ကန့်သတ်ချက် ပြည့်သွားပါပြီ';

  @override
  String get offerClosed => 'ဤကမ်းလှမ်းချက် မရှိတော့ပါ';

  @override
  String get waitlistNotIn => 'သင်သည် ဤစောင့်ဆိုင်းစာရင်းတွင် မရှိပါ';

  @override
  String get waitlistGenericError =>
      'တစ်ခုခု မှားယွင်းသွားပါသည်။ ထပ်မံကြိုးစားပါ။';

  @override
  String get waitlistCheckoutPending =>
      'သင့်စောင့်ဆိုင်းစာရင်း ကမ်းလှမ်းချက်မှ ငွေပေးချေမှုကို အရင် ပြီးဆုံးပါ သို့မဟုတ် ပယ်ဖျက်ပါ';

  @override
  String get offerTotalEstimate => 'ခန့်မှန်း စုစုပေါင်း';

  @override
  String get overview => 'အနှစ်ချုပ်';

  @override
  String get goodToKnow => 'သိထားသင့်သည်';

  @override
  String get readMore => 'ဆက်ဖတ်ရန်';

  @override
  String get continueToPayment => 'ငွေပေးချေရန် ဆက်သွားမည်';

  @override
  String byOrganizer(String name) {
    return 'စီစဉ်သူ $name';
  }

  @override
  String get priceRiseSoon => 'စျေးနှုန်း မကြာမီ တက်မည်';

  @override
  String priceRiseCard(String type, String price, String date) {
    return '$type သည် $date တွင် $price ဖြစ်မည်';
  }

  @override
  String get groupDiscountTitle => 'အုပ်စုလျှော့စျေး';

  @override
  String groupTierLine(int n, String percent) {
    return '$n စောင်နှင့်အထက် $percent% လျှော့';
  }

  @override
  String ticketsTotal(int n) {
    return 'လက်မှတ် $n စောင် · စုစုပေါင်း';
  }

  @override
  String fewerTickets(String type) {
    return '$type လက်မှတ် တစ်စောင် လျှော့ရန်';
  }

  @override
  String moreTickets(String type) {
    return '$type လက်မှတ် တစ်စောင် တိုးရန်';
  }

  @override
  String get ticketDate => 'ရက်စွဲ';

  @override
  String get ticketTime => 'အချိန်';

  @override
  String get ticketSeatLabel => 'ခုံ';

  @override
  String get ticketKind => 'လက်မှတ်';

  @override
  String get getDirections => 'လမ်းညွှန်';

  @override
  String get openFailed => 'ဖွင့်၍မရပါ။ ထပ်စမ်းကြည့်ပါ။';

  @override
  String guideStartsInDays(int count, String n) {
    return '$n ရက်အကြာတွင် စတင်မည်';
  }

  @override
  String guideStartsInHours(int count, String n) {
    return '$n နာရီအကြာတွင် စတင်မည်';
  }

  @override
  String guideStartsInMinutes(int count, String n) {
    return '$n မိနစ်အကြာတွင် စတင်မည်';
  }

  @override
  String get guideOnNow => 'ယခု ကျင်းပနေသည်';

  @override
  String get guideEnded => 'ပြီးဆုံးပါပြီ';

  @override
  String get guideCancelled => 'ဤပွဲကို ပယ်ဖျက်လိုက်ပါပြီ';

  @override
  String get yourTickets => 'သင့်လက်မှတ်များ';

  @override
  String get showTicket => 'လက်မှတ်ပြမည်';

  @override
  String get nowTitle => 'ယခု';

  @override
  String get nextTitle => 'နောက်ထပ်';

  @override
  String get fullSchedule => 'အချိန်ဇယား အပြည့်အစုံ';

  @override
  String get announcements => 'ကြေညာချက်များ';

  @override
  String get guideThanks => 'လာရောက်ပေးသည့်အတွက် ကျေးဇူးတင်ပါသည်';

  @override
  String savedCopy(String time) {
    return 'သိမ်းထားသော မိတ္တူ · $time တွင် ပြင်ဆင်ထားသည်။ ကြေညာချက်အသစ်များ ရှိနိုင်ပါသည်။';
  }

  @override
  String get neverSaved =>
      'ဤပွဲကို အင်တာနက်မရှိဘဲ ကြည့်နိုင်ရန် အင်တာနက်ချိတ်ပြီး တစ်ကြိမ် ဖွင့်ပါ။';

  @override
  String get needsConnection => 'အင်တာနက် လိုအပ်သည်';

  @override
  String get guideGone => 'ဤပွဲကို မရရှိနိုင်တော့ပါ';

  @override
  String get guideStreamNotStarted => 'တိုက်ရိုက်ထုတ်လွှင့်မှု မစတင်သေးပါ';

  @override
  String get searchThisEvent => 'ဤပွဲတွင် ရှာဖွေရန်';

  @override
  String get searchEventHint => 'အစီအစဉ်၊ တင်ဆက်သူ၊ မေးခွန်းများ';

  @override
  String searchNoResults(String query) {
    return '“$query” အတွက် ရလဒ် မတွေ့ပါ';
  }

  @override
  String get ticketsUpdating => 'အသစ်ရယူနေသည်…';

  @override
  String get myProgramme => 'ကျွန်ုပ်၏ အစီအစဉ်';

  @override
  String get allSessions => 'အစီအစဉ်အားလုံး';

  @override
  String doorsAt(String time) {
    return 'တံခါးဖွင့်ချိန် $time';
  }

  @override
  String get whatToWear => 'ဝတ်စားဆင်ယင်ရန်';

  @override
  String get speakers => 'ဟောပြောသူများ';

  @override
  String get programmeTitle => 'အစီအစဉ်';

  @override
  String get fullProgramme => 'အစီအစဉ်အပြည့်အစုံ';

  @override
  String get sessionFor => 'သက်ဆိုင်သူများ';

  @override
  String get sessionNote => 'မှတ်ချက်';

  @override
  String get programmeNothingMine => 'ဤနေ့အတွက် သင့်အစီအစဉ် မရှိပါ။';

  @override
  String get programmeNothing => 'ဤနေ့တွင် အစီအစဉ် မရှိပါ။';

  @override
  String get sessionGone => 'ဤအစီအစဉ်ကို အစီအစဉ်စာရင်းမှ ဖယ်ရှားလိုက်ပါပြီ။';

  @override
  String get performerSessions => 'ပါဝင်သော အစီအစဉ်များ';

  @override
  String get infoTitle => 'အချက်အလက်';

  @override
  String get emergency => 'အရေးပေါ်';

  @override
  String get eventTeam => 'ပွဲစီစဉ်သူအဖွဲ့';

  @override
  String get searchDayNotes => 'နေ့အလိုက် နိဒါန်းများ';

  @override
  String get searchGroups => 'အဖွဲ့များ';

  @override
  String infoCallNumber(String number) {
    return '$number သို့ ဖုန်းခေါ်ရန်';
  }

  @override
  String get myProfile => 'ကျွန်ုပ်၏ ပရိုဖိုင်';

  @override
  String get myProfileHint => 'အခြားတက်ရောက်သူများ မြင်နိုင်သည့် သင့်အချက်အလက်';

  @override
  String get profileIntro =>
      'သင် အမှန်ခြစ်ထားသည့် အချက်များကိုသာ အခြားတက်ရောက်သူများ မြင်ရပါမည်။ သင့်အကောင့်၏ ဖုန်းနံပါတ်ကို မည်သည့်အခါမျှ မပြပါ။ သင် ထည့်ပြီး အမှန်ခြစ်ထားသော ဆက်သွယ်ရန် နံပါတ်ကိုမူ ပြပါမည်။';

  @override
  String get profileName => 'အမည်';

  @override
  String get profileNameHelp =>
      'တက်ရောက်သူစာရင်းတွင် ပြပါမည်။ စီစဉ်သူများလည်း မြင်ရပါမည်။';

  @override
  String get profileNameRequired => 'သင့်အမည်ကို ထည့်ပါ။';

  @override
  String get profileNamePhone => 'ဖုန်းနံပါတ် မဟုတ်ဘဲ အမည်ကို ထည့်ပါ။';

  @override
  String get profileNameLong => 'စာလုံး ၆၀ အထိသာ ထည့်နိုင်ပါသည်။';

  @override
  String get profileCompany => 'ကုမ္ပဏီ';

  @override
  String get profileJobTitle => 'ရာထူး';

  @override
  String get profileHeadline => 'သင့်အကြောင်း စာတိုတစ်ကြောင်း';

  @override
  String get profileShowThis => 'အခြားတက်ရောက်သူများအား ပြမည်';

  @override
  String get profilePhoto => 'ဓာတ်ပုံ';

  @override
  String get profilePhotoChoose => 'ဓာတ်ပုံ ရွေးမည်';

  @override
  String get profilePhotoChange => 'ဓာတ်ပုံ ပြောင်းမည်';

  @override
  String get profilePhotoRemove => 'ဓာတ်ပုံ ဖယ်ရှားမည်';

  @override
  String get profilePhotoTooBig =>
      'ဓာတ်ပုံသည် 5 MB ထက် ကြီးနေပါသည်။ ပိုသေးသည်ကို ရွေးပါ။';

  @override
  String get profilePhotoBadType =>
      'JPEG၊ PNG သို့မဟုတ် WebP ဓာတ်ပုံများကိုသာ သုံးနိုင်ပါသည်။';

  @override
  String get profilePhotoFailed => 'ဓာတ်ပုံကို တင်၍ မရပါ။';

  @override
  String get profileContacts => 'သင့်ကို ဆက်သွယ်ရန် နည်းလမ်းများ';

  @override
  String get profileContactsHint =>
      '၃ ခုအထိ ထည့်နိုင်သည်။ အခြားတက်ရောက်သူများက အက်ပ်ပြင်ပတွင် သုံးပါမည်။';

  @override
  String get contactEmail => 'အီးမေးလ်';

  @override
  String get contactPhone => 'ဖုန်း';

  @override
  String get contactLink => 'လင့်ခ်';

  @override
  String get contactValueEmail => 'အီးမေးလ် လိပ်စာ';

  @override
  String get contactValuePhone =>
      'ဖုန်းနံပါတ် (ပြလိုသည့် သင့်ကိုယ်ပိုင်နံပါတ်)';

  @override
  String get contactValueLink => 'https:// ဖြင့် စသည့် ဝက်ဘ်လင့်ခ်';

  @override
  String get contactLabel => 'အမည်တပ်ရန် (မထည့်လည်းရသည်)';

  @override
  String get contactAdd => 'ဆက်သွယ်ရန် ထပ်ထည့်မည်';

  @override
  String get contactRemove => 'ဤဆက်သွယ်ရန်ကို ဖယ်ရှားမည်';

  @override
  String get contactBad => 'ဤဆက်သွယ်ရန် အချက်အလက်ကို စစ်ဆေးပါ။';

  @override
  String get profileSave => 'သိမ်းမည်';

  @override
  String get profileSaved => 'သိမ်းပြီးပါပြီ';

  @override
  String get profileSaveFailed =>
      'သိမ်း၍ မရပါ။ အင်တာနက်ကို စစ်ဆေးပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get profileDelete => 'ကျွန်ုပ်၏ ပရိုဖိုင်ကို ဖျက်မည်';

  @override
  String get profileDeleteAsk => 'သင့်ပရိုဖိုင်ကို ဖျက်မလား။';

  @override
  String get profileDeleteBody =>
      'သင့်ကို တက်ရောက်သူစာရင်း အားလုံးမှ ဖယ်ရှားပြီး သင့်ပို့စ်များလည်း ပျောက်သွားပါမည်။ သင့်အမည်မူ အကောင့်တွင် ကျန်ရှိပါမည်။';

  @override
  String get profileDeleteYes => 'ပရိုဖိုင်ကို ဖျက်မည်';

  @override
  String get profileListedHeading => 'သင့်အမည် ပါရှိသည့် စာရင်းများ';

  @override
  String get communityTitle => 'အသိုင်းအဝိုင်း';

  @override
  String get communityAttendees => 'တက်ရောက်မည့်သူများ';

  @override
  String communityAttendeesCount(String count) {
    return 'တက်ရောက်မည့်သူများ ($count)';
  }

  @override
  String get communityConnect => 'ကြည့်ရန် အင်တာနက် ချိတ်ဆက်ပါ';

  @override
  String get communityTryAgain =>
      'မအောင်မြင်ပါ။ အင်တာနက်ကို စစ်ဆေးပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get communityJoin => 'စာရင်းတွင် ပါဝင်မည်';

  @override
  String get communityJoinBody =>
      'အခြားတက်ရောက်သူများ သင့်ကို တွေ့နိုင်စေရန်။ သူတို့ မြင်ရမည့်အရာကို သင်ရွေးချယ်ပါ။';

  @override
  String get communityListed => 'သင် စာရင်းတွင် ပါရှိသည်';

  @override
  String get communityListedByName => 'သင့်အမည်ဖြင့် စာရင်းတွင် ပါရှိသည်';

  @override
  String get communityHideMe => 'ကျွန်ုပ်ကို ဖျောက်မည်';

  @override
  String get communityRemoved => 'စီစဉ်သူက သင့်ကို ဤစာရင်းမှ ဖယ်ရှားထားပါသည်။';

  @override
  String get communityClosed => 'ဤစာရင်းကို ပိတ်လိုက်ပါပြီ။';

  @override
  String get communityYou => 'သင်';

  @override
  String get joinShows => 'အခြားတက်ရောက်သူများ မြင်ရမည့်အရာ';

  @override
  String get joinNameOnly =>
      'သင့်အမည်သာ ဖြစ်သည်။ ပိုမိုထည့်လိုပါက ကျွန်ုပ်၏ ပရိုဖိုင်တွင် ထည့်နိုင်ပါသည်။';

  @override
  String get joinEditProfile => 'ကျွန်ုပ်၏ ပရိုဖိုင်ကို ပြင်မည်';

  @override
  String get joinNameNeeded =>
      'အမည်ကို အရင်ထည့်ပါ။ တက်ရောက်သူစာရင်းတွင် ပြပါမည်။';

  @override
  String get joinSaveAndJoin => 'အမည်သိမ်းပြီး ပါဝင်မည်';

  @override
  String get joinYourPhoto => 'သင့်ဓာတ်ပုံ';

  @override
  String get attendeesSearch => 'အမည် သို့မဟုတ် ကုမ္ပဏီဖြင့် ရှာမည်';

  @override
  String get attendeesEmpty => 'စာရင်းတွင် မည်သူမျှ မပါသေးပါ။';

  @override
  String attendeesNoMatch(String q) {
    return '\"$q\" နှင့် ကိုက်ညီသူ မရှိပါ။';
  }

  @override
  String get attendeesMore => 'ထပ်ပြမည်';

  @override
  String personNoDetails(String name) {
    return '$name သည် အချက်အလက် မထည့်ထားပါ။';
  }

  @override
  String get personContact => 'ဆက်သွယ်ရန်';

  @override
  String get personGone => 'ဤသူသည် စာရင်းတွင် မရှိတော့ပါ။';

  @override
  String get listedNotice =>
      'ဤပွဲတွင် တက်ရောက်သူများ၏ အမည်ကို အခြားတက်ရောက်သူများအား ပြသပါသည်။ မိမိကိုယ်ကို အချိန်မရွေး ဖျောက်ထားနိုင်ပါသည်။';

  @override
  String get profileDeleted => 'သင့်ပရိုဖိုင်ကို ဖျက်ပြီးပါပြီ။';

  @override
  String get profileNameChars => 'ဤအမည်တွင် မသုံးနိုင်သော စာလုံးများ ပါနေသည်။';

  @override
  String get profileSaveRejected =>
      'အချက်အလက်အချို့ကို လက်မခံပါ။ စစ်ဆေးပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get communityCompanies => 'ကုမ္ပဏီများ';

  @override
  String communityCompaniesCount(String count) {
    return 'ကုမ္ပဏီများ ($count)';
  }

  @override
  String get communityNeeds => 'လိုအပ်ချက်နှင့် အခွင့်အလမ်းများ';

  @override
  String communityNeedsCount(String count) {
    return 'လိုအပ်ချက်နှင့် အခွင့်အလမ်းများ ($count)';
  }

  @override
  String get companiesAll => 'အားလုံး';

  @override
  String get companyWebsite => 'ဝက်ဘ်ဆိုက်သို့ သွားရန်';

  @override
  String get companyGone => 'ဤကုမ္ပဏီသည် စာရင်းတွင် မရှိတော့ပါ။';

  @override
  String get needsLooking => 'ရှာဖွေနေသည်';

  @override
  String get needsOffering => 'ကမ်းလှမ်းသည်';

  @override
  String get needsEmptyLooking => 'ရှာဖွေနေသူ မရှိသေးပါ။';

  @override
  String get needsEmptyOffering => 'ကမ်းလှမ်းသူ မရှိသေးပါ။';

  @override
  String get needsPost => 'ပို့စ်တင်ရန်';

  @override
  String get needsJoinFirst =>
      'ပို့စ်တင်ရန် တက်ရောက်သူစာရင်းသို့ အရင်ဝင်ပါ။ သင့်ပို့စ်နှင့်အတူ သင့်အမည်ကို ပြသပါမည်။';

  @override
  String get needsClosed => 'ဤပွဲအတွက် ပို့စ်တင်ခြင်း ပိတ်သွားပါပြီ။';

  @override
  String get needsOff => 'ဤပွဲတွင် လိုအပ်ချက်နှင့် အခွင့်အလမ်းများ မရနိုင်ပါ။';

  @override
  String get postSheetTitle => 'ပို့စ်အသစ်';

  @override
  String get postHintNeed => 'ဘာကို ရှာဖွေနေပါသလဲ။';

  @override
  String get postHintOffer => 'ဘာကို ကမ်းလှမ်းနိုင်ပါသလဲ။';

  @override
  String postCounter(String used, String max) {
    return '$used/$max';
  }

  @override
  String get postLimit =>
      'ဖွင့်ထားသော ပို့စ် ၅ ခု ရှိပါပြီ။ ထပ်တင်ရန် တစ်ခုကို ဖျက်ပါ။';

  @override
  String get postRateLimit =>
      'ပို့စ်များကို အလွန်မြန်မြန် တင်နေပါသည်။ တစ်မိနစ်ခန့် စောင့်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get postBodyBad => 'စာလုံး ၁ လုံးမှ ၂၈၀ အတွင်း ရေးပါ။';

  @override
  String get postJoinFirst => 'တက်ရောက်သူစာရင်းသို့ အရင်ဝင်ပြီးမှ ပို့စ်တင်ပါ။';

  @override
  String get postDelete => 'ဖျက်ရန်';

  @override
  String get postDeleteFailed =>
      'ပို့စ်ကို မဖျက်နိုင်ပါ။ စာရင်းထဲသို့ ပြန်ထည့်ထားပါသည်။';

  @override
  String get postReport => 'တိုင်ကြားရန်';

  @override
  String get postReported => 'တိုင်ကြားပြီး';

  @override
  String get postReportTitle => 'ဤပို့စ်ကို တိုင်ကြားမလား။';

  @override
  String get postReportBody => 'စီစဉ်သူက စစ်ဆေးပါမည်။';

  @override
  String get postReportReason => 'အကြောင်းရင်း (မဖြည့်လည်းရ)';

  @override
  String get postReportDone =>
      'ကျေးဇူးတင်ပါသည်။ စီစဉ်သူက ဤပို့စ်ကို စစ်ဆေးပါမည်။';

  @override
  String get postAlreadyReported => 'ဤပို့စ်ကို သင် တိုင်ကြားပြီးဖြစ်ပါသည်။';

  @override
  String get postGone => 'ထိုပို့စ် မရှိတော့ပါ။';

  @override
  String get communityPostLimitDay =>
      'ဤပွဲအတွက် ယနေ့ ပို့စ်တင်ခွင့် ပြည့်သွားပါပြီ။';

  @override
  String get communityViewLimit =>
      'ယနေ့ ပရိုဖိုင်များစွာ ကြည့်ပြီးပါပြီ။ မနက်ဖြန် ထပ်ကြိုးစားပါ။';

  @override
  String get communityTooMany =>
      'တောင်းဆိုမှု များလွန်းနေပါသည်။ ခဏစောင့်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get communityPostsHidden =>
      'ကိုယ့်ကိုယ်ကို ဖျောက်လျှင် သင့်ပို့စ်များကိုလည်း ဖျောက်ပါမည်။';

  @override
  String get profileShownEverywhere =>
      'သင့်အမည် ပါရှိသည့် ပွဲအားလုံးတွင် ပြပါမည်။';

  @override
  String get profilePhotoVisibleNow =>
      'ဓာတ်ပုံအသစ်ကို တင်ပြီးသည်နှင့် အခြားသူများ မြင်ရပါမည်။';

  @override
  String get contactLinkBad => 'ဝက်ဘ်လိပ်စာ ထည့်ပါ။ ဥပမာ https://example.com';

  @override
  String tableName(String label) {
    return 'စားပွဲ $label';
  }

  @override
  String tableLine(String table, int places, String price) {
    return '$table · ခုံ $places ခု · $price';
  }

  @override
  String tablesChosen(int n) {
    return 'စားပွဲ $n လုံး';
  }

  @override
  String tableLimit(int n) {
    return 'စားပွဲ $n လုံးအထိ ရွေးနိုင်ပါသည်';
  }

  @override
  String tablesAndPlaces(int tables, int places) {
    return 'စားပွဲ $tables လုံး · ခုံ $places ခု';
  }

  @override
  String get wholeTableOnly =>
      'စားပွဲကို တစ်လုံးလုံး ရောင်းပါသည်။ ဆက်သွားရန် စားပွဲတစ်လုံးလုံးကို ရွေးပါ။';

  @override
  String get wholeTableTicket => 'စားပွဲတစ်လုံးလုံး';

  @override
  String wholeTablePrice(String price) {
    return 'စားပွဲတစ်လုံးလုံး · $price';
  }

  @override
  String get perTable => 'စားပွဲတစ်လုံးလျှင်';

  @override
  String get tablesQuantityLabel => 'စားပွဲများ';

  @override
  String pricePerTable(String price) {
    return 'စားပွဲတစ်လုံးလျှင် $price';
  }

  @override
  String tablesFrom(String price) {
    return 'စားပွဲ $price မှ';
  }

  @override
  String shYourPlaces(String sent, String total) {
    return 'သင့်နေရာများ · $total နေရာအနက် $sent နေရာ ပို့ပြီး';
  }

  @override
  String get shMyPlaces => 'ကျွန်ုပ်၏ နေရာများ';

  @override
  String shFromHost(String host) {
    return '$host ၏ နေရာများမှ';
  }

  @override
  String get shSendPlaces => 'နေရာများ ပို့မည်';

  @override
  String get shStateNotSent => 'မပို့ရသေး';

  @override
  String get shStateSent => 'ပို့ပြီး';

  @override
  String get shStateOpened => 'ဖွင့်ကြည့်ပြီး';

  @override
  String get shStateArrived => 'ရောက်ရှိပြီး';

  @override
  String get shStateGivenAway => 'လွှဲပေးပြီး';

  @override
  String shPlaceNumber(String n) {
    return 'နေရာ $n';
  }

  @override
  String get shTakeBack => 'ပြန်ယူမည်';

  @override
  String get shTakeBackTitle => 'ဤနေရာကို ပြန်ယူမလား။';

  @override
  String get shTakeBackBody =>
      'သင့်ဧည့်သည်သည် ၎င်းကို အသုံးမပြုနိုင်တော့ပါ။ ထို့နောက် အခြားသူထံ ပို့နိုင်ပါသည်။';

  @override
  String get shSendElse => 'အခြားသူထံ ပို့မည်';

  @override
  String get shSendElseBody =>
      'လက်ရှိဧည့်သည်သည် ဤနေရာကို ဆုံးရှုံးမည်ဖြစ်ပါသည်။';

  @override
  String get shGiveAway => 'အပြီးအပိုင် လွှဲပေးမည်';

  @override
  String get shGiveAwayTitle => 'ဤနေရာကို အပြီးအပိုင် လွှဲပေးမလား။';

  @override
  String get shGiveAwayBody =>
      'ဤနေရာသည် သင့်ဧည့်သည်၏ ပိုင်ဆိုင်မှု အပြီးအပိုင် ဖြစ်သွားမည်ဖြစ်ပြီး ပြန်မယူနိုင်တော့ပါ။ အခြားသူထံလည်း ထပ်မံမပို့နိုင်တော့ပါ။ ပြန်ပြင်၍ မရပါ။';

  @override
  String get shGiveAwayConfirm => 'လွှဲပေးမည်';

  @override
  String get shNameOptional => 'အမည် (မဖြည့်လည်းရ)';

  @override
  String get shPasteNumbers => 'နံပါတ်များ ကူးထည့်မည်';

  @override
  String get shPasteTitle => 'ဖုန်းနံပါတ်များ ကူးထည့်ပါ';

  @override
  String get shPasteHint =>
      'တစ်ကြောင်းလျှင် တစ်နံပါတ်၊ သို့မဟုတ် ကော်မာခြား၍ ထည့်ပါ';

  @override
  String get shPasteApply => 'အကွက်များ ဖြည့်မည်';

  @override
  String get shChoosePlaces => 'ပို့လိုသော နေရာများကို ရွေးပါ';

  @override
  String get shGuestsHeading => 'နေရာတစ်ခုစီ ဘယ်သူ့ဆီ ပို့မလဲ';

  @override
  String shAlsoText(String n) {
    return 'အက်ပ်မရှိသော ဧည့်သည်များကိုလည်း စာတိုပို့မည် (ယနေ့ $n ကျန်)';
  }

  @override
  String get shSentTitle => 'နေရာများ ပို့ပြီးပါပြီ';

  @override
  String get shSentBody =>
      'ဧည့်သည်များ မိမိတို့နေရာကို ရှာတွေ့စေရန် မက်ဆေ့ချ် မျှဝေပါ။';

  @override
  String get shShareMessage => 'မက်ဆေ့ချ် မျှဝေမည်';

  @override
  String get shClose => 'ပိတ်မည်';

  @override
  String shTableSemantics(String label, String n) {
    return 'စားပွဲ $label၊ နေရာ $n ခု';
  }

  @override
  String get shNoPlaces => 'ဤပွဲအတွက် ပြသရန် နေရာ မရှိပါ။';

  @override
  String get shTakenBack => 'နေရာကို ပြန်ယူပြီးပါပြီ';

  @override
  String get shSentElse => 'နေရာကို ပို့ပြီးပါပြီ';

  @override
  String get shGivenAway => 'နေရာကို လွှဲပေးပြီးပါပြီ';

  @override
  String get shErrInvalidPhone =>
      'ဖုန်းနံပါတ်ကို စစ်ဆေးပါ။ 09 ဖြင့် စသော မြန်မာမိုဘိုင်းနံပါတ် ဖြစ်ရပါမည်။';

  @override
  String get shErrOwnNumber =>
      'ထိုနံပါတ်သည် သင့်ကိုယ်ပိုင်နံပါတ် ဖြစ်နေပါသည်။ ဧည့်သည်၏ နံပါတ်ကို ထည့်ပါ။';

  @override
  String get shErrDuplicate =>
      'နေရာတစ်ခုကို နှစ်ကြိမ် ထည့်ထားပါသည်။ တစ်ခုကို တစ်ကြိမ်သာ ပို့နိုင်ပါသည်။';

  @override
  String get shErrNotFound =>
      'ထိုနေရာကို မတွေ့ပါ။ ပြန်လည်ရယူပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get shErrNotSendable => 'ဤနေရာကို ယခု မပို့နိုင်ပါ။';

  @override
  String get shErrChanged =>
      'ဤနေရာ ယခုပင် ပြောင်းလဲသွားပါသည်။ လက်ရှိအခြေအနေကြည့်ရန် ပြန်လည်ရယူပါ။';

  @override
  String get shErrEnded =>
      'ဤပွဲ ပြီးဆုံးသွားပြီဖြစ်သဖြင့် နေရာများကို ပြောင်း၍ မရတော့ပါ။';

  @override
  String get shErrCheckedIn =>
      'ဤဧည့်သည် ရောက်ရှိပြီးဖြစ်သဖြင့် နေရာကို ပြန်ယူ၍ သို့မဟုတ် ပြောင်း၍ မရတော့ပါ။';

  @override
  String get shErrHosted =>
      'ဤနေရာကို သင့်ထံ ပို့ထားခြင်းဖြစ်သဖြင့် ဆက်လက်လွှဲပေး၍ သို့မဟုတ် ပယ်ဖျက်၍ မရပါ။';

  @override
  String get shErrGuestTicket =>
      'အခမဲ့ဧည့်သည်လက်မှတ်များကို အပြီးအပိုင် လွှဲပေး၍ မရပါ။';

  @override
  String get shErrTransfersOff =>
      'စီစဉ်သူက လက်မှတ်လွှဲပေးခြင်းကို ပိတ်ထားသဖြင့် ဤနေရာကို လွှဲပေး၍ မရပါ။';

  @override
  String get shErrCutoff => 'ပွဲနီးလာသဖြင့် ဤနေရာကို လွှဲပေး၍ မရတော့ပါ။';

  @override
  String get shErrTransferLimit =>
      'ဤလက်မှတ်ကို ခွင့်ပြုထားသလောက် လွှဲပေးပြီးဖြစ်ပါသည်။';

  @override
  String get shErrSame => 'ဤနေရာသည် ထိုနံပါတ်ထံ ရှိပြီးသား ဖြစ်ပါသည်';

  @override
  String get shErrPlacesLimit =>
      'ယနေ့ နေရာပို့နိုင်သော ကန့်သတ်ချက် ပြည့်သွားပါပြီ။ မနက်ဖြန် ထပ်ကြိုးစားပါ။';

  @override
  String get shErrTextsLimit =>
      'ယနေ့ စာတိုပို့နိုင်သော အရေအတွက် ကုန်သွားပါပြီ။ စာတိုရွေးချယ်မှုကို ဖြုတ်ပါ၊ သို့မဟုတ် မနက်ဖြန် ထပ်ကြိုးစားပါ။';

  @override
  String get shErrFailed => 'မအောင်မြင်ပါ။ ထပ်ကြိုးစားပါ။';

  @override
  String get shAlsoTextNone =>
      'ယနေ့ စာတိုပို့နိုင်သော အရေအတွက် မကျန်တော့ပါ။ မနက်ဖြန် ထပ်ကြိုးစားပါ။';

  @override
  String shPasteLeftOut(String n) {
    return '$n ခု ချန်ထားခဲ့ပါသည် (အကွက်လွတ် မရှိ)။ နေရာများ ထပ်ရွေး၍ ထပ်ကူးထည့်ပါ။';
  }

  @override
  String get shPlacesLoadFailed => 'သင့်နေရာများကို မရယူနိုင်ပါ။';

  @override
  String get shErrTooQuick =>
      'အလွန်မြန်မြန် လုပ်နေပါသည်။ တစ်မိနစ်ခန့် စောင့်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get shErrNameLooksPhone => 'အမည်တွင် ဖုန်းနံပါတ် ပါ၍ မရပါ';

  @override
  String get shErrCheckDetails => 'အချက်အလက်များကို စစ်ဆေးပြီး ထပ်ကြိုးစားပါ';

  @override
  String get shErrSendFailed => 'မပို့နိုင်ပါ — ထပ်ကြိုးစားပါ';

  @override
  String get shErrActionFailed => 'မလုပ်နိုင်ပါ — ထပ်ကြိုးစားပါ';

  @override
  String get shErrOtherNumber => 'ဤနေရာကို ပို့ခဲ့သော နံပါတ် မဟုတ်ပါ';

  @override
  String get shKeepOne =>
      'သင့်ကိုယ်တိုင်အတွက် နေရာတစ်ခု ချန်ထားပါ — မရွေးပါနှင့်';

  @override
  String get shSendAllBody =>
      'သင့်နေရာအားလုံးကို ပို့နေပါသည်။ သင့်ကိုယ်တိုင်အတွက် လက်မှတ် မကျန်တော့ပါ။';

  @override
  String get shSendAnyway => 'ဆက်လက်ပို့မည်';

  @override
  String shTableSemanticsYours(String label, String n, String yours) {
    return 'စားပွဲ $label၊ နေရာ $n ခု၊ သင့်နေရာ $yours ခု';
  }

  @override
  String get shChangeName => 'အမည်ပြောင်းမည်';

  @override
  String get shChangeNameBody =>
      'ဧည့်သည်၏ နံပါတ်ကို ထပ်ရိုက်ပြီး အမည်အသစ် ထည့်ပါ။ ဧည့်သည်ကို အကြောင်းမကြားပါ။';

  @override
  String get shNameChanged => 'အမည်ပြောင်းပြီးပါပြီ';

  @override
  String get shPlacesNeedConnection =>
      'သင့်နေရာများကို ကြည့်ရန် အင်တာနက် လိုအပ်ပါသည်';

  @override
  String get shFromYourHost => 'သင့်လက်မှတ်ပိုင်ရှင်၏ နေရာများမှ';

  @override
  String shAlsoTextSelected(String n) {
    return 'အက်ပ်မရှိသော ဧည့်သည်များကိုလည်း စာတိုပို့မည် (ရွေးထားသော နေရာများအနက် $n ခုသည် စာတို ပို့နိုင်သေးသည်)';
  }

  @override
  String get shAlsoTextNoneHere => 'ရွေးထားသော နေရာများအတွက် စာတို မကျန်တော့ပါ';

  @override
  String get shAlsoTextNoneThis => 'ဤနေရာအတွက် စာတို မကျန်တော့ပါ';

  @override
  String get shNoPlacesForEvent => 'ဤပွဲအတွက် သင့်တွင် နေရာ မရှိပါ';

  @override
  String shMessage(String event, String link) {
    return '$event အတွက် Event 360 တွင် နေရာတစ်ခု ပို့ထားပါသည်။ အက်ပ်ကို ရယူပြီး ဤဖုန်းနံပါတ်ဖြင့်သာ ဝင်၍ သင့်လက်မှတ်ကို ကြည့်ပါ။ $link';
  }

  @override
  String tcChangesClose(String when) {
    return 'ပြောင်းလဲမှုများကို $when တွင် ပိတ်မည်';
  }

  @override
  String get tcChangesClosed =>
      'ပြန်ယူခြင်းနှင့် အခြားသူထံ ပို့ခြင်းကို ပိတ်ထားပါပြီ။ မပို့ရသေးသော နေရာများကို ပို့ခြင်း၊ ဧည့်သည်၏ အမည်ပြောင်းခြင်း၊ နေရာကို လွှဲပေးခြင်းတို့ကို ဆက်လုပ်နိုင်ပါသေးသည်။';

  @override
  String get tcErrChangesClosed =>
      'ပို့ပြီးသော နေရာများကို ဤပွဲအတွက် ပြောင်း၍ မရတော့ပါ။';
}
