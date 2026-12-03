// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Burmese (`my`).
class L10nMy extends L10n {
  L10nMy([String locale = 'my']) : super(locale);

  @override
  String get appTitle => 'Event 360 စီစဉ်သူ';

  @override
  String get signInTitle => 'စီစဉ်သူ အကောင့်ဖြင့် ဝင်ပါ';

  @override
  String get email => 'အီးမေးလ်';

  @override
  String get password => 'စကားဝှက်';

  @override
  String get signIn => 'ဝင်မည်';

  @override
  String get signOut => 'ထွက်မည်';

  @override
  String get notOrganizer =>
      'ဤအကောင့်သည် မည်သည့်အဖွဲ့အစည်းတွင်မှ မပါဝင်ပါ။ Portal မှ ဖိတ်ကြားရန် အဖွဲ့ပိုင်ရှင်ကို မေးပါ။';

  @override
  String get events => 'ပွဲများ';

  @override
  String get upcoming => 'လာမည့်ပွဲ';

  @override
  String get past => 'ပြီးခဲ့သောပွဲ';

  @override
  String get noEvents => 'ပွဲ မရှိသေးပါ။ Portal တွင် ပွဲဖန်တီးပါ။';

  @override
  String get liveNow => 'ယခု ကျင်းပနေ';

  @override
  String get loadError => 'ဖွင့်၍မရပါ။ အင်တာနက်ကို စစ်ပါ။';

  @override
  String get retry => 'ထပ်ကြိုးစားမည်';

  @override
  String get organization => 'အဖွဲ့အစည်း';

  @override
  String get status_DRAFT => 'မူကြမ်း';

  @override
  String get status_SUBMITTED => 'စစ်ဆေးနေ';

  @override
  String get status_PUBLISHED => 'ထုတ်ပြန်ပြီး';

  @override
  String get status_ONGOING => 'ကျင်းပနေ';

  @override
  String get status_COMPLETED => 'ပြီးဆုံး';

  @override
  String get status_CANCELLED => 'ဖျက်သိမ်း';

  @override
  String get status_REJECTED => 'ငြင်းပယ်';

  @override
  String get orderStatus_PENDING_PAYMENT => 'ငွေပေးချေရန် စောင့်နေ';

  @override
  String get orderStatus_PAID => 'ငွေပေးချေပြီး';

  @override
  String get orderStatus_CONFIRMED => 'အတည်ပြုပြီး';

  @override
  String get orderStatus_EXPIRED => 'သက်တမ်းကုန်';

  @override
  String get orderStatus_CANCELLED => 'ဖျက်သိမ်း';

  @override
  String get orderStatus_REFUNDED => 'ငွေပြန်အမ်းပြီး';

  @override
  String get orderStatus_FAILED => 'မအောင်မြင်';

  @override
  String get tabOverview => 'အကျဉ်း';

  @override
  String get tabDoor => 'ဝင်ပေါက်';

  @override
  String get tabAnnounce => 'ကြေညာ';

  @override
  String get tabPromos => 'ပရိုမို';

  @override
  String get ticketsSold => 'ရောင်းပြီး လက်မှတ်';

  @override
  String get revenue => 'ဝင်ငွေ';

  @override
  String get checkedIn => 'ဝင်ရောက်ပြီး';

  @override
  String get orders => 'အော်ဒါ';

  @override
  String get pageViews => 'ကြည့်ရှုမှု';

  @override
  String get discounts => 'လျှော့စျေး';

  @override
  String get byTicketType => 'အမျိုးအစားအလိုက်';

  @override
  String get seatsTitle => 'ထိုင်ခုံများ';

  @override
  String get seatsAvailable => 'ရနိုင်သည်';

  @override
  String get seatsHeld => 'ငွေပေးချေနေဆဲ';

  @override
  String get seatsGuest => 'ဧည့်သည်ထားသည်';

  @override
  String get seatsSold => 'ရောင်းပြီး';

  @override
  String get seatsComp => 'ဧည့်သည်လက်မှတ်';

  @override
  String get seatsOffered => 'ကမ်းလှမ်းထားသည်';

  @override
  String get waitlistTitle => 'စောင့်ဆိုင်းစာရင်း';

  @override
  String waitlistLine(String waiting, String offered) {
    return 'စောင့်နေသူ $waiting ဦး · ကမ်းလှမ်းချက်ရသူ $offered ဦး';
  }

  @override
  String get byGate => 'ဂိတ်အလိုက် ဝင်ရောက်မှု';

  @override
  String get recentOrders => 'နောက်ဆုံး အော်ဒါများ';

  @override
  String get noOrders => 'အော်ဒါ မရှိသေးပါ။';

  @override
  String updatedAt(String time) {
    return '$time တွင် အပ်ဒိတ်';
  }

  @override
  String get noGate => 'ဂိတ်မရှိ';

  @override
  String get doorHint =>
      'စေတနာ့ဝန်ထမ်း အဖွဲ့တစ်ခုစီအတွက် ကုဒ်ဖန်တီးပါ။ ၎င်းတို့သည် Crew App ကိုဖွင့်ပြီး QR စကင်ဖတ် (သို့ ကုဒ်ရိုက်ထည့်) ကာ လက်မှတ်စစ်နိုင်ပါသည်။';

  @override
  String get codeLabel => 'အမည် (ဥပမာ စေတနာ့ဝန်ထမ်း)';

  @override
  String get gate => 'ဂိတ် (မထည့်လည်းရ)';

