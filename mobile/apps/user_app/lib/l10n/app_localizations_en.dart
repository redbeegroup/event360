// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Event 360';

  @override
  String get home => 'Home';

  @override
  String get explore => 'Explore';

  @override
  String get myTickets => 'My tickets';

  @override
  String get profile => 'Profile';

  @override
  String get tabDiscover => 'Discover';

  @override
  String get tabTickets => 'Tickets';

  @override
  String get tabAccount => 'Account';

  @override
  String get findThingsToDo => 'Find things to do';

  @override
  String inCity(String city) {
    return 'in $city';
  }

  @override
  String get inMyanmar => 'in Myanmar';

  @override
  String get popular => 'Popular';

  @override
  String get filters => 'Filters';

  @override
  String get reservedSeating => 'Reserved seating';

  @override
  String get switchLanguage => 'Switch language';

  @override
  String get searchHint => 'Search events';

  @override
  String get allCategories => 'All';

  @override
  String get upcoming => 'Upcoming events';

  @override
  String get freeEvents => 'Free events';

  @override
  String get seeAll => 'See all';

  @override
  String get noEvents => 'No events found.';

  @override
  String get loadError => 'Couldn\'t load. Check your connection.';

  @override
  String get retry => 'Retry';

  @override
  String get free => 'Free';

  @override
  String get freeTicketsAvailable => 'Free tickets available';

  @override
  String get soldOut => 'Sold out';

  @override
  String fromPrice(String price) {
    return 'From $price';
  }

  @override
  String mmk(String amount) {
    return '$amount MMK';
  }

  @override
  String get register => 'Register';

  @override
  String get registerFree => 'Register for free';

  @override
  String get quantity => 'Tickets';

  @override
  String perPersonLimit(int n) {
    return 'Up to $n per person';
  }

  @override
  String remaining(String n) {
    return '$n left';
  }

  @override
  String remainingTables(int count, String n) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$n tables left',
      one: '1 table left',
    );
    return '$_temp0';
  }

  @override
  String tableLimitOrder(String n) {
    return 'You can buy up to $n tables for this event';
  }

  @override
  String get waitlistNoTables => 'Waiting lists are not offered for tables';

  @override
  String get tickets => 'Tickets';

  @override
  String get about => 'About';

  @override
  String get organizer => 'Organizer';

  @override
  String get verified => 'Verified organizer';

  @override
  String get venue => 'Venue';

  @override
  String get formatOnline => 'Online';

  @override
  String get formatInPerson => 'In person';

  @override
  String get formatHybrid => 'In person + online';

  @override
  String get paidSoon => 'Paid tickets will be available soon.';

  @override
  String get signIn => 'Sign in';

  @override
  String get signInToRegister => 'Sign in with your phone number to register.';

  @override
  String get phoneNumber => 'Phone number';

  @override
  String get phoneHint => '09xxxxxxxxx';

  @override
  String get sendCode => 'Send code';

  @override
  String codeSentTo(String phone) {
    return 'Enter the 6-digit code sent to $phone';
  }

  @override
  String get code => 'Code';

  @override
  String get verify => 'Verify';

  @override
  String get changeNumber => 'Change number';

  @override
  String devCode(String code) {
    return 'Test environment code: $code';
  }

  @override
  String get invalidPhone => 'Enter a valid Myanmar mobile number (09…)';

  @override
  String get invalidCode => 'Enter the 6-digit code';

  @override
  String get tooManyCodes =>
      'Too many codes requested. Please wait a few minutes.';

  @override
  String get signOut => 'Sign out';

  @override
  String get language => 'Language';

  @override
  String signedInAs(String phone) {
    return 'Signed in as $phone';
  }

  @override
  String get notSignedIn => 'You are not signed in.';

  @override
  String get registered => 'You\'re registered! 🎉';

  @override
  String get viewTickets => 'View my tickets';

  @override
  String get showAtEntrance => 'Show this QR code at the entrance';

  @override
  String get offlineReady => 'Available offline';

  @override
  String get noTickets => 'No tickets yet. Find an event to join!';

  @override
  String get past => 'Past';

  @override
  String get upcomingTickets => 'Upcoming';

  @override
  String get ticketCancelled => 'This ticket is no longer valid';

  @override
  String get share => 'Share';

  @override
  String get freeOnly => 'Free only';

  @override
  String get city => 'City';

  @override
  String get anyCity => 'Any city';

  @override
  String get clearFilters => 'Clear';

  @override
  String get eventCancelled => 'This event has been cancelled';

  @override
  String get eventEnded => 'This event has ended';

  @override
  String get chooseLanguage => 'Choose your language';

  @override
  String get continueLabel => 'Continue';

  @override
  String get addToCalendar => 'Add to calendar';

  @override
  String get openInMaps => 'Open in Maps';

  @override
  String get schedule => 'Schedule';

  @override
  String get lineup => 'Lineup';

  @override
  String get gallery => 'Photos';

  @override
  String get practicalInfo => 'Practical info';

  @override
  String ageLimit(int n) {
    return 'Ages $n+';
  }

  @override
  String get dressCode => 'Dress code';

  @override
  String get languages => 'Language';

  @override
  String get parking => 'Parking';

  @override
  String get accessibility => 'Accessibility';

  @override
  String get whatToBring => 'What to bring';

  @override
  String get faq => 'FAQ';

  @override
  String get terms => 'Terms & conditions';

  @override
  String get refundPolicy => 'Refund policy';

  @override
  String get directions => 'Getting there';

  @override
  String get viewOrganizer => 'View organizer';

  @override
  String get organizerEvents => 'Upcoming events';

  @override
  String get website => 'Website';

  @override
  String get facebook => 'Facebook';

  @override
  String get contact => 'Contact';

  @override
  String get noUpcomingEvents => 'No upcoming events right now.';

  @override
  String get watch => 'Watch';

  @override
  String get liveNow => 'LIVE';

  @override
  String get watchLive => 'Watch live';

  @override
  String get recordingsTitle => 'Recordings';

  @override
  String startsAtTime(String time) {
    return 'Starts $time';
  }

  @override
  String availableUntil(String date) {
    return 'Available until $date';
  }

  @override
  String get needTicketToWatch => 'Register for this event to watch.';

  @override
  String get notLiveNow => 'This stream is not live right now.';

  @override
  String get otherDevice =>
      'You started watching on another device, so playback here stopped.';

  @override
  String get videoError =>
      'The video could not be played. Check your connection and try again.';

  @override
  String get liveEnded =>
      'The live stream has ended. A recording may be available soon.';

  @override
  String get getTickets => 'Get tickets';

  @override
  String get checkout => 'Checkout';

  @override
  String get total => 'Total';

  @override
  String get payWith => 'Pay with';

  @override
  String payNow(String amount) {
    return 'Pay $amount';
  }

  @override
  String holdExpiresIn(String time) {
    return 'Tickets held for $time';
  }

  @override
  String get waitingForPayment => 'Waiting for your payment…';

  @override
  String get waitingHint =>
      'Finish paying in your wallet app, then come back here. This page updates by itself.';

  @override
  String get openWalletAgain => 'Open payment page again';

  @override
  String get scanToPay => 'Scan this QR with your wallet app';

  @override
  String get paymentReceived => 'Payment received. Your tickets are ready.';

  @override
  String get holdExpired =>
      'The hold expired before payment arrived. If you paid, you will be refunded or get your tickets shortly.';

  @override
  String get startAgain => 'Start again';

  @override
  String get cancelOrder => 'Cancel order';

  @override
  String get orderCancelled => 'Order cancelled.';

  @override
  String get paymentNotAvailable => 'No payment method is available right now.';

  @override
  String get continuePayment => 'Continue payment';

  @override
  String get pendingPayments => 'Awaiting payment';

  @override
  String get ticketRefunded => 'This ticket was refunded.';

  @override
  String get choosePayment => 'Choose how to pay';

  @override
  String orderSummary(String qty, String name) {
    return '$qty × $name';
  }

  @override
  String get notifications => 'Notifications';

  @override
  String get markAllRead => 'Mark all read';

  @override
  String get noNotifications =>
      'No notifications yet. Ticket updates, reminders and organizer announcements will appear here.';

  @override
  String get promoCode => 'Promo code';

  @override
  String get apply => 'Apply';

  @override
  String get addPromoCode => 'Add promo code';

  @override
  String get removePromo => 'Remove';

  @override
  String get promoInvalid => 'This code is not valid';

  @override
  String get promoUsedUp => 'This code has been used up';

  @override
  String get promoExpired => 'This code has expired';

  @override
  String get promoNotStarted => 'This code is not active yet';

  @override
  String get promoNotApplicable => 'This code does not apply to these tickets';

  @override
  String priceRisesTo(String price, String date) {
    return 'Price rises to $price on $date';
  }

  @override
  String groupDiscountLine(String amount) {
    return 'Group discount −$amount';
  }

  @override
  String groupDiscountHint(int n, String percent) {
    return 'Buy $n+ tickets to save $percent%';
  }

  @override
  String get promoLostToGroup =>
      'Your code isn\'t applied — the group discount is bigger';

  @override
  String get promoChecking => 'Checking your code…';

  @override
  String promoApplied(String amount) {
    return 'Code applied: $amount off';
  }

  @override
  String get discount => 'Discount';

  @override
  String get transferTicket => 'Send to someone';

  @override
  String get transferHint =>
      'Enter the Myanmar phone number of the person who will use this ticket. Your QR stops working and they will find the ticket in the app after signing in with that number.';

  @override
  String get send => 'Send';

  @override
  String get cancel => 'Cancel';

  @override
  String get eventGuide => 'Event guide';

  @override
  String get happeningToday => 'Happening today';

  @override
  String get openGuide => 'Open your guide';

  @override
  String todayMore(int count, String n) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '+$n more',
    );
    return '$_temp0';
  }

  @override
  String get checkedIn => 'Checked in';

  @override
  String checkedInAt(String time) {
    return 'Checked in at $time';
  }

  @override
  String get ticketUsed => 'This ticket has been used to enter';

  @override
  String get ticketStatusCancelled => 'Cancelled';

  @override
  String get ticketStatusRefunded => 'Refunded';

  @override
  String transferDone(String phone) {
    return 'Ticket sent to $phone';
  }

  @override
  String get chooseSeats => 'Choose seats';

  @override
  String get seatPickerTitle => 'Choose your seats';

  @override
  String get standingTickets => 'Standing tickets';

  @override
  String get chooseTicketKind => 'Choose ticket type';

  @override
  String get tapSeatHint => 'Tap a seat to select it';

  @override
  String get zoomToPick => 'Zoom in to pick seats, or tap a section';

  @override
  String get bestAvailable => 'Best available';

  @override
  String get bestAvailableHint =>
      'We\'ll pick the best seats together that are still free.';

  @override
  String get findSeats => 'Find seats';

  @override
  String get ticketTypeLabel => 'Ticket type';

  @override
  String seatLimit(int n) {
    return 'You can choose up to $n seats';
  }

  @override
  String seatsJustTaken(String seats) {
    return 'Just taken: $seats. They were removed from your choice. Pick others to continue.';
  }

  @override
  String get seatNotAvailable => 'That seat isn\'t available';

  @override
  String seatsChosen(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n seats',
      one: '1 seat',
    );
    return '$_temp0';
  }

  @override
  String moreSeats(int n) {
    return '+$n more';
  }

  @override
  String get legendYours => 'Yours';

  @override
  String get legendTaken => 'Taken';

  @override
  String get legendWheelchair => 'Wheelchair space';

  @override
  String get legendRestricted => 'Restricted view';

  @override
  String get complimentary => 'Complimentary';

  @override
  String complimentaryLabel(String label) {
    return 'Complimentary · $label';
  }

  @override
  String get cancelTicket => 'Cancel ticket';

  @override
  String get cancelTicketTitle => 'Cancel this ticket?';

  @override
  String get cancelTicketBody =>
      'Your seat goes back on sale. This can\'t be undone.';

  @override
  String get keepTicket => 'Keep ticket';

  @override
  String get ticketCancelledDone => 'Ticket cancelled';

  @override
  String get joinWaitlist => 'Join waitlist';

  @override
  String get waitlistSheetTitle => 'Join the waitlist';

  @override
  String get waitlistHint =>
      'If tickets come back we\'ll tell you, and you\'ll have 30 minutes to buy them.';

  @override
  String get waitlistJoinAction => 'Join the line';

  @override
  String waitlistPosition(int n) {
    return 'You\'re #$n in line';
  }

  @override
  String get leaveWaitlist => 'Leave';

  @override
  String get waitlistLeft => 'You left the waitlist';

  @override
  String get waitlistOfferedInline => 'Tickets are reserved for you';

  @override
  String get buyNow => 'Buy now';

  @override
  String offerBanner(String time) {
    return 'Tickets are waiting for you — $time left';
  }

  @override
  String get offerSheetTitle => 'Your reserved tickets';

  @override
  String offerSheetHint(int n, String time) {
    return 'You can buy up to $n now · $time left';
  }

  @override
  String get offerEnded => 'This offer has ended';

  @override
  String get reservedForYou => 'Reserved for you';

  @override
  String reservedForYouLeft(String time) {
    return 'Reserved for you · $time left';
  }

  @override
  String get waitlistClosed => 'The waitlist is closed';

  @override
  String get waitlistPaused =>
      'The waitlist is paused while the event is being reviewed';

  @override
  String get waitlistAlreadyIn => 'You are already on this waitlist';

  @override
  String get waitlistNotSoldOut =>
      'These tickets are not sold out: you can buy them now';

  @override
  String get waitlistLimit =>
      'You have reached the per-person ticket limit for this type';

  @override
  String get offerClosed => 'This offer is no longer open';

  @override
  String get waitlistNotIn => 'You are not on this waitlist';

  @override
  String get waitlistGenericError => 'Something went wrong. Please try again.';

  @override
  String get waitlistCheckoutPending =>
      'Finish or cancel the checkout from your waitlist offer first';

  @override
  String get offerTotalEstimate => 'Estimated total';

  @override
  String get overview => 'Overview';

  @override
  String get goodToKnow => 'Good to know';

  @override
  String get readMore => 'Read more';

  @override
  String get continueToPayment => 'Continue to payment';

  @override
  String byOrganizer(String name) {
    return 'By $name';
  }

  @override
  String get priceRiseSoon => 'Price rises soon';

  @override
  String priceRiseCard(String type, String price, String date) {
    return '$type goes to $price on $date';
  }

  @override
  String get groupDiscountTitle => 'Group discount';

  @override
  String groupTierLine(int n, String percent) {
    return '$n+ tickets: $percent% off';
  }

  @override
  String ticketsTotal(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n tickets',
      one: '1 ticket',
    );
    return '$_temp0 · Total';
  }

  @override
  String fewerTickets(String type) {
    return 'One fewer $type ticket';
  }

  @override
  String moreTickets(String type) {
    return 'One more $type ticket';
  }

  @override
  String get ticketDate => 'Date';

  @override
  String get ticketTime => 'Time';

  @override
  String get ticketSeatLabel => 'Seat';

  @override
  String get ticketKind => 'Ticket';

  @override
  String get getDirections => 'Directions';

  @override
  String get openFailed => 'Couldn\'t open that. Try again.';

  @override
  String guideStartsInDays(int count, String n) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$n days',
      one: '1 day',
    );
    return 'Starts in $_temp0';
  }

  @override
  String guideStartsInHours(int count, String n) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$n hours',
      one: '1 hour',
    );
    return 'Starts in $_temp0';
  }

  @override
  String guideStartsInMinutes(int count, String n) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$n minutes',
      one: '1 minute',
    );
    return 'Starts in $_temp0';
  }

  @override
  String get guideOnNow => 'On now';

  @override
  String get guideEnded => 'Ended';

  @override
  String get guideCancelled => 'This event was cancelled';

  @override
  String get yourTickets => 'Your tickets';

  @override
  String get showTicket => 'Show ticket';

  @override
  String get nowTitle => 'Now';

  @override
  String get nextTitle => 'Next';

  @override
  String get fullSchedule => 'Full schedule';

  @override
  String get announcements => 'Announcements';

  @override
  String get guideThanks => 'Thank you for coming';

  @override
  String savedCopy(String time) {
    return 'Saved copy · updated $time. Newer announcements may exist.';
  }

  @override
  String get neverSaved => 'Connect once to save this event for offline use.';

  @override
  String get needsConnection => 'Needs a connection';

  @override
  String get guideGone => 'This event is no longer available';

  @override
  String get guideStreamNotStarted => 'Stream not started yet';

  @override
  String get searchThisEvent => 'Search this event';

  @override
  String get searchEventHint => 'Sessions, line-up, questions';

  @override
  String searchNoResults(String query) {
    return 'Nothing found for “$query”';
  }

  @override
  String get ticketsUpdating => 'Updating…';

  @override
  String get myProgramme => 'My programme';

  @override
  String get allSessions => 'All sessions';

  @override
  String doorsAt(String time) {
    return 'Doors $time';
  }

  @override
  String get whatToWear => 'What to wear';

  @override
  String get speakers => 'Speakers';

  @override
  String get programmeTitle => 'Programme';

  @override
  String get fullProgramme => 'Full programme';

  @override
  String get sessionFor => 'For';

  @override
  String get sessionNote => 'Note';

  @override
  String get programmeNothingMine => 'Nothing for you on this day.';

  @override
  String get programmeNothing => 'No sessions on this day.';

  @override
  String get sessionGone => 'This session is no longer on the programme.';

  @override
  String get performerSessions => 'Sessions';

  @override
  String get infoTitle => 'Info';

  @override
  String get emergency => 'Emergency';

  @override
  String get eventTeam => 'Event team';

  @override
  String get searchDayNotes => 'Day introductions';

  @override
  String get searchGroups => 'Groups';

  @override
  String infoCallNumber(String number) {
    return 'Call $number';
  }

  @override
  String get myProfile => 'My profile';

  @override
  String get myProfileHint => 'What other attendees can see about you';

  @override
  String get profileIntro =>
      'Other attendees see only what you tick. Your account\'s phone number is never shown. A contact number you add and tick is.';

  @override
  String get profileName => 'Name';

  @override
  String get profileNameHelp =>
      'Shown on attendee lists. Organizers see it too.';

  @override
  String get profileNameRequired => 'Enter your name.';

  @override
  String get profileNamePhone => 'Use a name, not a phone number.';

  @override
  String get profileNameLong => 'At most 60 characters.';

  @override
  String get profileCompany => 'Company';

  @override
  String get profileJobTitle => 'Job title';

  @override
  String get profileHeadline => 'A short line about you';

  @override
  String get profileShowThis => 'Show to other attendees';

  @override
  String get profilePhoto => 'Photo';

  @override
  String get profilePhotoChoose => 'Choose a photo';

  @override
  String get profilePhotoChange => 'Change photo';

  @override
  String get profilePhotoRemove => 'Remove photo';

  @override
  String get profilePhotoTooBig =>
      'That photo is over 5 MB. Choose a smaller one.';

  @override
  String get profilePhotoBadType =>
      'Only JPEG, PNG or WebP photos can be used.';

  @override
  String get profilePhotoFailed => 'The photo could not be uploaded.';

  @override
  String get profileContacts => 'Ways to reach you';

  @override
  String get profileContactsHint =>
      'Up to 3. Other attendees use them outside the app.';

  @override
  String get contactEmail => 'Email';

  @override
  String get contactPhone => 'Phone';

  @override
  String get contactLink => 'Link';

  @override
  String get contactValueEmail => 'Email address';

  @override
  String get contactValuePhone => 'Phone number (your own, to be shown)';

  @override
  String get contactValueLink => 'Web link, starting with https://';

  @override
  String get contactLabel => 'Label (optional)';

  @override
  String get contactAdd => 'Add a contact';

  @override
  String get contactRemove => 'Remove this contact';

  @override
  String get contactBad => 'Check this contact detail.';

  @override
  String get profileSave => 'Save';

  @override
  String get profileSaved => 'Saved';

  @override
  String get profileSaveFailed =>
      'Couldn\'t save. Check your connection and try again.';

  @override
  String get profileDelete => 'Delete my profile';

  @override
  String get profileDeleteAsk => 'Delete your profile?';

  @override
  String get profileDeleteBody =>
      'You will be removed from every attendee list and your posts will go. Your name stays on your account.';

  @override
  String get profileDeleteYes => 'Delete profile';

  @override
  String get profileListedHeading => 'Where you are listed';

  @override
  String get communityTitle => 'Community';

  @override
  String get communityAttendees => 'Who\'s attending';

  @override
  String communityAttendeesCount(String count) {
    return 'Who\'s attending ($count)';
  }

  @override
  String get communityConnect => 'Connect to see this';

  @override
  String get communityTryAgain =>
      'That didn\'t work. Check your connection and try again.';

  @override
  String get communityJoin => 'Join the list';

  @override
  String get communityJoinBody =>
      'Let other attendees find you. You choose what they see.';

  @override
  String get communityListed => 'You are listed';

  @override
  String get communityListedByName => 'You are listed by name';

  @override
  String get communityHideMe => 'Hide me';

  @override
  String get communityRemoved => 'The organizer removed you from this list.';

  @override
  String get communityClosed => 'This list has closed.';

  @override
  String get communityYou => 'You';

  @override
  String get joinShows => 'Other attendees will see';

  @override
  String get joinNameOnly => 'Only your name. You can add more in My profile.';

  @override
  String get joinEditProfile => 'Edit my profile';

  @override
  String get joinNameNeeded =>
      'Add your name first. It is shown on the attendee list.';

  @override
  String get joinSaveAndJoin => 'Save name and join';

  @override
  String get joinYourPhoto => 'Your photo';

  @override
  String get attendeesSearch => 'Search by name or company';

  @override
  String get attendeesEmpty => 'No one is on the list yet.';

  @override
  String attendeesNoMatch(String q) {
    return 'No one matches \"$q\".';
  }

  @override
  String get attendeesMore => 'Show more';

  @override
  String personNoDetails(String name) {
    return '$name has not added any details.';
  }

  @override
  String get personContact => 'Contact';

  @override
  String get personGone => 'This person is no longer on the list.';

  @override
  String get listedNotice =>
      'This event lists attendees by name to other attendees. You can hide yourself at any time.';

  @override
  String get profileDeleted => 'Your profile was deleted.';

  @override
  String get profileNameChars =>
      'This name has characters that cannot be used.';

  @override
  String get profileSaveRejected =>
      'Some details were not accepted. Check them and try again.';

  @override
  String get communityCompanies => 'Companies';

  @override
  String communityCompaniesCount(String count) {
    return 'Companies ($count)';
  }

  @override
  String get communityNeeds => 'Needs and leads';

  @override
  String communityNeedsCount(String count) {
    return 'Needs and leads ($count)';
  }

  @override
  String get companiesAll => 'All';

  @override
  String get companyWebsite => 'Visit website';

  @override
  String get companyGone => 'This company is no longer listed.';

  @override
  String get needsLooking => 'Looking for';

  @override
  String get needsOffering => 'Offering';

  @override
  String get needsEmptyLooking => 'No one is looking for anything yet.';

  @override
  String get needsEmptyOffering => 'No one is offering anything yet.';

  @override
  String get needsPost => 'Post';

  @override
  String get needsJoinFirst =>
      'Join the attendee list to post. Your name is shown with your post.';

  @override
  String get needsClosed => 'Posting has closed for this event.';

  @override
  String get needsOff => 'Needs and leads is not available for this event.';

  @override
  String get postSheetTitle => 'New post';

  @override
  String get postHintNeed => 'What are you looking for?';

  @override
  String get postHintOffer => 'What can you offer?';

  @override
  String postCounter(String used, String max) {
    return '$used/$max';
  }

  @override
  String get postLimit => 'You have 5 open posts. Delete one to post again.';

  @override
  String get postRateLimit =>
      'You are posting too fast. Wait a minute and try again.';

  @override
  String get postBodyBad => 'Write between 1 and 280 characters.';

  @override
  String get postJoinFirst => 'Join the attendee list first, then post.';

  @override
  String get postDelete => 'Delete';

  @override
  String get postDeleteFailed =>
      'The post could not be deleted. It is back in the list.';

  @override
  String get postReport => 'Report';

  @override
  String get postReported => 'Reported';

  @override
  String get postReportTitle => 'Report this post?';

  @override
  String get postReportBody => 'The organizer will look at it.';

  @override
  String get postReportReason => 'Reason (optional)';

  @override
  String get postReportDone =>
      'Thank you. The organizer will review this post.';

  @override
  String get postAlreadyReported => 'You already reported this post.';

  @override
  String get postGone => 'That post is gone.';

  @override
  String get communityPostLimitDay =>
      'You\'ve reached today\'s posting limit for this event.';

  @override
  String get communityViewLimit =>
      'You\'ve viewed a lot of profiles today. Try again tomorrow.';

  @override
  String get communityTooMany => 'Too many requests. Try again in a moment.';

  @override
  String get communityPostsHidden => 'Hiding yourself also hides your posts.';

  @override
  String get profileShownEverywhere =>
      'Shown at every event where you are listed.';

  @override
  String get profilePhotoVisibleNow =>
      'A new photo is visible to others as soon as it uploads.';

  @override
  String get contactLinkBad =>
      'Enter a web address, for example https://example.com';

  @override
  String tableName(String label) {
    return 'Table $label';
  }

  @override
  String tableLine(String table, int places, String price) {
    return '$table · $places places · $price';
  }

  @override
  String tablesChosen(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n tables',
      one: '1 table',
    );
    return '$_temp0';
  }

  @override
  String tableLimit(int n) {
    return 'You can choose up to $n tables';
  }

  @override
  String tablesAndPlaces(int tables, int places) {
    String _temp0 = intl.Intl.pluralLogic(
      tables,
      locale: localeName,
      other: '$tables tables',
      one: '1 table',
    );
    String _temp1 = intl.Intl.pluralLogic(
      places,
      locale: localeName,
      other: '$places places',
      one: '1 place',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get wholeTableOnly =>
      'A table is sold whole. Pick the whole table to continue.';

  @override
  String get wholeTableTicket => 'Whole table';

  @override
  String wholeTablePrice(String price) {
    return 'Whole table · $price';
  }

  @override
  String get perTable => 'per table';

  @override
  String get tablesQuantityLabel => 'Tables';

  @override
  String pricePerTable(String price) {
    return '$price per table';
  }

  @override
  String tablesFrom(String price) {
    return 'Tables from $price';
  }

  @override
  String shYourPlaces(String sent, String total) {
    return 'Your places · $sent of $total sent';
  }

  @override
  String get shMyPlaces => 'My places';

  @override
  String shFromHost(String host) {
    return 'From $host\'s places';
  }

  @override
  String get shSendPlaces => 'Send places';

  @override
  String get shStateNotSent => 'Not sent';

  @override
  String get shStateSent => 'Sent';

  @override
  String get shStateOpened => 'Opened';

  @override
  String get shStateArrived => 'Arrived';

  @override
  String get shStateGivenAway => 'Given away';

  @override
  String shPlaceNumber(String n) {
    return 'Place $n';
  }

  @override
  String get shTakeBack => 'Take back';

  @override
  String get shTakeBackTitle => 'Take this place back?';

  @override
  String get shTakeBackBody =>
      'Your guest will no longer be able to use it. You can send it to someone else afterwards.';

  @override
  String get shSendElse => 'Send to someone else';

  @override
  String get shSendElseBody => 'Your current guest will lose this place.';

  @override
  String get shGiveAway => 'Give away fully';

  @override
  String get shGiveAwayTitle => 'Give this place away fully?';

  @override
  String get shGiveAwayBody =>
      'It will belong to your guest for good. You won\'t be able to take it back, and it will no longer be yours to send. This can\'t be undone.';

  @override
  String get shGiveAwayConfirm => 'Give away';

  @override
  String get shNameOptional => 'Name (optional)';

  @override
  String get shPasteNumbers => 'Paste numbers';

  @override
  String get shPasteTitle => 'Paste phone numbers';

  @override
  String get shPasteHint => 'One number per line, or separated by commas';

  @override
  String get shPasteApply => 'Fill the rows';

  @override
  String get shChoosePlaces => 'Choose the places to send';

  @override
  String get shGuestsHeading => 'Who gets each place';

  @override
  String shAlsoText(String n) {
    return 'Also text guests who don\'t have the app ($n left today)';
  }

  @override
  String get shSentTitle => 'Places sent';

  @override
  String get shSentBody =>
      'Share a message so your guests know where to find their places.';

  @override
  String get shShareMessage => 'Share message';

  @override
  String get shClose => 'Close';

  @override
  String shTableSemantics(String label, String n) {
    return 'Table $label, $n places';
  }

  @override
  String get shNoPlaces => 'You have no places to show for this event.';

  @override
  String get shTakenBack => 'Place taken back';

  @override
  String get shSentElse => 'Place sent';

  @override
  String get shGivenAway => 'Place given away';

  @override
  String get shErrInvalidPhone =>
      'Check the phone number. It should be a Myanmar mobile number starting with 09.';

  @override
  String get shErrOwnNumber =>
      'That\'s your own number. Enter your guest\'s number.';

  @override
  String get shErrDuplicate =>
      'A place was listed twice. Each place can be sent once.';

  @override
  String get shErrNotFound =>
      'We couldn\'t find that place. Refresh and try again.';

  @override
  String get shErrNotSendable => 'This place can\'t be sent right now.';

  @override
  String get shErrChanged =>
      'This place just changed. Refresh to see where it stands now.';

  @override
  String get shErrEnded =>
      'This event has ended, so places can no longer be changed.';

  @override
  String get shErrCheckedIn =>
      'This guest has already arrived, so the place can\'t be taken back or changed.';

  @override
  String get shErrHosted =>
      'This place was sent to you, so it can\'t be passed on or cancelled.';

  @override
  String get shErrGuestTicket =>
      'Complimentary tickets can\'t be given away fully.';

  @override
  String get shErrTransfersOff =>
      'The organizer has turned off passing tickets on, so this place can\'t be given away.';

  @override
  String get shErrCutoff =>
      'It\'s too close to the event to give this place away.';

  @override
  String get shErrTransferLimit =>
      'This ticket has already been passed on as many times as allowed.';

  @override
  String get shErrSame => 'This place is already with that number';

  @override
  String get shErrPlacesLimit =>
      'You\'ve reached today\'s limit for sending places. Try again tomorrow.';

  @override
  String get shErrTextsLimit =>
      'You\'ve used today\'s text messages. Untick the text option, or try again tomorrow.';

  @override
  String get shErrFailed => 'That didn\'t work. Try again.';

  @override
  String get shAlsoTextNone => 'No texts left today. Try again tomorrow.';

  @override
  String shPasteLeftOut(String n) {
    return '$n left out (no empty row). Tick more places and paste again.';
  }

  @override
  String get shPlacesLoadFailed => 'Couldn\'t load your places.';

  @override
  String get shErrTooQuick =>
      'You\'re doing that too quickly. Wait a minute and try again.';

  @override
  String get shErrNameLooksPhone => 'A name can\'t contain a phone number';

  @override
  String get shErrCheckDetails => 'Check the details and try again';

  @override
  String get shErrSendFailed => 'Couldn\'t send — try again';

  @override
  String get shErrActionFailed => 'Couldn\'t do that — try again';

  @override
  String get shErrOtherNumber =>
      'That isn\'t the number this place was sent to';

  @override
  String get shKeepOne => 'Keep a place for yourself — leave it unticked';

  @override
  String get shSendAllBody =>
      'You\'re sending all your places. You won\'t have a ticket for yourself.';

  @override
  String get shSendAnyway => 'Send anyway';

  @override
  String shTableSemanticsYours(String label, String n, String yours) {
    return 'Table $label, $n places, $yours yours';
  }

  @override
  String get shChangeName => 'Change name';

  @override
  String get shChangeNameBody =>
      'Type the guest\'s number again and the new name. Your guest isn\'t told.';

  @override
  String get shNameChanged => 'Name changed';

  @override
  String get shPlacesNeedConnection => 'Your places need a connection';

  @override
  String get shFromYourHost => 'From your host\'s places';

  @override
  String shAlsoTextSelected(String n) {
    return 'Also text guests who don\'t have the app ($n of the selected places can still get a text)';
  }

  @override
  String get shAlsoTextNoneHere => 'No texts left for the selected places';

  @override
  String get shAlsoTextNoneThis => 'No texts left for this place';

  @override
  String get shNoPlacesForEvent => 'You have no places for this event';

  @override
  String shMessage(String event, String link) {
    return 'I\'ve sent you a place for $event on Event 360. Get the app and sign in with THIS phone number to see your ticket: $link';
  }

  @override
  String tcChangesClose(String when) {
    return 'Changes close $when';
  }

  @override
  String get tcChangesClosed =>
      'Taking back and sending to someone else are closed. You can still send places you haven\'t sent, change a guest\'s name or give a place away.';

  @override
  String get tcErrChangesClosed =>
      'Changes to sent places are closed for this event.';
}
