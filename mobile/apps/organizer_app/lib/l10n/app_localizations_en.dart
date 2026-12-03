// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Event 360 Organizer';

  @override
  String get signInTitle => 'Sign in with your organizer account';

  @override
  String get email => 'Email';

  @override
  String get password => 'Password';

  @override
  String get signIn => 'Sign in';

  @override
  String get signOut => 'Sign out';

  @override
  String get notOrganizer =>
      'This account is not part of any organization. Ask your organization owner to invite you in the portal.';

  @override
  String get events => 'Events';

  @override
  String get upcoming => 'Upcoming';

  @override
  String get past => 'Past';

  @override
  String get noEvents => 'No events yet. Create events in the portal.';

  @override
  String get liveNow => 'Live now';

  @override
  String get loadError => 'Couldn\'t load. Check your connection.';

  @override
  String get retry => 'Retry';

  @override
  String get organization => 'Organization';

  @override
  String get status_DRAFT => 'Draft';

  @override
  String get status_SUBMITTED => 'In review';

  @override
  String get status_PUBLISHED => 'Published';

  @override
  String get status_ONGOING => 'Ongoing';

  @override
  String get status_COMPLETED => 'Completed';

  @override
  String get status_CANCELLED => 'Cancelled';

  @override
  String get status_REJECTED => 'Rejected';

  @override
  String get orderStatus_PENDING_PAYMENT => 'Awaiting payment';

  @override
  String get orderStatus_PAID => 'Paid';

  @override
  String get orderStatus_CONFIRMED => 'Confirmed';

  @override
  String get orderStatus_EXPIRED => 'Expired';

  @override
  String get orderStatus_CANCELLED => 'Cancelled';

  @override
  String get orderStatus_REFUNDED => 'Refunded';

  @override
  String get orderStatus_FAILED => 'Failed';

  @override
  String get tabOverview => 'Overview';

  @override
  String get tabDoor => 'Door';

  @override
  String get tabAnnounce => 'Announce';

  @override
  String get tabPromos => 'Promos';

  @override
  String get ticketsSold => 'Tickets sold';

  @override
  String get revenue => 'Revenue';

  @override
  String get checkedIn => 'Checked in';

  @override
  String get orders => 'Orders';

  @override
  String get pageViews => 'Page views';

  @override
  String get discounts => 'Discounts';

  @override
  String get byTicketType => 'By ticket type';

  @override
  String get seatsTitle => 'Seats';

  @override
  String get seatsAvailable => 'Available';

  @override
  String get seatsHeld => 'Held at checkout';

  @override
  String get seatsGuest => 'Held for guests';

  @override
  String get seatsSold => 'Sold';

  @override
  String get seatsComp => 'Guest tickets';

  @override
  String get seatsOffered => 'Waitlist offers';

  @override
  String get waitlistTitle => 'Waitlist';

  @override
  String waitlistLine(String waiting, String offered) {
    return '$waiting waiting · $offered with an offer';
  }

  @override
  String get byGate => 'Check-ins by gate';

  @override
  String get recentOrders => 'Recent orders';

  @override
  String get noOrders => 'No orders yet.';

  @override
  String updatedAt(String time) {
    return 'Updated $time';
  }

  @override
  String get noGate => 'No gate';

  @override
  String get doorHint =>
      'Create a code for each group of volunteers. They open the Crew app, scan the QR (or type the code) and start checking tickets in.';

  @override
  String get codeLabel => 'Name (e.g. Volunteers)';

  @override
  String get gate => 'Gate (optional)';

  @override
  String get createCode => 'Create code';

  @override
  String get codeCreated => 'Show this to your volunteers';

  @override
  String get codeOnce =>
      'The code is shown only now. Create a new one if it gets lost.';

  @override
  String get revoke => 'Revoke';

  @override
  String get revokeConfirm =>
      'Revoke this code? Phones using it are signed out.';

  @override
  String devices(String n) {
    return '$n phones';
  }

  @override
  String get expired => 'Expired';

  @override
  String get revoked => 'Revoked';

  @override
  String get openCrewApp => 'Open the Crew app';

  @override
  String get done => 'Done';

  @override
  String get announceHint =>
      'Sends a notification to everyone holding a ticket (not SMS). Up to 3 per day.';

  @override
  String recipients(String n) {
    return '$n ticket holders';
  }

  @override
  String leftToday(String n) {
    return '$n left today';
  }

  @override
  String get heading => 'Heading';

  @override
  String get message => 'Message';

  @override
  String get headingMy => 'Heading (Myanmar, optional)';

  @override
  String get messageMy => 'Message (Myanmar, optional)';

  @override
  String get send => 'Send';

  @override
  String get sendConfirm => 'Send this to all ticket holders now?';

  @override
  String get sent => 'Sent';

  @override
  String get cancel => 'Cancel';

  @override
  String get noAnnouncements => 'Nothing sent yet.';

  @override
  String get promosHint =>
      'Discounts for paid tickets. Commission is calculated on the discounted price.';

  @override
  String get promoCode => 'Code';

  @override
  String get percent => '% off';

  @override
  String get fixed => 'MMK off';

  @override
  String get amount => 'Amount';

  @override
  String get maxUses => 'Max uses (optional)';

  @override
  String get createPromo => 'Create code';

  @override
  String used(String n) {
    return 'Used $n';
  }

  @override
  String get turnOn => 'Turn on';

  @override
  String get turnOff => 'Turn off';

  @override
  String get off => 'Off';

  @override
  String get noPromos => 'No codes yet.';

  @override
  String get notifications => 'Notifications';

  @override
  String get markAllRead => 'Mark all read';

  @override
  String get noNotifications =>
      'Sales milestones, approvals and the daily summary will appear here.';

  @override
  String get readOnly => 'View only: your role can\'t change this.';

  @override
  String get tabGuests => 'Guests';

  @override
  String guestsCount(String inCount, String total) {
    return '$inCount of $total checked in';
  }

  @override
  String get guestsSearch => 'Search name, phone or seat';

  @override
  String get guestsNotIn => 'Not checked in';

  @override
  String get statusIn => 'Checked in';

  @override
  String get statusNotIn => 'Not in';

  @override
  String get statusCancelled => 'Cancelled';

  @override
  String get guestBadge => 'Guest';

  @override
  String get guestsEmpty => 'No tickets yet';

  @override
  String get guestsNoMatch => 'No one matches';

  @override
  String get checkIn => 'Check in';

  @override
  String get undoCheckIn => 'Undo check-in';

  @override
  String undoCheckInConfirm(String name) {
    return 'Undo the check-in for $name?';
  }

  @override
  String checkedInOk(String name) {
    return '$name is checked in';
  }

  @override
  String alreadyCheckedIn(String time) {
    return 'Already checked in at $time';
  }

  @override
  String alreadyCheckedInGate(String time, String gate) {
    return 'Already checked in at $time, $gate';
  }

  @override
  String checkInRefused(String status) {
    return 'Can\'t check in: this ticket is $status';
  }

  @override
  String get checkInNoConnection =>
      'Not checked in — no connection. Try again.';

  @override
  String get checkInClosed => 'Check-in opens one day before the event';

  @override
  String get checkInEnded => 'Check-in has closed';

  @override
  String get call => 'Call';

  @override
  String registeredOn(String date) {
    return 'Registered $date';
  }

  @override
  String get checkInRefusedGeneric => 'Can\'t check in this ticket';

  @override
  String get tabSeats => 'Seats';

  @override
  String seatsSelected(int count, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countText seats selected',
      one: '1 seat selected',
    );
    return '$_temp0';
  }

  @override
  String get clear => 'Clear';

  @override
  String get holdForGuests => 'Hold for guests';

  @override
  String get holdLabelField => 'Label (e.g. Sponsor)';

  @override
  String get releaseSeats => 'Release';

  @override
  String releaseConfirm(int count, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Put $countText seats back on sale?',
      one: 'Put 1 seat back on sale?',
    );
    return '$_temp0';
  }

  @override
  String get issueGuestTickets => 'Issue guest tickets';

  @override
  String get guestNameField => 'Guest name';

  @override
  String get guestPhoneField => 'Guest phone';

  @override
  String get guestLabelField => 'Label (optional)';

  @override
  String get issueHelp =>
      'The guest finds the tickets in the Event 360 app after signing in with this number. No SMS is sent.';

  @override
  String issueConfirmText(int count, String phone, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Issue $countText guest tickets to $phone?',
      one: 'Issue 1 guest ticket to $phone?',
    );
    return '$_temp0';
  }

  @override
  String get seatsMixedHint => 'Select only free seats or only held seats';

  @override
  String get seatsNoTypeHint => 'Some held seats have no ticket type';

  @override
  String get seatsTooMany => 'Select 200 seats or fewer';

  @override
  String get seatsChanged =>
      'Some of those seats changed. The map has been updated.';

  @override
  String heldLabel(String label) {
    return 'Held: $label';
  }

  @override
  String get legendAvailable => 'On sale';

  @override
  String get legendHeld => 'Held for guests';

  @override
  String get legendSold => 'Sold';

  @override
  String get legendGuest => 'Guest tickets';

  @override
  String get guestList => 'Guest tickets';

  @override
  String revokeGuestConfirm(String name, String seat) {
    return 'Revoke the guest ticket for $name, $seat?';
  }

  @override
  String get guestRevoked => 'Revoked';

  @override
  String get phoneInvalid => 'Enter a Myanmar mobile number';

  @override
  String get viewOnlySeats => 'You can view seats but not change them';

  @override
  String get seatsZoomHint => 'Zoom in to select seats';

  @override
  String get fieldRequired => 'Required';

  @override
  String get noGuestTickets => 'No guest tickets yet';

  @override
  String get seatsViewMap => 'Map';

  @override
  String seatsViewGuests(String count) {
    return 'Guest tickets ($count)';
  }

  @override
  String get legendSelected => 'Selected';

  @override
  String ticketsIssued(int count, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countText guest tickets issued',
      one: '1 guest ticket issued',
    );
    return '$_temp0';
  }

  @override
  String get tabSales => 'Sales';

  @override
  String get paidOrders => 'Paid orders';

  @override
  String get grossSales => 'Gross sales';

  @override
  String get grossCaption => 'Paid orders only, after discounts';

  @override
  String get commission => 'Commission';

  @override
  String get netToYou => 'Net to you';

  @override
  String refundedLine(String count, String amount) {
    return '$count · $amount';
  }

  @override
  String get refunded => 'Refunded';

  @override
  String get noPaidTickets => 'This event has no paid tickets';

  @override
  String nextPriceLine(String amount, String date) {
    return 'Next price $amount on $date';
  }

  @override
  String soldOf(String sold, String quota) {
    return '$sold of $quota sold';
  }

  @override
  String get allOrders => 'All orders';

  @override
  String get orderSearchHint => 'Name, full phone or order number';

  @override
  String get filterAll => 'All';

  @override
  String get filterPaid => 'Paid';

  @override
  String get filterRefunded => 'Refunded';

  @override
  String get filterPending => 'Waiting for payment';

  @override
  String get filterIncomplete => 'Not completed';

  @override
  String orderNumber(String number) {
    return 'Order $number';
  }

  @override
  String get walkUp => 'Walk-up';

  @override
  String get beingReviewed => 'Being reviewed';

  @override
  String get reviewNote =>
      'Event 360 is reviewing this payment. If money needs to go back to the buyer, we will refund it.';

  @override
  String holdUntil(String time) {
    return 'Hold ends $time';
  }

  @override
  String get ordersEmpty => 'No orders yet';

  @override
  String get ordersNoMatch => 'No orders match';

  @override
  String get loadMoreFailed => 'Couldn\'t load more. Tap to retry.';

  @override
  String orderCreated(String time) {
    return 'Ordered $time';
  }

  @override
  String orderPaid(String time) {
    return 'Paid $time';
  }

  @override
  String get subtotal => 'Subtotal';

  @override
  String get discount => 'Discount';

  @override
  String discountPromo(String code) {
    return 'Discount ($code)';
  }

  @override
  String get discountGroup => 'Group discount';

  @override
  String get total => 'Total';

  @override
  String get payments => 'Payments';

  @override
  String get refunds => 'Refunds';

  @override
  String get refundInProgress => 'Refund in progress';

  @override
  String get refundByHand => 'Event 360 is returning it by hand';

  @override
  String get refundDone => 'Refunded';

  @override
  String get wholeOrderRefund => 'Refunds are always for the whole order.';

  @override
  String ticketsCheckedIn(String inCount, String total) {
    return '$inCount of $total tickets checked in';
  }

  @override
  String seatsLine(String seats) {
    return 'Seats: $seats';
  }

  @override
  String get salesViewSummary => 'Summary';

  @override
  String get salesViewOrders => 'Orders';

  @override
  String get refreshFailed => 'Couldn\'t refresh. Showing earlier data.';

  @override
  String holdEnded(String time) {
    return 'Hold ended $time';
  }

  @override
  String get paymentCash => 'Cash';

  @override
  String get paymentCard => 'Card';

  @override
  String get payouts => 'Payouts';

  @override
  String get earned => 'Earned';

  @override
  String get paidOut => 'Paid out';

  @override
  String get owedToYou => 'Owed to you';

  @override
  String youOwe(String amount) {
    return 'You owe Event 360 $amount';
  }

  @override
  String get reconcileNote =>
      'This is a sales breakdown; totals come from the ledger.';

  @override
  String get byEvent => 'By event';

  @override
  String get salesBeforeRefunds => 'Sales before refunds';

  @override
  String get payoutHistory => 'Payout history';

  @override
  String get noPayouts => 'No payouts yet.';

  @override
  String get voided => 'Voided';

  @override
  String get methodBANK => 'Bank transfer';

  @override
  String get methodOTHER => 'Other';

  @override
  String get reference => 'Reference';

  @override
  String get noSalesYet => 'No sales yet';

  @override
  String get revenueCaption => 'Ticket revenue is before discounts';

  @override
  String get refundedAmount => 'Refunded';

  @override
  String get discountsIncluded => 'Discounts given (already taken off sales)';

  @override
  String get balance => 'Balance';

  @override
  String ticketCount(int count, String countText) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countText tickets',
      one: '1 ticket',
    );
    return '$_temp0';
  }

  @override
  String get sessionEnded => 'Please sign in again';

  @override
  String get noAccess => 'You no longer have access to this';

  @override
  String get notAvailable => 'This is no longer available';

  @override
  String get ordersAndRegistrations => 'Orders and registrations';

  @override
  String get promoCodeExists => 'This code already exists for the event';

  @override
  String get issueShort => 'Issue';

  @override
  String get reasonSeatsNotAvailable =>
      'Some of those seats are no longer free';

  @override
  String get reasonSeatsNotHeld => 'Hold those seats for guests first';

  @override
  String get reasonNoSeatMap => 'This event has no seat map';

  @override
  String get reasonEventEnded => 'This event has ended';

  @override
  String get reasonGuestAlreadyCheckedIn => 'This guest has already checked in';

  @override
  String get reasonGuestAlreadyRevoked => 'This ticket was already revoked';

  @override
  String get reasonGuestTicketNotFound => 'Guest ticket not found';

  @override
  String get reasonNotCheckedIn => 'This ticket is not checked in';

  @override
  String get somethingWentWrong => 'Something went wrong. Try again.';

  @override
  String get promoPercentRange => 'Percent must be between 1 and 100';

  @override
  String get promoDatesOrder => 'The end must be after the start';

  @override
  String get announceNotPublished =>
      'Announcements can only be sent for published events';

  @override
  String get announceDailyLimit =>
      'You can send at most 3 announcements a day for an event';

  @override
  String get groupsTitle => 'Groups';

  @override
  String get groupsNone => 'No groups';

  @override
  String get groupsAll => 'All groups';

  @override
  String get groupsByHand => 'Set by hand';

  @override
  String get groupsChange => 'Change groups';

  @override
  String get groupsReset => 'Reset to ticket type';

  @override
  String get groupsSave => 'Save groups';

  @override
  String groupsPickerTitle(String name) {
    return 'Groups for $name';
  }

  @override
  String get groupsPickerHint =>
      'Tick the groups this guest belongs to. Nothing ticked means no group.';

  @override
  String get groupsNotEditable =>
      'Groups can no longer be changed for this event.';

  @override
  String get groupsGone =>
      'That group no longer exists. The list has been refreshed.';

  @override
  String groupsMovedOut(String group) {
    return 'Moved out of $group';
  }

  @override
  String guestsCountGroup(String group, String inCount, String total) {
    return '$group: $inCount of $total checked in';
  }

  @override
  String get guestsDetailFailed =>
      'Couldn\'t load the groups. Labels and the filter are hidden until it refreshes.';

  @override
  String get communityTab => 'Community';

  @override
  String get communitySettingsTitle => 'Community settings';

  @override
  String get communityModeOptIn => 'Attendee list: only people who join';

  @override
  String get communityModeDefault => 'Attendee list: listed by default';

  @override
  String get communityNeedsOn => 'Needs and leads posts: on';

  @override
  String get communityNeedsOff => 'Needs and leads posts: off';

  @override
  String get communityCompaniesPublic => 'Companies: visible to everyone';

  @override
  String get communityCompaniesTicketHolders =>
      'Companies: ticket holders only';

  @override
  String get communityPortalNote => 'These settings are changed in the portal.';

  @override
  String get communityPeople => 'People';

  @override
  String get communityPosts => 'Posts';

  @override
  String get communitySearchHint => 'Name or company';

  @override
  String get communityNoPeople => 'Nobody matches.';

  @override
  String get communityEmptyPage =>
      'Nothing on this page yet. Load more to keep looking.';

  @override
  String get communityLoadMore => 'Load more';

  @override
  String get communityDefaultMark => 'Listed by default';

  @override
  String get communityNoName => 'Name not shown';

  @override
  String get communityRemovedTag => 'Removed';

  @override
  String get communityNotListed => 'Not listed';

  @override
  String get communityRestore => 'Restore';

  @override
  String get communityRemove => 'Remove';

  @override
  String get communityClose => 'Close';

  @override
  String get personRemove => 'Remove from list';

  @override
  String get personRemoveConfirm => 'Remove this person from the list?';

  @override
  String get personRemoveHint =>
      'They and their posts disappear for ticket holders at once, and they cannot join again unless you restore them.';

  @override
  String get personRestoreHint =>
      'They are not listed again. They can join the list themselves if they wish.';

  @override
  String get personContacts => 'Contact details they chose to show';

  @override
  String get personNoContacts => 'None shown.';

  @override
  String get communityPostNeed => 'Looking for';

  @override
  String get communityPostOffer => 'Offering';

  @override
  String communityReportsN(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count reports',
      one: '1 report',
    );
    return '$_temp0';
  }

  @override
  String get communityPostByAuthor => 'Deleted by the author';

  @override
  String get communityRemovePost => 'Remove post';

  @override
  String get communityRemovePostConfirm =>
      'Remove this post? Ticket holders will no longer see it. It cannot be undone here.';

  @override
  String get communityNoPosts => 'No posts.';

  @override
  String get communityGone =>
      'That is no longer there. The list was refreshed.';

  @override
  String get reasonViewLimit =>
      'You have opened a lot of profiles today. Try again tomorrow.';

  @override
  String get tooManyRequests => 'Too many requests. Try again in a moment.';

  @override
  String get reasonCommunityOff => 'Community is switched off for this event.';

  @override
  String get reasonCommunityClosed =>
      'The community for this event has closed.';

  @override
  String get communityUnavailable =>
      'Community isn\'t available for this event.';

  @override
  String get seatsViewDirect => 'Direct sales';

  @override
  String get directSaleRecord => 'Record a direct sale';

  @override
  String get directSaleHelp =>
      'For seats or tables you sold outside Event 360. The buyer finds the tickets in the Event 360 app after signing in with this number. No SMS is sent.';

  @override
  String get buyerPhoneField => 'Buyer phone';

  @override
  String get buyerNameField => 'Buyer name or company';

  @override
  String get amountPaidField => 'Amount paid (MMK)';

  @override
  String get amountInvalid => 'Enter the amount in whole kyats, 0 or more';

  @override
  String get methodField => 'How was it paid?';

  @override
  String get dsMethodBANK_TRANSFER => 'Bank transfer';

  @override
  String get dsMethodCASH => 'Cash';

  @override
  String get dsMethodOTHER => 'Other';

  @override
  String get saleNoteField => 'Note (optional, e.g. invoice number)';

  @override
  String get directCheck => 'Check the fee';

  @override
  String get directCheckTitle => 'Check before saving';

  @override
  String get directListed => 'Listed price';

  @override
  String get directRate => 'Fee rate';

  @override
  String directRateValue(String rate) {
    return '$rate% of the listed price';
  }

  @override
  String get directFee => 'Fee to Event 360';

  @override
  String get directNoFee => 'No fee for this sale';

  @override
  String get directAmountTyped => 'Amount you recorded';

  @override
  String get directFeeNote =>
      'The fee is worked out from the listed price, not from the amount you recorded. It is taken from what Event 360 owes you.';

  @override
  String get directSave => 'Save direct sale';

  @override
  String get directBack => 'Back';

  @override
  String get directFeeChanged =>
      'The fee changed since you checked it. Nothing was saved. Check the new fee and save again.';

  @override
  String get directRecorded => 'Direct sale saved';

  @override
  String get directEmpty => 'No direct sales yet';

  @override
  String get directCancelSale => 'Cancel sale';

  @override
  String get directKeepSale => 'Keep the sale';

  @override
  String get directCancelAsk =>
      'Cancel this sale? Its tickets stop working. What happens to the seats?';

  @override
  String get directBackOnSale => 'Put the seats back on sale';

  @override
  String get directKeepHold => 'Keep the seats on hold for me';

  @override
  String get directCancelDone => 'Sale cancelled';

  @override
  String get directOutcomeOnSale => 'Seats back on sale';

  @override
  String get directOutcomeOnHold => 'Seats on hold';

  @override
  String directRecordedBy(String name) {
    return 'Recorded by $name';
  }

  @override
  String directAmountLine(String amount) {
    return 'Recorded amount $amount';
  }

  @override
  String directFeeLine(String fee, String listed) {
    return 'Fee $fee on a listed price of $listed';
  }

  @override
  String tableName(String label) {
    return 'Table $label';
  }

  @override
  String tablesAndPlacesSelected(
    int tables,
    String tablesText,
    int places,
    String placesText,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      tables,
      locale: localeName,
      other: '$tablesText tables',
      one: '1 table',
    );
    String _temp1 = intl.Intl.pluralLogic(
      places,
      locale: localeName,
      other: '$placesText places',
      one: '1 place',
    );
    return '$_temp0 · $_temp1 selected';
  }

  @override
  String tablesAndPlaces(
    int tables,
    String tablesText,
    int places,
    String placesText,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      tables,
      locale: localeName,
      other: '$tablesText tables',
      one: '1 table',
    );
    String _temp1 = intl.Intl.pluralLogic(
      places,
      locale: localeName,
      other: '$placesText places',
      one: '1 place',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String directTableLine(String name, int places, String placesText) {
    String _temp0 = intl.Intl.pluralLogic(
      places,
      locale: localeName,
      other: '$placesText places',
      one: '1 place',
    );
    return '$name ($_temp0)';
  }

  @override
  String directSeatsLine(String name, int count, String numbers) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Seats',
      one: 'Seat',
    );
    return '$name · $_temp0 $numbers';
  }

  @override
  String get directSeatsTitle => 'Places in this sale';

  @override
  String get revokeWholeTable => 'Revoke whole table';

  @override
  String revokeWholeConfirm(String count, String table) {
    return 'Revoke all $count guest tickets of $table?';
  }

  @override
  String get paidOutside => 'Paid outside Event 360';

  @override
  String paidOutsideLine(
    int count,
    String countText,
    int places,
    String placesText,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countText sales',
      one: '1 sale',
    );
    String _temp1 = intl.Intl.pluralLogic(
      places,
      locale: localeName,
      other: '$placesText places',
      one: '1 place',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get paidOutsideCaption =>
      'Amounts as you recorded them. Not part of sales, commission or what Event 360 owes you.';

  @override
  String tablesOf(String sold, String total) {
    return '$sold of $total tables';
  }

  @override
  String get directFeesLabel => 'Direct sale fees';

  @override
  String get receivedLabel => 'Payments received from you';

  @override
  String get owesNote => 'Later online sales pay this down automatically.';

  @override
  String get reasonWholeTable => 'A table is sold whole. Select all of it.';

  @override
  String get reasonTableInUse =>
      'This table is held or sold, so it cannot be changed now.';

  @override
  String get reasonAlreadyCheckedIn =>
      'Someone has already checked in with a ticket of this sale.';

  @override
  String get reasonFeeChanged => 'The fee changed. Check it again.';

  @override
  String get reasonEventStarted =>
      'This event has started, so only Event 360 support can cancel this sale now.';

  @override
  String get reasonFeeNotPreviewed => 'Check the fee before saving';

  @override
  String get reasonDirectChanged =>
      'This sale was changed by someone else. Refresh and try again.';

  @override
  String get reasonDirectNotFound => 'This sale could not be found.';

  @override
  String get reasonUnknownSeat =>
      'One of those seats is not on this event\'s seat map.';

  @override
  String pricePerTable(String price) {
    return '$price per table';
  }

  @override
  String get reasonDirectCancelled => 'This sale was already cancelled.';

  @override
  String get reasonSeatHasNoType =>
      'Some of those seats have no ticket type yet.';

  @override
  String get tableNotAvailable => 'This table isn\'t fully available';

  @override
  String get directCancelAskPlain =>
      'Cancel this sale? Its tickets stop working.';

  @override
  String shGuestOf(String host) {
    return 'Guest of $host';
  }

  @override
  String get tcPaymentToE360 => 'Payment to Event 360';
}