  @override
  String get createCode => 'ကုဒ် ဖန်တီးမည်';

  @override
  String get codeCreated => 'စေတနာ့ဝန်ထမ်းများကို ပြပါ';

  @override
  String get codeOnce =>
      'ကုဒ်ကို ယခုတစ်ကြိမ်သာ ပြပါမည်။ ပျောက်ပါက အသစ်ဖန်တီးပါ။';

  @override
  String get revoke => 'ပယ်ဖျက်မည်';

  @override
  String get revokeConfirm =>
      'ဤကုဒ်ကို ပယ်ဖျက်မလား။ အသုံးပြုနေသော ဖုန်းများ ထွက်သွားပါမည်။';

  @override
  String devices(String n) {
    return 'ဖုန်း $n လုံး';
  }

  @override
  String get expired => 'သက်တမ်းကုန်';

  @override
  String get revoked => 'ပယ်ဖျက်ပြီး';

  @override
  String get openCrewApp => 'Crew App ဖွင့်မည်';

  @override
  String get done => 'ပြီးပြီ';

  @override
  String get announceHint =>
      'လက်မှတ်ကိုင်ဆောင်သူ အားလုံးထံ အသိပေးချက် ပို့သည် (SMS မဟုတ်)။ တစ်ရက် ၃ ကြိမ်အထိ။';

  @override
  String recipients(String n) {
    return 'လက်မှတ်ကိုင်ဆောင်သူ $n ဦး';
  }

  @override
  String leftToday(String n) {
    return 'ယနေ့ $n ကြိမ် ကျန်';
  }

  @override
  String get heading => 'ခေါင်းစဉ်';

  @override
  String get message => 'စာ';

  @override
  String get headingMy => 'ခေါင်းစဉ် (မြန်မာ၊ မထည့်လည်းရ)';

  @override
  String get messageMy => 'စာ (မြန်မာ၊ မထည့်လည်းရ)';

  @override
  String get send => 'ပို့မည်';

  @override
  String get sendConfirm => 'လက်မှတ်ကိုင်ဆောင်သူ အားလုံးထံ ယခု ပို့မလား။';

  @override
  String get sent => 'ပို့ပြီး';

  @override
  String get cancel => 'မလုပ်တော့ပါ';

  @override
  String get noAnnouncements => 'မပို့ရသေးပါ။';

  @override
  String get promosHint =>
      'ငွေပေးလက်မှတ်များအတွက် လျှော့စျေး။ ကော်မရှင်ကို လျှော့ပြီးစျေးဖြင့် တွက်သည်။';

  @override
  String get promoCode => 'ကုဒ်';

  @override
  String get percent => '% လျှော့';

  @override
  String get fixed => 'ကျပ် လျှော့';

  @override
  String get amount => 'ပမာဏ';

  @override
  String get maxUses => 'အများဆုံး အသုံးပြုမှု (မထည့်လည်းရ)';

  @override
  String get createPromo => 'ကုဒ် ဖန်တီးမည်';

  @override
  String used(String n) {
    return '$n ကြိမ် သုံးပြီး';
  }

  @override
  String get turnOn => 'ဖွင့်မည်';

  @override
  String get turnOff => 'ပိတ်မည်';

  @override
  String get off => 'ပိတ်ထား';

  @override
  String get noPromos => 'ကုဒ် မရှိသေးပါ။';

  @override
  String get notifications => 'အသိပေးချက်များ';

  @override
  String get markAllRead => 'အားလုံး ဖတ်ပြီး';

  @override
  String get noNotifications =>
      'အရောင်း မှတ်တိုင်များ၊ အတည်ပြုချက်များနှင့် နေ့စဉ် အနှစ်ချုပ် ဤနေရာတွင် ပေါ်ပါမည်။';

  @override
  String get readOnly => 'ကြည့်ရှုရန်သာ — သင့်ရာထူးဖြင့် ပြင်၍မရပါ။';

  @override
  String get tabGuests => 'ဧည့်သည်များ';

  @override
  String guestsCount(String inCount, String total) {
    return '$total ဦးအနက် $inCount ဦး ဝင်ပြီး';
  }

  @override
  String get guestsSearch => 'အမည်၊ ဖုန်း သို့မဟုတ် ခုံ ရှာပါ';

  @override
  String get guestsNotIn => 'မဝင်သေးသူ';

  @override
  String get statusIn => 'ဝင်ရောက်ပြီး';

  @override
  String get statusNotIn => 'မဝင်သေး';

  @override
  String get statusCancelled => 'ပယ်ဖျက်ပြီး';

  @override
  String get guestBadge => 'ဧည့်သည်';

  @override
  String get guestsEmpty => 'လက်မှတ် မရှိသေးပါ';

  @override
  String get guestsNoMatch => 'ကိုက်ညီသူ မရှိပါ';

  @override
  String get checkIn => 'ဝင်ရောက်မှု မှတ်မည်';

  @override
  String get undoCheckIn => 'ဝင်ရောက်မှု ပြန်ရုတ်မည်';

  @override
  String undoCheckInConfirm(String name) {
    return '$name ၏ ဝင်ရောက်မှုကို ပြန်ရုတ်မလား။';
  }

  @override
  String checkedInOk(String name) {
    return '$name ဝင်ရောက်ပြီးပါပြီ';
  }

  @override
  String alreadyCheckedIn(String time) {
    return '$time တွင် ဝင်ရောက်ပြီးဖြစ်သည်';
  }

  @override
  String alreadyCheckedInGate(String time, String gate) {
    return '$time တွင် $gate မှ ဝင်ရောက်ပြီးဖြစ်သည်';
  }

  @override
  String checkInRefused(String status) {
    return 'ဝင်ရောက်မှု မမှတ်နိုင်ပါ — ဤလက်မှတ်သည် $status ဖြစ်သည်';
  }

  @override
  String get checkInNoConnection =>
      'ဝင်ရောက်မှု မမှတ်ရသေးပါ — ဆက်သွယ်မှု မရှိပါ။ ထပ်စမ်းပါ။';

  @override
  String get checkInClosed =>
      'ပွဲမတိုင်မီ တစ်ရက်အလိုမှ ဝင်ရောက်မှု မှတ်နိုင်သည်';

  @override
  String get checkInEnded => 'ဝင်ရောက်မှု မှတ်ချိန် ပြီးဆုံးသွားပါပြီ';

  @override
  String get call => 'ဖုန်းခေါ်မည်';

  @override
  String registeredOn(String date) {
    return '$date တွင် မှတ်ပုံတင်သည်';
  }

  @override
  String get checkInRefusedGeneric => 'ဤလက်မှတ်ကို ဝင်ရောက်မှု မမှတ်နိုင်ပါ';

  @override
  String get tabSeats => 'ထိုင်ခုံများ';

  @override
  String seatsSelected(int count, String countText) {
    return 'ခုံ $countText ခု ရွေးထားသည်';
  }

  @override
  String get clear => 'ရှင်းမည်';

  @override
  String get holdForGuests => 'ဧည့်သည်အတွက် ထိန်းထားမည်';

  @override
  String get holdLabelField => 'အမည်တပ်ရန် (ဥပမာ - ပံ့ပိုးသူ)';

  @override
  String get releaseSeats => 'ပြန်လွှတ်မည်';

  @override
  String releaseConfirm(int count, String countText) {
    return 'ခုံ $countText ခုကို ပြန်လည်ရောင်းချနိုင်အောင် လွှတ်မလား။';
  }

  @override
  String get issueGuestTickets => 'ဧည့်သည်လက်မှတ် ထုတ်ပေးမည်';

  @override
  String get guestNameField => 'ဧည့်သည်အမည်';

  @override
  String get guestPhoneField => 'ဧည့်သည်ဖုန်းနံပါတ်';

  @override
  String get guestLabelField => 'အမည်တပ်ရန် (မဖြည့်လည်းရသည်)';

  @override
  String get issueHelp =>
      'ဧည့်သည်သည် ဤနံပါတ်ဖြင့် ဝင်ပြီးနောက် Event 360 အက်ပ်တွင် လက်မှတ်များကို တွေ့ရမည်။ SMS မပို့ပါ။';

  @override
  String issueConfirmText(int count, String phone, String countText) {
    return 'ဧည့်သည်လက်မှတ် $countText စောင်ကို $phone သို့ ထုတ်ပေးမလား။';
  }

  @override
  String get seatsMixedHint =>
      'ရောင်းချနေသောခုံများသာ သို့မဟုတ် ထိန်းထားသောခုံများသာ ရွေးပါ';

  @override
  String get seatsNoTypeHint =>
      'ထိန်းထားသောခုံအချို့တွင် လက်မှတ်အမျိုးအစား မသတ်မှတ်ရသေးပါ';

  @override
  String get seatsTooMany => 'ခုံ 200 သို့မဟုတ် ထို့ထက်နည်းအောင် ရွေးပါ';

  @override
  String get seatsChanged =>
      'ခုံအချို့ ပြောင်းလဲသွားပါပြီ။ မြေပုံကို ပြန်လည်ပြင်ဆင်ထားသည်။';

  @override
  String heldLabel(String label) {
    return 'ထိန်းထားသည် - $label';
  }

  @override
  String get legendAvailable => 'ရောင်းချနေသည်';

  @override
  String get legendHeld => 'ဧည့်သည်အတွက် ထိန်းထား';

  @override
  String get legendSold => 'ရောင်းပြီး';

  @override
  String get legendGuest => 'ဧည့်သည်လက်မှတ်';

  @override
  String get guestList => 'ဧည့်သည်လက်မှတ်များ';

  @override
  String revokeGuestConfirm(String name, String seat) {
    return '$name ($seat) ၏ ဧည့်သည်လက်မှတ်ကို ရုပ်သိမ်းမလား။';
  }

  @override
  String get guestRevoked => 'ရုပ်သိမ်းပြီး';

  @override
  String get phoneInvalid => 'မြန်မာမိုဘိုင်းဖုန်းနံပါတ် ထည့်ပါ';

  @override
  String get viewOnlySeats =>
      'ခုံများကို ကြည့်ရှုနိုင်သော်လည်း မပြောင်းလဲနိုင်ပါ';

  @override
  String get seatsZoomHint => 'ခုံရွေးရန် ချဲ့ကြည့်ပါ';

  @override
  String get fieldRequired => 'လိုအပ်သည်';

  @override
  String get noGuestTickets => 'ဧည့်သည်လက်မှတ် မရှိသေးပါ';

  @override
  String get seatsViewMap => 'မြေပုံ';

  @override
  String seatsViewGuests(String count) {
    return 'ဧည့်သည်လက်မှတ် ($count)';
  }

  @override
  String get legendSelected => 'ရွေးထားသည်';

  @override
  String ticketsIssued(int count, String countText) {
    return 'ဧည့်သည်လက်မှတ် $countText စောင် ထုတ်ပေးပြီး';
  }

  @override
  String get tabSales => 'ရောင်းချမှု';

  @override
  String get paidOrders => 'ငွေပေးချေပြီး အော်ဒါများ';

  @override
  String get grossSales => 'စုစုပေါင်း ရောင်းရငွေ';

  @override
  String get grossCaption => 'ငွေပေးချေပြီး အော်ဒါများသာ၊ လျှော့စျေး နုတ်ပြီး';

  @override
  String get commission => 'ကော်မရှင်';

  @override
  String get netToYou => 'သင့်ထံ ရမည့်ငွေ';

  @override
  String refundedLine(String count, String amount) {
    return '$count · $amount';
  }

  @override
  String get refunded => 'ငွေပြန်အမ်းပြီး';

  @override
  String get noPaidTickets => 'ဤပွဲတွင် ငွေပေးဝယ်ရသော လက်မှတ် မရှိပါ';

  @override
  String nextPriceLine(String amount, String date) {
    return '$date တွင် စျေးနှုန်း $amount ဖြစ်မည်';
  }

  @override
  String soldOf(String sold, String quota) {
    return '$quota ထဲက $sold ရောင်းပြီး';
  }

  @override
  String get allOrders => 'အော်ဒါအားလုံး';

  @override
  String get orderSearchHint => 'အမည်၊ ဖုန်းအပြည့် သို့ အော်ဒါနံပါတ်';

  @override
  String get filterAll => 'အားလုံး';

  @override
  String get filterPaid => 'ငွေပေးချေပြီး';

  @override
  String get filterRefunded => 'ငွေပြန်အမ်းပြီး';

  @override
  String get filterPending => 'ငွေပေးချေရန် စောင့်နေ';

  @override
  String get filterIncomplete => 'မပြီးစီးသော';

  @override
  String orderNumber(String number) {
    return 'အော်ဒါ $number';
  }

  @override
  String get walkUp => 'ပွဲနေရာတွင် ဝယ်သူ';

  @override
  String get beingReviewed => 'စစ်ဆေးနေဆဲ';

  @override
  String get reviewNote =>
      'Event 360 က ဤငွေပေးချေမှုကို စစ်ဆေးနေပါသည်။ ဝယ်သူထံ ငွေပြန်ပေးရန် လိုအပ်ပါက ကျွန်ုပ်တို့ ပြန်အမ်းပေးပါမည်။';

  @override
  String holdUntil(String time) {
    return '$time တွင် သိမ်းထားချိန် ကုန်မည်';
  }

  @override
  String get ordersEmpty => 'အော်ဒါ မရှိသေးပါ';

  @override
  String get ordersNoMatch => 'ကိုက်ညီသော အော်ဒါ မရှိပါ';

  @override
  String get loadMoreFailed => 'ထပ်မံ မရယူနိုင်ပါ။ ထပ်ကြိုးစားရန် နှိပ်ပါ။';

  @override
  String orderCreated(String time) {
    return 'မှာယူချိန် $time';
  }

  @override
  String orderPaid(String time) {
    return 'ငွေပေးချေချိန် $time';
  }

  @override
  String get subtotal => 'ခွဲပေါင်း';

  @override
  String get discount => 'လျှော့စျေး';

  @override
  String discountPromo(String code) {
    return 'လျှော့စျေး ($code)';
  }

  @override
  String get discountGroup => 'အုပ်စုလျှော့စျေး';

  @override
  String get total => 'စုစုပေါင်း';

  @override
  String get payments => 'ငွေပေးချေမှုများ';

  @override
  String get refunds => 'ငွေပြန်အမ်းမှုများ';

  @override
  String get refundInProgress => 'ငွေပြန်အမ်းနေဆဲ';

  @override
  String get refundByHand => 'Event 360 က ကိုယ်တိုင် ပြန်အမ်းပေးနေပါသည်';

  @override
  String get refundDone => 'ငွေပြန်အမ်းပြီး';

  @override
  String get wholeOrderRefund =>
      'ငွေပြန်အမ်းခြင်းသည် အော်ဒါတစ်ခုလုံးအတွက်သာ ဖြစ်ပါသည်။';

  @override
  String ticketsCheckedIn(String inCount, String total) {
    return 'လက်မှတ် $total စောင်ထဲမှ $inCount စောင် ဝင်ပြီး';
  }

  @override
  String seatsLine(String seats) {
    return 'ခုံ: $seats';
  }

  @override
  String get salesViewSummary => 'အနှစ်ချုပ်';

  @override
  String get salesViewOrders => 'အော်ဒါများ';

  @override
  String get refreshFailed =>
      'ပြန်လည်မရယူနိုင်ပါ။ အရင်ရထားသော အချက်အလက်ကို ပြထားပါသည်။';

  @override
  String holdEnded(String time) {
    return '$time တွင် သိမ်းထားချိန် ကုန်သွားပြီ';
  }

  @override
  String get paymentCash => 'ငွေသား';

  @override
  String get paymentCard => 'ကတ်';

  @override
  String get payouts => 'ငွေထုတ်ပေးမှုများ';

  @override
  String get earned => 'ရရှိငွေ';

  @override
  String get paidOut => 'ထုတ်ပေးပြီးငွေ';

  @override
  String get owedToYou => 'သင့်ကို ပေးရန်ကျန်';

  @override
  String youOwe(String amount) {
    return 'သင်သည် Event 360 ကို $amount ပေးရန်ကျန်ပါသည်';
  }

  @override
  String get reconcileNote =>
      'ဤသည်မှာ အရောင်း အသေးစိတ်ဖြစ်ပါသည်။ စုစုပေါင်းများကို စာရင်းဇယားမှ ယူထားပါသည်။';

  @override
  String get byEvent => 'ပွဲအလိုက်';

  @override
  String get salesBeforeRefunds => 'ငွေပြန်မအမ်းမီ ရောင်းရငွေ';

  @override
  String get payoutHistory => 'ငွေထုတ်ပေးမှု မှတ်တမ်း';

  @override
  String get noPayouts => 'ငွေထုတ်ပေးမှု မရှိသေးပါ။';

  @override
  String get voided => 'ပယ်ဖျက်ပြီး';

  @override
  String get methodBANK => 'ဘဏ်လွှဲ';

  @override
  String get methodOTHER => 'အခြား';

  @override
  String get reference => 'ကိုးကားနံပါတ်';

  @override
  String get noSalesYet => 'ရောင်းရမှု မရှိသေးပါ';

  @override
  String get revenueCaption =>
      'လက်မှတ်ရောင်းရငွေသည် လျှော့စျေး မနုတ်မီ ငွေဖြစ်ပါသည်';

  @override
  String get refundedAmount => 'ပြန်အမ်းငွေ';

  @override
  String get discountsIncluded =>
      'ပေးထားသော လျှော့စျေး (ရောင်းရငွေထဲမှ နုတ်ပြီးသား)';

  @override
  String get balance => 'လက်ကျန်';

  @override
  String ticketCount(int count, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'လက်မှတ် $countText စောင်',
    );
    return '$_temp0';
  }

  @override
  String get sessionEnded => 'ကျေးဇူးပြု၍ ပြန်လည် ဝင်ပါ';

  @override
  String get noAccess => 'ဤအရာကို ကြည့်ခွင့် မရှိတော့ပါ';

  @override
  String get notAvailable => 'ဤအရာ မရှိတော့ပါ';

  @override
  String get ordersAndRegistrations => 'အော်ဒါနှင့် စာရင်းသွင်းမှုများ';

  @override
  String get promoCodeExists => 'ဤကုဒ်ကို ဤပွဲအတွက် အသုံးပြုပြီးသား ဖြစ်ပါသည်';

  @override
  String get issueShort => 'ထုတ်ပေးမည်';

  @override
  String get reasonSeatsNotAvailable => 'ဤခုံအချို့ မလွတ်တော့ပါ';

  @override
  String get reasonSeatsNotHeld =>
      'ဧည့်သည်များအတွက် ခုံများကို အရင် ထိန်းထားပါ';

  @override
  String get reasonNoSeatMap => 'ဤပွဲတွင် ခုံမြေပုံ မရှိပါ';

  @override
  String get reasonEventEnded => 'ဤပွဲ ပြီးဆုံးသွားပါပြီ';

  @override
  String get reasonGuestAlreadyCheckedIn => 'ဤဧည့်သည် ဝင်ပြီးသား ဖြစ်ပါသည်';

  @override
  String get reasonGuestAlreadyRevoked =>
      'ဤလက်မှတ်ကို ပယ်ဖျက်ပြီးသား ဖြစ်ပါသည်';

  @override
  String get reasonGuestTicketNotFound => 'ဧည့်သည်လက်မှတ် ရှာမတွေ့ပါ';

  @override
  String get reasonNotCheckedIn => 'ဤလက်မှတ်ကို ဝင်ရောက်မှု မမှတ်ရသေးပါ';

  @override
  String get somethingWentWrong => 'တစ်ခုခု မှားသွားပါသည်။ ထပ်ကြိုးစားပါ';

  @override
  String get promoPercentRange => 'ရာခိုင်နှုန်းသည် ၁ မှ ၁၀၀ ကြား ဖြစ်ရမည်';

  @override
  String get promoDatesOrder => 'ပြီးဆုံးချိန်သည် စတင်ချိန်ထက် နောက်ကျရမည်';

  @override
  String get announceNotPublished =>
      'ကြေညာချက်ကို ထုတ်ပြန်ပြီးသော ပွဲများအတွက်သာ ပို့နိုင်ပါသည်';

  @override
  String get announceDailyLimit =>
      'ပွဲတစ်ခုအတွက် တစ်ရက်လျှင် ကြေညာချက် ၃ ခုအထိသာ ပို့နိုင်ပါသည်';

  @override
  String get groupsTitle => 'အုပ်စုများ';

  @override
  String get groupsNone => 'အုပ်စု မရှိပါ';

  @override
  String get groupsAll => 'အုပ်စုအားလုံး';

  @override
  String get groupsByHand => 'လက်ဖြင့် သတ်မှတ်ထား';

  @override
  String get groupsChange => 'အုပ်စုများ ပြောင်းရန်';

  @override
  String get groupsReset => 'လက်မှတ်အမျိုးအစားအတိုင်းသို့ ပြန်ရန်';

  @override
  String get groupsSave => 'အုပ်စုများ သိမ်းရန်';

  @override
  String groupsPickerTitle(String name) {
    return '$name အတွက် အုပ်စုများ';
  }

  @override
  String get groupsPickerHint =>
      'ဤဧည့်သည် ပါဝင်သော အုပ်စုများကို အမှန်ခြစ်ပါ။ ဘာမျှ မရွေးပါက အုပ်စု မရှိပါ။';

  @override
  String get groupsNotEditable => 'ဤပွဲအတွက် အုပ်စုများကို ပြောင်း၍ မရတော့ပါ။';

  @override
  String get groupsGone =>
      'ထိုအုပ်စု မရှိတော့ပါ။ စာရင်းကို ပြန်လည်ရယူပြီးပါပြီ။';

  @override
  String groupsMovedOut(String group) {
    return '$group မှ ထွက်သွားပါပြီ';
  }

  @override
  String guestsCountGroup(String group, String inCount, String total) {
    return '$group — $total ဦးအနက် $inCount ဦး ဝင်ပြီး';
  }

  @override
  String get guestsDetailFailed =>
      'အုပ်စုများကို မရယူနိုင်ပါ။ ပြန်လည်ရယူသည်အထိ အုပ်စုအမည်များနှင့် စစ်ထုတ်မှုကို ဖျောက်ထားပါသည်။';

  @override
  String get communityTab => 'အသိုင်းအဝိုင်း';

  @override
  String get communitySettingsTitle => 'အသိုင်းအဝိုင်း ဆက်တင်များ';

  @override
  String get communityModeOptIn => 'တက်ရောက်သူစာရင်း — ဝင်ရောက်လိုသူများသာ';

  @override
  String get communityModeDefault =>
      'တက်ရောက်သူစာရင်း — မူလအတိုင်း စာရင်းသွင်းမည်';

  @override
  String get communityNeedsOn =>
      'လိုအပ်ချက်နှင့် အခွင့်အလမ်း ပို့စ်များ — ဖွင့်ထား';

  @override
  String get communityNeedsOff =>
      'လိုအပ်ချက်နှင့် အခွင့်အလမ်း ပို့စ်များ — ပိတ်ထား';

  @override
  String get communityCompaniesPublic => 'ကုမ္ပဏီများ — လူတိုင်း မြင်နိုင်သည်';

  @override
  String get communityCompaniesTicketHolders =>
      'ကုမ္ပဏီများ — လက်မှတ်ရှိသူများသာ';

  @override
  String get communityPortalNote => 'ဤဆက်တင်များကို Portal တွင် ပြောင်းပါသည်။';

  @override
  String get communityPeople => 'တက်ရောက်သူများ';

  @override
  String get communityPosts => 'ပို့စ်များ';

  @override
  String get communitySearchHint => 'အမည် သို့မဟုတ် ကုမ္ပဏီ';

  @override
  String get communityNoPeople => 'ကိုက်ညီသူ မရှိပါ။';

  @override
  String get communityEmptyPage =>
      'ဤစာမျက်နှာတွင် ဘာမျှ မရှိသေးပါ။ ဆက်ရှာရန် “ထပ်ပြရန်” ကို နှိပ်ပါ။';

  @override
  String get communityLoadMore => 'ထပ်ပြရန်';

  @override
  String get communityDefaultMark => 'မူလအတိုင်း စာရင်းသွင်းထား';

  @override
  String get communityNoName => 'အမည် မပြထားပါ';

  @override
  String get communityRemovedTag => 'ဖယ်ရှားထား';

  @override
  String get communityNotListed => 'စာရင်းတွင် မပါ';

  @override
  String get communityRestore => 'ပြန်ထည့်ခွင့်ပြုမည်';

  @override
  String get communityRemove => 'ဖယ်ရှားမည်';

  @override
  String get communityClose => 'ပိတ်ရန်';

  @override
  String get personRemove => 'စာရင်းမှ ဖယ်ရှားမည်';

  @override
  String get personRemoveConfirm => 'ဤသူကို စာရင်းမှ ဖယ်ရှားမလား။';

  @override
  String get personRemoveHint =>
      '၎င်းနှင့် ၎င်း၏ ပို့စ်များသည် လက်မှတ်ရှိသူများထံမှ ချက်ချင်းပျောက်သွားပြီး ပြန်မထည့်မချင်း ထပ်မံဝင်၍ မရပါ။';

  @override
  String get personRestoreHint =>
      'စာရင်းသို့ အလိုအလျောက် ပြန်မထည့်ပါ။ အလိုရှိလျှင် ကိုယ်တိုင် ပြန်ဝင်နိုင်ပါသည်။';

  @override
  String get personContacts => 'ပြရန်ရွေးထားသော ဆက်သွယ်ရန် အချက်အလက်များ';

  @override
  String get personNoContacts => 'ပြထားခြင်း မရှိပါ။';

  @override
  String get communityPostNeed => 'ရှာနေသည်';

  @override
  String get communityPostOffer => 'ပေးနိုင်သည်';

  @override
  String communityReportsN(int count) {
    return 'အစီရင်ခံချက် $count ခု';
  }

  @override
  String get communityPostByAuthor => 'ရေးသူက ဖျက်ထားသည်';

  @override
  String get communityRemovePost => 'ပို့စ် ဖယ်ရှားမည်';

  @override
  String get communityRemovePostConfirm =>
      'ဤပို့စ်ကို ဖယ်ရှားမလား။ လက်မှတ်ရှိသူများ မမြင်ရတော့ပါ။ ဤနေရာတွင် ပြန်ထည့်၍ မရပါ။';

  @override
  String get communityNoPosts => 'ပို့စ် မရှိပါ။';

  @override
  String get communityGone =>
      'ထိုအချက်အလက် မရှိတော့ပါ။ စာရင်းကို ပြန်လည်ရယူပြီးပါပြီ။';

  @override
  String get reasonViewLimit =>
      'ယနေ့ ပရိုဖိုင်များ အများအပြား ဖွင့်ကြည့်ပြီးပါပြီ။ မနက်ဖြန် ထပ်ကြိုးစားပါ။';

  @override
  String get tooManyRequests =>
      'တောင်းဆိုမှု များလွန်းပါသည်။ ခဏစောင့်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get reasonCommunityOff => 'ဤပွဲအတွက် အသိုင်းအဝိုင်းကို ပိတ်ထားပါသည်။';

  @override
  String get reasonCommunityClosed => 'ဤပွဲ၏ အသိုင်းအဝိုင်း ပိတ်သွားပါပြီ။';

  @override
  String get communityUnavailable => 'ဤပွဲအတွက် အသိုင်းအဝိုင်းကို မရနိုင်ပါ။';

  @override
  String get seatsViewDirect => 'တိုက်ရိုက်ရောင်းချမှု';

  @override
  String get directSaleRecord => 'တိုက်ရိုက်ရောင်းချမှု မှတ်တမ်းတင်မည်';

  @override
  String get directSaleHelp =>
      'Event 360 ပြင်ပတွင် ရောင်းချခဲ့သော ထိုင်ခုံ သို့မဟုတ် စားပွဲများအတွက် ဖြစ်ပါသည်။ ဝယ်သူသည် ဤနံပါတ်ဖြင့် ဝင်ပြီးနောက် Event 360 အက်ပ်တွင် လက်မှတ်များကို တွေ့ရမည်။ SMS မပို့ပါ။';

  @override
  String get buyerPhoneField => 'ဝယ်သူ ဖုန်းနံပါတ်';

  @override
  String get buyerNameField => 'ဝယ်သူ အမည် သို့မဟုတ် ကုမ္ပဏီ';

  @override
  String get amountPaidField => 'ပေးချေသော ငွေပမာဏ (ကျပ်)';

  @override
  String get amountInvalid => 'ငွေပမာဏကို ကျပ်ပြည့် (၀ နှင့်အထက်) ဖြင့် ထည့်ပါ';

  @override
  String get methodField => 'ပေးချေပုံ';

  @override
  String get dsMethodBANK_TRANSFER => 'ဘဏ်လွှဲ';

  @override
  String get dsMethodCASH => 'ငွေသား';

  @override
  String get dsMethodOTHER => 'အခြား';

  @override
  String get saleNoteField =>
      'မှတ်ချက် (မဖြည့်လည်းရသည်၊ ဥပမာ - ငွေတောင်းခံလွှာ နံပါတ်)';

  @override
  String get directCheck => 'ကြေးကို စစ်ဆေးမည်';

  @override
  String get directCheckTitle => 'မသိမ်းမီ စစ်ဆေးပါ';

  @override
  String get directListed => 'သတ်မှတ်ဈေး';

  @override
  String get directRate => 'ကြေးနှုန်း';

  @override
  String directRateValue(String rate) {
    return 'သတ်မှတ်ဈေး၏ $rate%';
  }

  @override
  String get directFee => 'Event 360 သို့ ကြေး';

  @override
  String get directNoFee => 'ဤရောင်းချမှုအတွက် ကြေး မရှိပါ';

  @override
  String get directAmountTyped => 'သင် မှတ်တမ်းတင်သော ပမာဏ';

  @override
  String get directFeeNote =>
      'ကြေးကို မှတ်တမ်းတင်သော ပမာဏမှမဟုတ်ဘဲ သတ်မှတ်ဈေးမှ တွက်ပါသည်။ Event 360 က သင့်ကို ပေးရန်ရှိသောငွေမှ ဖြတ်ယူပါမည်။';

  @override
  String get directSave => 'ရောင်းချမှုကို သိမ်းမည်';

  @override
  String get directBack => 'နောက်သို့';

  @override
  String get directFeeChanged =>
      'ကြေး ပြောင်းသွားပါပြီ။ ဘာမျှ မသိမ်းရသေးပါ။ ကြေးအသစ်ကို စစ်ပြီး ထပ်မံသိမ်းပါ။';

  @override
  String get directRecorded => 'ရောင်းချမှုကို သိမ်းပြီးပါပြီ';

  @override
  String get directEmpty => 'တိုက်ရိုက်ရောင်းချမှု မရှိသေးပါ';

  @override
  String get directCancelSale => 'ရောင်းချမှု ပယ်ဖျက်မည်';

  @override
  String get directKeepSale => 'ရောင်းချမှုကို ဆက်ထားမည်';

  @override
  String get directCancelAsk =>
      'ဤရောင်းချမှုကို ပယ်ဖျက်မလား။ လက်မှတ်များ သုံး၍မရတော့ပါ။ ထိုင်ခုံများကို ဘယ်လိုလုပ်မလဲ။';

  @override
  String get directBackOnSale => 'ထိုင်ခုံများကို ပြန်လည်ရောင်းချမည်';

  @override
  String get directKeepHold => 'ထိုင်ခုံများကို ကျွန်ုပ်အတွက် ဆက်ထိန်းထားမည်';

  @override
  String get directCancelDone => 'ရောင်းချမှုကို ပယ်ဖျက်ပြီးပါပြီ';

  @override
  String get directOutcomeOnSale => 'ထိုင်ခုံများ ပြန်ရောင်းနေသည်';

  @override
  String get directOutcomeOnHold => 'ထိုင်ခုံများ ထိန်းထားသည်';

  @override
  String directRecordedBy(String name) {
    return '$name က မှတ်တမ်းတင်သည်';
  }

  @override
  String directAmountLine(String amount) {
    return 'မှတ်တမ်းတင်ပမာဏ $amount';
  }

  @override
  String directFeeLine(String fee, String listed) {
    return 'သတ်မှတ်ဈေး $listed အပေါ် ကြေး $fee';
  }

  @override
  String tableName(String label) {
    return 'စားပွဲ $label';
  }

  @override
  String tablesAndPlacesSelected(
    int tables,
    String tablesText,
    int places,
    String placesText,
  ) {
    return 'စားပွဲ $tablesText လုံး · ခုံ $placesText ခု ရွေးထားသည်';
  }

  @override
  String tablesAndPlaces(
    int tables,
    String tablesText,
    int places,
    String placesText,
  ) {
    return 'စားပွဲ $tablesText လုံး · ခုံ $placesText ခု';
  }

  @override
  String directTableLine(String name, int places, String placesText) {
    return '$name (ခုံ $placesText ခု)';
  }

  @override
  String directSeatsLine(String name, int count, String numbers) {
    return '$name · ခုံ $numbers';
  }

  @override
  String get directSeatsTitle => 'ဤရောင်းချမှုပါ ခုံများ';

  @override
  String get revokeWholeTable => 'စားပွဲတစ်လုံးလုံး ပယ်ဖျက်မည်';

  @override
  String revokeWholeConfirm(String count, String table) {
    return '$table ၏ ဧည့်သည်လက်မှတ် $count စောင်လုံးကို ပယ်ဖျက်မလား။';
  }

  @override
  String get paidOutside => 'Event 360 ပြင်ပတွင် ပေးချေသည်';

  @override
  String paidOutsideLine(
    int count,
    String countText,
    int places,
    String placesText,
  ) {
    return 'ရောင်းချမှု $countText ခု · ခုံ $placesText ခု';
  }

  @override
  String get paidOutsideCaption =>
      'သင် မှတ်တမ်းတင်သော ပမာဏများ ဖြစ်ပါသည်။ ရောင်းရငွေ၊ ကော်မရှင် သို့မဟုတ် Event 360 က သင့်ကို ပေးရန်ရှိသောငွေတွင် မပါဝင်ပါ။';

  @override
  String tablesOf(String sold, String total) {
    return 'စားပွဲ $total လုံးအနက် $sold လုံး';
  }

  @override
  String get directFeesLabel => 'တိုက်ရိုက်ရောင်းချမှု ကြေးများ';

  @override
  String get receivedLabel => 'သင့်ထံမှ လက်ခံရရှိသော ငွေ';

  @override
  String get owesNote =>
      'နောက်ပိုင်း အွန်လိုင်းရောင်းရငွေဖြင့် အလိုအလျောက် ဖြတ်ပါမည်။';

  @override
  String get reasonWholeTable =>
      'စားပွဲကို တစ်လုံးလုံး ရောင်းပါသည်။ တစ်လုံးလုံးကို ရွေးပါ။';

  @override
  String get reasonTableInUse =>
      'ဤစားပွဲကို ထိန်းထားခြင်း သို့မဟုတ် ရောင်းပြီးဖြစ်သဖြင့် ယခု ပြောင်း၍ မရပါ။';

  @override
  String get reasonAlreadyCheckedIn =>
      'ဤရောင်းချမှု၏ လက်မှတ်ဖြင့် ဝင်ပြီးသူ ရှိနေပါပြီ။';

  @override
  String get reasonFeeChanged => 'ကြေး ပြောင်းသွားပါပြီ။ ထပ်မံစစ်ဆေးပါ။';

  @override
  String get reasonEventStarted =>
      'ဤပွဲ စတင်ပြီးဖြစ်သဖြင့် ဤရောင်းချမှုကို Event 360 ပံ့ပိုးကူညီရေးမှသာ ယခု ပယ်ဖျက်နိုင်ပါသည်။';

  @override
  String get reasonFeeNotPreviewed => 'မသိမ်းမီ ကြေးကို စစ်ဆေးပါ';

  @override
  String get reasonDirectChanged =>
      'ဤရောင်းချမှုကို အခြားသူက ပြောင်းလိုက်ပါပြီ။ ပြန်လည်ဖွင့်ပြီး ထပ်ကြိုးစားပါ။';

  @override
  String get reasonDirectNotFound => 'ဤရောင်းချမှုကို ရှာမတွေ့ပါ။';

  @override
  String get reasonUnknownSeat =>
      'ထိုခုံတစ်ခုသည် ဤပွဲ၏ ထိုင်ခုံမြေပုံတွင် မပါပါ။';

  @override
  String pricePerTable(String price) {
    return 'စားပွဲတစ်လုံးလျှင် $price';
  }

  @override
  String get reasonDirectCancelled => 'ဤရောင်းချမှုကို ပယ်ဖျက်ပြီးဖြစ်ပါသည်။';

  @override
  String get reasonSeatHasNoType =>
      'ထိုထိုင်ခုံအချို့တွင် လက်မှတ်အမျိုးအစား မသတ်မှတ်ရသေးပါ။';

  @override
  String get tableNotAvailable => 'ဤစားပွဲကို အပြည့်အစုံ မရနိုင်ပါ';

  @override
  String get directCancelAskPlain =>
      'ဤရောင်းချမှုကို ပယ်ဖျက်မလား။ လက်မှတ်များ သုံး၍မရတော့ပါ။';

  @override
  String shGuestOf(String host) {
    return '$host ၏ ဧည့်သည်';
  }

  @override
  String get tcPaymentToE360 => 'Event 360 သို့ ပေးချေသော ငွေ';
}
