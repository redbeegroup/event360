import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_my.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of L10n
/// returned by `L10n.of(context)`.
///
/// Applications need to include `L10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: L10n.localizationsDelegates,
///   supportedLocales: L10n.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the L10n.supportedLocales
/// property.
abstract class L10n {
  L10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static L10n of(BuildContext context) {
    return Localizations.of<L10n>(context, L10n)!;
  }

  static const LocalizationsDelegate<L10n> delegate = _L10nDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('my'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Event 360 Organizer'**
  String get appTitle;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your organizer account'**
  String get signInTitle;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @notOrganizer.
  ///
  /// In en, this message translates to:
  /// **'This account is not part of any organization. Ask your organization owner to invite you in the portal.'**
  String get notOrganizer;

  /// No description provided for @events.
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get events;

  /// No description provided for @upcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get upcoming;

  /// No description provided for @past.
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get past;

  /// No description provided for @noEvents.
  ///
  /// In en, this message translates to:
  /// **'No events yet. Create events in the portal.'**
  String get noEvents;

  /// No description provided for @liveNow.
  ///
  /// In en, this message translates to:
  /// **'Live now'**
  String get liveNow;

  /// No description provided for @loadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load. Check your connection.'**
  String get loadError;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @organization.
  ///
  /// In en, this message translates to:
  /// **'Organization'**
  String get organization;

  /// No description provided for @status_DRAFT.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get status_DRAFT;

  /// No description provided for @status_SUBMITTED.
  ///
  /// In en, this message translates to:
  /// **'In review'**
  String get status_SUBMITTED;

  /// No description provided for @status_PUBLISHED.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get status_PUBLISHED;

  /// No description provided for @status_ONGOING.
  ///
  /// In en, this message translates to:
  /// **'Ongoing'**
  String get status_ONGOING;

  /// No description provided for @status_COMPLETED.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get status_COMPLETED;

  /// No description provided for @status_CANCELLED.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get status_CANCELLED;

  /// No description provided for @status_REJECTED.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get status_REJECTED;

  /// No description provided for @orderStatus_PENDING_PAYMENT.
  ///
  /// In en, this message translates to:
  /// **'Awaiting payment'**
  String get orderStatus_PENDING_PAYMENT;

  /// No description provided for @orderStatus_PAID.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get orderStatus_PAID;

  /// No description provided for @orderStatus_CONFIRMED.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get orderStatus_CONFIRMED;

  /// No description provided for @orderStatus_EXPIRED.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get orderStatus_EXPIRED;

  /// No description provided for @orderStatus_CANCELLED.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get orderStatus_CANCELLED;

  /// No description provided for @orderStatus_REFUNDED.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get orderStatus_REFUNDED;

  /// No description provided for @orderStatus_FAILED.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get orderStatus_FAILED;

  /// No description provided for @tabOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get tabOverview;

  /// No description provided for @tabDoor.
  ///
  /// In en, this message translates to:
  /// **'Door'**
  String get tabDoor;

  /// No description provided for @tabAnnounce.
  ///
  /// In en, this message translates to:
  /// **'Announce'**
  String get tabAnnounce;

  /// No description provided for @tabPromos.
  ///
  /// In en, this message translates to:
  /// **'Promos'**
  String get tabPromos;

  /// No description provided for @ticketsSold.
  ///
  /// In en, this message translates to:
  /// **'Tickets sold'**
  String get ticketsSold;

  /// No description provided for @revenue.
  ///
  /// In en, this message translates to:
  /// **'Revenue'**
  String get revenue;

  /// No description provided for @checkedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in'**
  String get checkedIn;

  /// No description provided for @orders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get orders;

  /// No description provided for @pageViews.
  ///
  /// In en, this message translates to:
  /// **'Page views'**
  String get pageViews;

  /// No description provided for @discounts.
  ///
  /// In en, this message translates to:
  /// **'Discounts'**
  String get discounts;

  /// No description provided for @byTicketType.
  ///
  /// In en, this message translates to:
  /// **'By ticket type'**
  String get byTicketType;

  /// No description provided for @seatsTitle.
  ///
  /// In en, this message translates to:
  /// **'Seats'**
  String get seatsTitle;

  /// No description provided for @seatsAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get seatsAvailable;

  /// No description provided for @seatsHeld.
  ///
  /// In en, this message translates to:
  /// **'Held at checkout'**
  String get seatsHeld;

  /// No description provided for @seatsGuest.
  ///
  /// In en, this message translates to:
  /// **'Held for guests'**
  String get seatsGuest;

  /// No description provided for @seatsSold.
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get seatsSold;

  /// No description provided for @seatsComp.
  ///
  /// In en, this message translates to:
  /// **'Guest tickets'**
  String get seatsComp;

  /// No description provided for @seatsOffered.
  ///
  /// In en, this message translates to:
  /// **'Waitlist offers'**
  String get seatsOffered;

  /// No description provided for @waitlistTitle.
  ///
  /// In en, this message translates to:
  /// **'Waitlist'**
  String get waitlistTitle;

  /// No description provided for @waitlistLine.
  ///
  /// In en, this message translates to:
  /// **'{waiting} waiting · {offered} with an offer'**
  String waitlistLine(String waiting, String offered);

  /// No description provided for @byGate.
  ///
  /// In en, this message translates to:
  /// **'Check-ins by gate'**
  String get byGate;

  /// No description provided for @recentOrders.
  ///
  /// In en, this message translates to:
  /// **'Recent orders'**
  String get recentOrders;

  /// No description provided for @noOrders.
  ///
  /// In en, this message translates to:
  /// **'No orders yet.'**
  String get noOrders;

  /// No description provided for @updatedAt.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String updatedAt(String time);

  /// No description provided for @noGate.
  ///
  /// In en, this message translates to:
  /// **'No gate'**
  String get noGate;

  /// No description provided for @doorHint.
  ///
  /// In en, this message translates to:
  /// **'Create a code for each group of volunteers. They open the Crew app, scan the QR (or type the code) and start checking tickets in.'**
  String get doorHint;

  /// No description provided for @codeLabel.
  ///
  /// In en, this message translates to:
  /// **'Name (e.g. Volunteers)'**
  String get codeLabel;

  /// No description provided for @gate.
  ///
  /// In en, this message translates to:
  /// **'Gate (optional)'**
  String get gate;

  /// No description provided for @createCode.
  ///
  /// In en, this message translates to:
  /// **'Create code'**
  String get createCode;

  /// No description provided for @codeCreated.
  ///
  /// In en, this message translates to:
  /// **'Show this to your volunteers'**
  String get codeCreated;

  /// No description provided for @codeOnce.
  ///
  /// In en, this message translates to:
  /// **'The code is shown only now. Create a new one if it gets lost.'**
  String get codeOnce;

  /// No description provided for @revoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get revoke;

  /// No description provided for @revokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke this code? Phones using it are signed out.'**
  String get revokeConfirm;

  /// No description provided for @devices.
  ///
  /// In en, this message translates to:
  /// **'{n} phones'**
  String devices(String n);

  /// No description provided for @expired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get expired;

  /// No description provided for @revoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get revoked;

  /// No description provided for @openCrewApp.
  ///
  /// In en, this message translates to:
  /// **'Open the Crew app'**
  String get openCrewApp;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @announceHint.
  ///
  /// In en, this message translates to:
  /// **'Sends a notification to everyone holding a ticket (not SMS). Up to 3 per day.'**
  String get announceHint;

  /// No description provided for @recipients.
  ///
  /// In en, this message translates to:
  /// **'{n} ticket holders'**
  String recipients(String n);

  /// No description provided for @leftToday.
  ///
  /// In en, this message translates to:
  /// **'{n} left today'**
  String leftToday(String n);

  /// No description provided for @heading.
  ///
  /// In en, this message translates to:
  /// **'Heading'**
  String get heading;

  /// No description provided for @message.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get message;

  /// No description provided for @headingMy.
  ///
  /// In en, this message translates to:
  /// **'Heading (Myanmar, optional)'**
  String get headingMy;

  /// No description provided for @messageMy.
  ///
  /// In en, this message translates to:
  /// **'Message (Myanmar, optional)'**
  String get messageMy;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @sendConfirm.
  ///
  /// In en, this message translates to:
  /// **'Send this to all ticket holders now?'**
  String get sendConfirm;

  /// No description provided for @sent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get sent;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @noAnnouncements.
  ///
  /// In en, this message translates to:
  /// **'Nothing sent yet.'**
  String get noAnnouncements;

  /// No description provided for @promosHint.
  ///
  /// In en, this message translates to:
  /// **'Discounts for paid tickets. Commission is calculated on the discounted price.'**
  String get promosHint;

  /// No description provided for @promoCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get promoCode;

  /// No description provided for @percent.
  ///
  /// In en, this message translates to:
  /// **'% off'**
  String get percent;

  /// No description provided for @fixed.
  ///
  /// In en, this message translates to:
  /// **'MMK off'**
  String get fixed;

  /// No description provided for @amount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get amount;

  /// No description provided for @maxUses.
  ///
  /// In en, this message translates to:
  /// **'Max uses (optional)'**
  String get maxUses;

  /// No description provided for @createPromo.
  ///
  /// In en, this message translates to:
  /// **'Create code'**
  String get createPromo;

  /// No description provided for @used.
  ///
  /// In en, this message translates to:
  /// **'Used {n}'**
  String used(String n);

  /// No description provided for @turnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get turnOn;

  /// No description provided for @turnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get turnOff;

  /// No description provided for @off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get off;

  /// No description provided for @noPromos.
  ///
  /// In en, this message translates to:
  /// **'No codes yet.'**
  String get noPromos;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @markAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all read'**
  String get markAllRead;

  /// No description provided for @noNotifications.
  ///
  /// In en, this message translates to:
  /// **'Sales milestones, approvals and the daily summary will appear here.'**
  String get noNotifications;

  /// No description provided for @readOnly.
  ///
  /// In en, this message translates to:
  /// **'View only: your role can\'t change this.'**
  String get readOnly;

  /// No description provided for @tabGuests.
  ///
  /// In en, this message translates to:
  /// **'Guests'**
  String get tabGuests;

  /// No description provided for @guestsCount.
  ///
  /// In en, this message translates to:
  /// **'{inCount} of {total} checked in'**
  String guestsCount(String inCount, String total);

  /// No description provided for @guestsSearch.
  ///
  /// In en, this message translates to:
  /// **'Search name, phone or seat'**
  String get guestsSearch;

  /// No description provided for @guestsNotIn.
  ///
  /// In en, this message translates to:
  /// **'Not checked in'**
  String get guestsNotIn;

  /// No description provided for @statusIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in'**
  String get statusIn;

  /// No description provided for @statusNotIn.
  ///
  /// In en, this message translates to:
  /// **'Not in'**
  String get statusNotIn;

  /// No description provided for @statusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get statusCancelled;

  /// No description provided for @guestBadge.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get guestBadge;

  /// No description provided for @guestsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No tickets yet'**
  String get guestsEmpty;

  /// No description provided for @guestsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No one matches'**
  String get guestsNoMatch;

  /// No description provided for @checkIn.
  ///
  /// In en, this message translates to:
  /// **'Check in'**
  String get checkIn;

  /// No description provided for @undoCheckIn.
  ///
  /// In en, this message translates to:
  /// **'Undo check-in'**
  String get undoCheckIn;

  /// No description provided for @undoCheckInConfirm.
  ///
  /// In en, this message translates to:
  /// **'Undo the check-in for {name}?'**
  String undoCheckInConfirm(String name);

  /// No description provided for @checkedInOk.
  ///
  /// In en, this message translates to:
  /// **'{name} is checked in'**
  String checkedInOk(String name);

  /// No description provided for @alreadyCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Already checked in at {time}'**
  String alreadyCheckedIn(String time);

  /// No description provided for @alreadyCheckedInGate.
  ///
  /// In en, this message translates to:
  /// **'Already checked in at {time}, {gate}'**
  String alreadyCheckedInGate(String time, String gate);

  /// No description provided for @checkInRefused.
  ///
  /// In en, this message translates to:
  /// **'Can\'t check in: this ticket is {status}'**
  String checkInRefused(String status);

  /// No description provided for @checkInNoConnection.
  ///
  /// In en, this message translates to:
  /// **'Not checked in — no connection. Try again.'**
  String get checkInNoConnection;

  /// No description provided for @checkInClosed.
  ///
  /// In en, this message translates to:
  /// **'Check-in opens one day before the event'**
  String get checkInClosed;

  /// No description provided for @checkInEnded.
  ///
  /// In en, this message translates to:
  /// **'Check-in has closed'**
  String get checkInEnded;

  /// No description provided for @call.
  ///
  /// In en, this message translates to:
  /// **'Call'**
  String get call;

  /// No description provided for @registeredOn.
  ///
  /// In en, this message translates to:
  /// **'Registered {date}'**
  String registeredOn(String date);

  /// No description provided for @checkInRefusedGeneric.
  ///
  /// In en, this message translates to:
  /// **'Can\'t check in this ticket'**
  String get checkInRefusedGeneric;

  /// No description provided for @tabSeats.
  ///
  /// In en, this message translates to:
  /// **'Seats'**
  String get tabSeats;

  /// No description provided for @seatsSelected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 seat selected} other{{countText} seats selected}}'**
  String seatsSelected(int count, String countText);

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @holdForGuests.
  ///
  /// In en, this message translates to:
  /// **'Hold for guests'**
  String get holdForGuests;

  /// No description provided for @holdLabelField.
  ///
  /// In en, this message translates to:
  /// **'Label (e.g. Sponsor)'**
  String get holdLabelField;

  /// No description provided for @releaseSeats.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get releaseSeats;

  /// No description provided for @releaseConfirm.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Put 1 seat back on sale?} other{Put {countText} seats back on sale?}}'**
  String releaseConfirm(int count, String countText);

  /// No description provided for @issueGuestTickets.
  ///
  /// In en, this message translates to:
  /// **'Issue guest tickets'**
  String get issueGuestTickets;

  /// No description provided for @guestNameField.
  ///
  /// In en, this message translates to:
  /// **'Guest name'**
  String get guestNameField;

  /// No description provided for @guestPhoneField.
  ///
  /// In en, this message translates to:
  /// **'Guest phone'**
  String get guestPhoneField;

  /// No description provided for @guestLabelField.
  ///
  /// In en, this message translates to:
  /// **'Label (optional)'**
  String get guestLabelField;

  /// No description provided for @issueHelp.
  ///
  /// In en, this message translates to:
  /// **'The guest finds the tickets in the Event 360 app after signing in with this number. No SMS is sent.'**
  String get issueHelp;

  /// No description provided for @issueConfirmText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Issue 1 guest ticket to {phone}?} other{Issue {countText} guest tickets to {phone}?}}'**
  String issueConfirmText(int count, String phone, String countText);

  /// No description provided for @seatsMixedHint.
  ///
  /// In en, this message translates to:
  /// **'Select only free seats or only held seats'**
  String get seatsMixedHint;

  /// No description provided for @seatsNoTypeHint.
  ///
  /// In en, this message translates to:
  /// **'Some held seats have no ticket type'**
  String get seatsNoTypeHint;

  /// No description provided for @seatsTooMany.
  ///
  /// In en, this message translates to:
  /// **'Select 200 seats or fewer'**
  String get seatsTooMany;

  /// No description provided for @seatsChanged.
  ///
  /// In en, this message translates to:
  /// **'Some of those seats changed. The map has been updated.'**
  String get seatsChanged;

  /// No description provided for @heldLabel.
  ///
  /// In en, this message translates to:
  /// **'Held: {label}'**
  String heldLabel(String label);

  /// No description provided for @legendAvailable.
  ///
  /// In en, this message translates to:
  /// **'On sale'**
  String get legendAvailable;

  /// No description provided for @legendHeld.
  ///
  /// In en, this message translates to:
  /// **'Held for guests'**
  String get legendHeld;

  /// No description provided for @legendSold.
  ///
  /// In en, this message translates to:
  /// **'Sold'**
  String get legendSold;

  /// No description provided for @legendGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest tickets'**
  String get legendGuest;

  /// No description provided for @guestList.
  ///
  /// In en, this message translates to:
  /// **'Guest tickets'**
  String get guestList;

  /// No description provided for @revokeGuestConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke the guest ticket for {name}, {seat}?'**
  String revokeGuestConfirm(String name, String seat);

  /// No description provided for @guestRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get guestRevoked;

  /// No description provided for @phoneInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a Myanmar mobile number'**
  String get phoneInvalid;

  /// No description provided for @viewOnlySeats.
  ///
  /// In en, this message translates to:
  /// **'You can view seats but not change them'**
  String get viewOnlySeats;

  /// No description provided for @seatsZoomHint.
  ///
  /// In en, this message translates to:
  /// **'Zoom in to select seats'**
  String get seatsZoomHint;

  /// No description provided for @fieldRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get fieldRequired;

  /// No description provided for @noGuestTickets.
  ///
  /// In en, this message translates to:
  /// **'No guest tickets yet'**
  String get noGuestTickets;

  /// No description provided for @seatsViewMap.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get seatsViewMap;

  /// No description provided for @seatsViewGuests.
  ///
  /// In en, this message translates to:
  /// **'Guest tickets ({count})'**
  String seatsViewGuests(String count);

  /// No description provided for @legendSelected.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get legendSelected;

  /// No description provided for @ticketsIssued.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 guest ticket issued} other{{countText} guest tickets issued}}'**
  String ticketsIssued(int count, String countText);

  /// No description provided for @tabSales.
  ///
  /// In en, this message translates to:
  /// **'Sales'**
  String get tabSales;

  /// No description provided for @paidOrders.
  ///
  /// In en, this message translates to:
  /// **'Paid orders'**
  String get paidOrders;

  /// No description provided for @grossSales.
  ///
  /// In en, this message translates to:
  /// **'Gross sales'**
  String get grossSales;

  /// No description provided for @grossCaption.
  ///
  /// In en, this message translates to:
  /// **'Paid orders only, after discounts'**
  String get grossCaption;

  /// No description provided for @commission.
  ///
  /// In en, this message translates to:
  /// **'Commission'**
  String get commission;

  /// No description provided for @netToYou.
  ///
  /// In en, this message translates to:
  /// **'Net to you'**
  String get netToYou;

  /// No description provided for @refundedLine.
  ///
  /// In en, this message translates to:
  /// **'{count} · {amount}'**
  String refundedLine(String count, String amount);

  /// No description provided for @refunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get refunded;

  /// No description provided for @noPaidTickets.
  ///
  /// In en, this message translates to:
  /// **'This event has no paid tickets'**
  String get noPaidTickets;

  /// No description provided for @nextPriceLine.
  ///
  /// In en, this message translates to:
  /// **'Next price {amount} on {date}'**
  String nextPriceLine(String amount, String date);

  /// No description provided for @soldOf.
  ///
  /// In en, this message translates to:
  /// **'{sold} of {quota} sold'**
  String soldOf(String sold, String quota);

  /// No description provided for @allOrders.
  ///
  /// In en, this message translates to:
  /// **'All orders'**
  String get allOrders;

  /// No description provided for @orderSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Name, full phone or order number'**
  String get orderSearchHint;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get filterPaid;

  /// No description provided for @filterRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get filterRefunded;

  /// No description provided for @filterPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting for payment'**
  String get filterPending;

  /// No description provided for @filterIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Not completed'**
  String get filterIncomplete;

  /// No description provided for @orderNumber.
  ///
  /// In en, this message translates to:
  /// **'Order {number}'**
  String orderNumber(String number);

  /// No description provided for @walkUp.
  ///
  /// In en, this message translates to:
  /// **'Walk-up'**
  String get walkUp;

  /// No description provided for @beingReviewed.
  ///
  /// In en, this message translates to:
  /// **'Being reviewed'**
  String get beingReviewed;

  /// No description provided for @reviewNote.
  ///
  /// In en, this message translates to:
  /// **'Event 360 is reviewing this payment. If money needs to go back to the buyer, we will refund it.'**
  String get reviewNote;

  /// No description provided for @holdUntil.
  ///
  /// In en, this message translates to:
  /// **'Hold ends {time}'**
  String holdUntil(String time);

  /// No description provided for @ordersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No orders yet'**
  String get ordersEmpty;

  /// No description provided for @ordersNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No orders match'**
  String get ordersNoMatch;

  /// No description provided for @loadMoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load more. Tap to retry.'**
  String get loadMoreFailed;

  /// No description provided for @orderCreated.
  ///
  /// In en, this message translates to:
  /// **'Ordered {time}'**
  String orderCreated(String time);

  /// No description provided for @orderPaid.
  ///
  /// In en, this message translates to:
  /// **'Paid {time}'**
  String orderPaid(String time);

  /// No description provided for @subtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get subtotal;

  /// No description provided for @discount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get discount;

  /// No description provided for @discountPromo.
  ///
  /// In en, this message translates to:
  /// **'Discount ({code})'**
  String discountPromo(String code);

  /// No description provided for @discountGroup.
  ///
  /// In en, this message translates to:
  /// **'Group discount'**
  String get discountGroup;

  /// No description provided for @total.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get total;

  /// No description provided for @payments.
  ///
  /// In en, this message translates to:
  /// **'Payments'**
  String get payments;

  /// No description provided for @refunds.
  ///
  /// In en, this message translates to:
  /// **'Refunds'**
  String get refunds;

  /// No description provided for @refundInProgress.
  ///
  /// In en, this message translates to:
  /// **'Refund in progress'**
  String get refundInProgress;

  /// No description provided for @refundByHand.
  ///
  /// In en, this message translates to:
  /// **'Event 360 is returning it by hand'**
  String get refundByHand;

  /// No description provided for @refundDone.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get refundDone;

  /// No description provided for @wholeOrderRefund.
  ///
  /// In en, this message translates to:
  /// **'Refunds are always for the whole order.'**
  String get wholeOrderRefund;

  /// No description provided for @ticketsCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'{inCount} of {total} tickets checked in'**
  String ticketsCheckedIn(String inCount, String total);

  /// No description provided for @seatsLine.
  ///
  /// In en, this message translates to:
  /// **'Seats: {seats}'**
  String seatsLine(String seats);

  /// No description provided for @salesViewSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get salesViewSummary;

  /// No description provided for @salesViewOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get salesViewOrders;

  /// No description provided for @refreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh. Showing earlier data.'**
  String get refreshFailed;

  /// No description provided for @holdEnded.
  ///
  /// In en, this message translates to:
  /// **'Hold ended {time}'**
  String holdEnded(String time);

  /// No description provided for @paymentCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get paymentCash;

  /// No description provided for @paymentCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get paymentCard;

  /// No description provided for @payouts.
  ///
  /// In en, this message translates to:
  /// **'Payouts'**
  String get payouts;

  /// No description provided for @earned.
  ///
  /// In en, this message translates to:
  /// **'Earned'**
  String get earned;

  /// No description provided for @paidOut.
  ///
  /// In en, this message translates to:
  /// **'Paid out'**
  String get paidOut;

  /// No description provided for @owedToYou.
  ///
  /// In en, this message translates to:
  /// **'Owed to you'**
  String get owedToYou;

  /// No description provided for @youOwe.
  ///
  /// In en, this message translates to:
  /// **'You owe Event 360 {amount}'**
  String youOwe(String amount);

  /// No description provided for @reconcileNote.
  ///
  /// In en, this message translates to:
  /// **'This is a sales breakdown; totals come from the ledger.'**
  String get reconcileNote;

  /// No description provided for @byEvent.
  ///
  /// In en, this message translates to:
  /// **'By event'**
  String get byEvent;

  /// No description provided for @salesBeforeRefunds.
  ///
  /// In en, this message translates to:
  /// **'Sales before refunds'**
  String get salesBeforeRefunds;

  /// No description provided for @payoutHistory.
  ///
  /// In en, this message translates to:
  /// **'Payout history'**
  String get payoutHistory;

  /// No description provided for @noPayouts.
  ///
  /// In en, this message translates to:
  /// **'No payouts yet.'**
  String get noPayouts;

  /// No description provided for @voided.
  ///
  /// In en, this message translates to:
  /// **'Voided'**
  String get voided;

  /// No description provided for @methodBANK.
  ///
  /// In en, this message translates to:
  /// **'Bank transfer'**
  String get methodBANK;

  /// No description provided for @methodOTHER.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get methodOTHER;

  /// No description provided for @reference.
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get reference;

  /// No description provided for @noSalesYet.
  ///
  /// In en, this message translates to:
  /// **'No sales yet'**
  String get noSalesYet;

  /// No description provided for @revenueCaption.
  ///
  /// In en, this message translates to:
  /// **'Ticket revenue is before discounts'**
  String get revenueCaption;

  /// No description provided for @refundedAmount.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get refundedAmount;

  /// No description provided for @discountsIncluded.
  ///
  /// In en, this message translates to:
  /// **'Discounts given (already taken off sales)'**
  String get discountsIncluded;

  /// No description provided for @balance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get balance;

  /// No description provided for @ticketCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 ticket} other{{countText} tickets}}'**
  String ticketCount(int count, String countText);

  /// No description provided for @sessionEnded.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again'**
  String get sessionEnded;

  /// No description provided for @noAccess.
  ///
  /// In en, this message translates to:
  /// **'You no longer have access to this'**
  String get noAccess;

  /// No description provided for @notAvailable.
  ///
  /// In en, this message translates to:
  /// **'This is no longer available'**
  String get notAvailable;

  /// No description provided for @ordersAndRegistrations.
  ///
  /// In en, this message translates to:
  /// **'Orders and registrations'**
  String get ordersAndRegistrations;

  /// No description provided for @promoCodeExists.
  ///
  /// In en, this message translates to:
  /// **'This code already exists for the event'**
  String get promoCodeExists;

  /// No description provided for @issueShort.
  ///
  /// In en, this message translates to:
  /// **'Issue'**
  String get issueShort;

  /// No description provided for @reasonSeatsNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Some of those seats are no longer free'**
  String get reasonSeatsNotAvailable;

  /// No description provided for @reasonSeatsNotHeld.
  ///
  /// In en, this message translates to:
  /// **'Hold those seats for guests first'**
  String get reasonSeatsNotHeld;

  /// No description provided for @reasonNoSeatMap.
  ///
  /// In en, this message translates to:
  /// **'This event has no seat map'**
  String get reasonNoSeatMap;

  /// No description provided for @reasonEventEnded.
  ///
  /// In en, this message translates to:
  /// **'This event has ended'**
  String get reasonEventEnded;

  /// No description provided for @reasonGuestAlreadyCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'This guest has already checked in'**
  String get reasonGuestAlreadyCheckedIn;

  /// No description provided for @reasonGuestAlreadyRevoked.
  ///
  /// In en, this message translates to:
  /// **'This ticket was already revoked'**
  String get reasonGuestAlreadyRevoked;

  /// No description provided for @reasonGuestTicketNotFound.
  ///
  /// In en, this message translates to:
  /// **'Guest ticket not found'**
  String get reasonGuestTicketNotFound;

  /// No description provided for @reasonNotCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'This ticket is not checked in'**
  String get reasonNotCheckedIn;

  /// No description provided for @somethingWentWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get somethingWentWrong;

  /// No description provided for @promoPercentRange.
  ///
  /// In en, this message translates to:
  /// **'Percent must be between 1 and 100'**
  String get promoPercentRange;

  /// No description provided for @promoDatesOrder.
  ///
  /// In en, this message translates to:
  /// **'The end must be after the start'**
  String get promoDatesOrder;

  /// No description provided for @announceNotPublished.
  ///
  /// In en, this message translates to:
  /// **'Announcements can only be sent for published events'**
  String get announceNotPublished;

  /// No description provided for @announceDailyLimit.
  ///
  /// In en, this message translates to:
  /// **'You can send at most 3 announcements a day for an event'**
  String get announceDailyLimit;

  /// No description provided for @groupsTitle.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get groupsTitle;

  /// No description provided for @groupsNone.
  ///
  /// In en, this message translates to:
  /// **'No groups'**
  String get groupsNone;

  /// No description provided for @groupsAll.
  ///
  /// In en, this message translates to:
  /// **'All groups'**
  String get groupsAll;

  /// No description provided for @groupsByHand.
  ///
  /// In en, this message translates to:
  /// **'Set by hand'**
  String get groupsByHand;

  /// No description provided for @groupsChange.
  ///
  /// In en, this message translates to:
  /// **'Change groups'**
  String get groupsChange;

  /// No description provided for @groupsReset.
  ///
  /// In en, this message translates to:
  /// **'Reset to ticket type'**
  String get groupsReset;

  /// No description provided for @groupsSave.
  ///
  /// In en, this message translates to:
  /// **'Save groups'**
  String get groupsSave;

  /// No description provided for @groupsPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Groups for {name}'**
  String groupsPickerTitle(String name);

  /// No description provided for @groupsPickerHint.
  ///
  /// In en, this message translates to:
  /// **'Tick the groups this guest belongs to. Nothing ticked means no group.'**
  String get groupsPickerHint;

  /// No description provided for @groupsNotEditable.
  ///
  /// In en, this message translates to:
  /// **'Groups can no longer be changed for this event.'**
  String get groupsNotEditable;

  /// No description provided for @groupsGone.
  ///
  /// In en, this message translates to:
  /// **'That group no longer exists. The list has been refreshed.'**
  String get groupsGone;

  /// No description provided for @groupsMovedOut.
  ///
  /// In en, this message translates to:
  /// **'Moved out of {group}'**
  String groupsMovedOut(String group);

  /// No description provided for @guestsCountGroup.
  ///
  /// In en, this message translates to:
  /// **'{group}: {inCount} of {total} checked in'**
  String guestsCountGroup(String group, String inCount, String total);

  /// No description provided for @guestsDetailFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the groups. Labels and the filter are hidden until it refreshes.'**
  String get guestsDetailFailed;

  /// No description provided for @communityTab.
  ///
  /// In en, this message translates to:
  /// **'Community'**
  String get communityTab;

  /// No description provided for @communitySettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Community settings'**
  String get communitySettingsTitle;

  /// No description provided for @communityModeOptIn.
  ///
  /// In en, this message translates to:
  /// **'Attendee list: only people who join'**
  String get communityModeOptIn;

  /// No description provided for @communityModeDefault.
  ///
  /// In en, this message translates to:
  /// **'Attendee list: listed by default'**
  String get communityModeDefault;

  /// No description provided for @communityNeedsOn.
  ///
  /// In en, this message translates to:
  /// **'Needs and leads posts: on'**
  String get communityNeedsOn;

  /// No description provided for @communityNeedsOff.
  ///
  /// In en, this message translates to:
  /// **'Needs and leads posts: off'**
  String get communityNeedsOff;

  /// No description provided for @communityCompaniesPublic.
  ///
  /// In en, this message translates to:
  /// **'Companies: visible to everyone'**
  String get communityCompaniesPublic;

  /// No description provided for @communityCompaniesTicketHolders.
  ///
  /// In en, this message translates to:
  /// **'Companies: ticket holders only'**
  String get communityCompaniesTicketHolders;

  /// No description provided for @communityPortalNote.
  ///
  /// In en, this message translates to:
  /// **'These settings are changed in the portal.'**
  String get communityPortalNote;

  /// No description provided for @communityPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get communityPeople;

  /// No description provided for @communityPosts.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get communityPosts;

  /// No description provided for @communitySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Name or company'**
  String get communitySearchHint;

  /// No description provided for @communityNoPeople.
  ///
  /// In en, this message translates to:
  /// **'Nobody matches.'**
  String get communityNoPeople;

  /// No description provided for @communityEmptyPage.
  ///
  /// In en, this message translates to:
  /// **'Nothing on this page yet. Load more to keep looking.'**
  String get communityEmptyPage;

  /// No description provided for @communityLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get communityLoadMore;

  /// No description provided for @communityDefaultMark.
  ///
  /// In en, this message translates to:
  /// **'Listed by default'**
  String get communityDefaultMark;

  /// No description provided for @communityNoName.
  ///
  /// In en, this message translates to:
  /// **'Name not shown'**
  String get communityNoName;

  /// No description provided for @communityRemovedTag.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get communityRemovedTag;

  /// No description provided for @communityNotListed.
  ///
  /// In en, this message translates to:
  /// **'Not listed'**
  String get communityNotListed;

  /// No description provided for @communityRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get communityRestore;

  /// No description provided for @communityRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get communityRemove;

  /// No description provided for @communityClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get communityClose;

  /// No description provided for @personRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from list'**
  String get personRemove;

  /// No description provided for @personRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this person from the list?'**
  String get personRemoveConfirm;

  /// No description provided for @personRemoveHint.
  ///
  /// In en, this message translates to:
  /// **'They and their posts disappear for ticket holders at once, and they cannot join again unless you restore them.'**
  String get personRemoveHint;

  /// No description provided for @personRestoreHint.
  ///
  /// In en, this message translates to:
  /// **'They are not listed again. They can join the list themselves if they wish.'**
  String get personRestoreHint;

  /// No description provided for @personContacts.
  ///
  /// In en, this message translates to:
  /// **'Contact details they chose to show'**
  String get personContacts;

  /// No description provided for @personNoContacts.
  ///
  /// In en, this message translates to:
  /// **'None shown.'**
  String get personNoContacts;

  /// No description provided for @communityPostNeed.
  ///
  /// In en, this message translates to:
  /// **'Looking for'**
  String get communityPostNeed;

  /// No description provided for @communityPostOffer.
  ///
  /// In en, this message translates to:
  /// **'Offering'**
  String get communityPostOffer;

  /// No description provided for @communityReportsN.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 report} other{{count} reports}}'**
  String communityReportsN(int count);

  /// No description provided for @communityPostByAuthor.
  ///
  /// In en, this message translates to:
  /// **'Deleted by the author'**
  String get communityPostByAuthor;

  /// No description provided for @communityRemovePost.
  ///
  /// In en, this message translates to:
  /// **'Remove post'**
  String get communityRemovePost;

  /// No description provided for @communityRemovePostConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove this post? Ticket holders will no longer see it. It cannot be undone here.'**
  String get communityRemovePostConfirm;

  /// No description provided for @communityNoPosts.
  ///
  /// In en, this message translates to:
  /// **'No posts.'**
  String get communityNoPosts;

  /// No description provided for @communityGone.
  ///
  /// In en, this message translates to:
  /// **'That is no longer there. The list was refreshed.'**
  String get communityGone;

  /// No description provided for @reasonViewLimit.
  ///
  /// In en, this message translates to:
  /// **'You have opened a lot of profiles today. Try again tomorrow.'**
  String get reasonViewLimit;

  /// No description provided for @tooManyRequests.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again in a moment.'**
  String get tooManyRequests;

  /// No description provided for @reasonCommunityOff.
  ///
  /// In en, this message translates to:
  /// **'Community is switched off for this event.'**
  String get reasonCommunityOff;

  /// No description provided for @reasonCommunityClosed.
  ///
  /// In en, this message translates to:
  /// **'The community for this event has closed.'**
  String get reasonCommunityClosed;

  /// No description provided for @communityUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Community isn\'t available for this event.'**
  String get communityUnavailable;

  /// No description provided for @seatsViewDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct sales'**
  String get seatsViewDirect;

  /// No description provided for @directSaleRecord.
  ///
  /// In en, this message translates to:
  /// **'Record a direct sale'**
  String get directSaleRecord;

  /// No description provided for @directSaleHelp.
  ///
  /// In en, this message translates to:
  /// **'For seats or tables you sold outside Event 360. The buyer finds the tickets in the Event 360 app after signing in with this number. No SMS is sent.'**
  String get directSaleHelp;

  /// No description provided for @buyerPhoneField.
  ///
  /// In en, this message translates to:
  /// **'Buyer phone'**
  String get buyerPhoneField;

  /// No description provided for @buyerNameField.
  ///
  /// In en, this message translates to:
  /// **'Buyer name or company'**
  String get buyerNameField;

  /// No description provided for @amountPaidField.
  ///
  /// In en, this message translates to:
  /// **'Amount paid (MMK)'**
  String get amountPaidField;

  /// No description provided for @amountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter the amount in whole kyats, 0 or more'**
  String get amountInvalid;

  /// No description provided for @methodField.
  ///
  /// In en, this message translates to:
  /// **'How was it paid?'**
  String get methodField;

  /// No description provided for @dsMethodBANK_TRANSFER.
  ///
  /// In en, this message translates to:
  /// **'Bank transfer'**
  String get dsMethodBANK_TRANSFER;

  /// No description provided for @dsMethodCASH.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get dsMethodCASH;

  /// No description provided for @dsMethodOTHER.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get dsMethodOTHER;

  /// No description provided for @saleNoteField.
  ///
  /// In en, this message translates to:
  /// **'Note (optional, e.g. invoice number)'**
  String get saleNoteField;

  /// No description provided for @directCheck.
  ///
  /// In en, this message translates to:
  /// **'Check the fee'**
  String get directCheck;

  /// No description provided for @directCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Check before saving'**
  String get directCheckTitle;

  /// No description provided for @directListed.
  ///
  /// In en, this message translates to:
  /// **'Listed price'**
  String get directListed;

  /// No description provided for @directRate.
  ///
  /// In en, this message translates to:
  /// **'Fee rate'**
  String get directRate;

  /// No description provided for @directRateValue.
  ///
  /// In en, this message translates to:
  /// **'{rate}% of the listed price'**
  String directRateValue(String rate);

  /// No description provided for @directFee.
  ///
  /// In en, this message translates to:
  /// **'Fee to Event 360'**
  String get directFee;

  /// No description provided for @directNoFee.
  ///
  /// In en, this message translates to:
  /// **'No fee for this sale'**
  String get directNoFee;

  /// No description provided for @directAmountTyped.
  ///
  /// In en, this message translates to:
  /// **'Amount you recorded'**
  String get directAmountTyped;

  /// No description provided for @directFeeNote.
  ///
  /// In en, this message translates to:
  /// **'The fee is worked out from the listed price, not from the amount you recorded. It is taken from what Event 360 owes you.'**
  String get directFeeNote;

  /// No description provided for @directSave.
  ///
  /// In en, this message translates to:
  /// **'Save direct sale'**
  String get directSave;

  /// No description provided for @directBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get directBack;

  /// No description provided for @directFeeChanged.
  ///
  /// In en, this message translates to:
  /// **'The fee changed since you checked it. Nothing was saved. Check the new fee and save again.'**
  String get directFeeChanged;

  /// No description provided for @directRecorded.
  ///
  /// In en, this message translates to:
  /// **'Direct sale saved'**
  String get directRecorded;

  /// No description provided for @directEmpty.
  ///
  /// In en, this message translates to:
  /// **'No direct sales yet'**
  String get directEmpty;

  /// No description provided for @directCancelSale.
  ///
  /// In en, this message translates to:
  /// **'Cancel sale'**
  String get directCancelSale;

  /// No description provided for @directKeepSale.
  ///
  /// In en, this message translates to:
  /// **'Keep the sale'**
  String get directKeepSale;

  /// No description provided for @directCancelAsk.
  ///
  /// In en, this message translates to:
  /// **'Cancel this sale? Its tickets stop working. What happens to the seats?'**
  String get directCancelAsk;

  /// No description provided for @directBackOnSale.
  ///
  /// In en, this message translates to:
  /// **'Put the seats back on sale'**
  String get directBackOnSale;

  /// No description provided for @directKeepHold.
  ///
  /// In en, this message translates to:
  /// **'Keep the seats on hold for me'**
  String get directKeepHold;

  /// No description provided for @directCancelDone.
  ///
  /// In en, this message translates to:
  /// **'Sale cancelled'**
  String get directCancelDone;

  /// No description provided for @directOutcomeOnSale.
  ///
  /// In en, this message translates to:
  /// **'Seats back on sale'**
  String get directOutcomeOnSale;

  /// No description provided for @directOutcomeOnHold.
  ///
  /// In en, this message translates to:
  /// **'Seats on hold'**
  String get directOutcomeOnHold;

  /// No description provided for @directRecordedBy.
  ///
  /// In en, this message translates to:
  /// **'Recorded by {name}'**
  String directRecordedBy(String name);

  /// No description provided for @directAmountLine.
  ///
  /// In en, this message translates to:
  /// **'Recorded amount {amount}'**
  String directAmountLine(String amount);

  /// No description provided for @directFeeLine.
  ///
  /// In en, this message translates to:
  /// **'Fee {fee} on a listed price of {listed}'**
  String directFeeLine(String fee, String listed);

  /// No description provided for @tableName.
  ///
  /// In en, this message translates to:
  /// **'Table {label}'**
  String tableName(String label);

  /// No description provided for @tablesAndPlacesSelected.
  ///
  /// In en, this message translates to:
  /// **'{tables, plural, =1{1 table} other{{tablesText} tables}} · {places, plural, =1{1 place} other{{placesText} places}} selected'**
  String tablesAndPlacesSelected(
    int tables,
    String tablesText,
    int places,
    String placesText,
  );

  /// No description provided for @tablesAndPlaces.
  ///
  /// In en, this message translates to:
  /// **'{tables, plural, =1{1 table} other{{tablesText} tables}} · {places, plural, =1{1 place} other{{placesText} places}}'**
  String tablesAndPlaces(
    int tables,
    String tablesText,
    int places,
    String placesText,
  );

  /// No description provided for @directTableLine.
  ///
  /// In en, this message translates to:
  /// **'{name} ({places, plural, =1{1 place} other{{placesText} places}})'**
  String directTableLine(String name, int places, String placesText);

  /// No description provided for @directSeatsLine.
  ///
  /// In en, this message translates to:
  /// **'{name} · {count, plural, =1{Seat} other{Seats}} {numbers}'**
  String directSeatsLine(String name, int count, String numbers);

  /// No description provided for @directSeatsTitle.
  ///
  /// In en, this message translates to:
  /// **'Places in this sale'**
  String get directSeatsTitle;

  /// No description provided for @revokeWholeTable.
  ///
  /// In en, this message translates to:
  /// **'Revoke whole table'**
  String get revokeWholeTable;

  /// No description provided for @revokeWholeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke all {count} guest tickets of {table}?'**
  String revokeWholeConfirm(String count, String table);

  /// No description provided for @paidOutside.
  ///
  /// In en, this message translates to:
  /// **'Paid outside Event 360'**
  String get paidOutside;

  /// No description provided for @paidOutsideLine.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 sale} other{{countText} sales}} · {places, plural, =1{1 place} other{{placesText} places}}'**
  String paidOutsideLine(
    int count,
    String countText,
    int places,
    String placesText,
  );

  /// No description provided for @paidOutsideCaption.
  ///
  /// In en, this message translates to:
  /// **'Amounts as you recorded them. Not part of sales, commission or what Event 360 owes you.'**
  String get paidOutsideCaption;

  /// No description provided for @tablesOf.
  ///
  /// In en, this message translates to:
  /// **'{sold} of {total} tables'**
  String tablesOf(String sold, String total);

  /// No description provided for @directFeesLabel.
  ///
  /// In en, this message translates to:
  /// **'Direct sale fees'**
  String get directFeesLabel;

  /// No description provided for @receivedLabel.
  ///
  /// In en, this message translates to:
  /// **'Payments received from you'**
  String get receivedLabel;

  /// No description provided for @owesNote.
  ///
  /// In en, this message translates to:
  /// **'Later online sales pay this down automatically.'**
  String get owesNote;

  /// No description provided for @reasonWholeTable.
  ///
  /// In en, this message translates to:
  /// **'A table is sold whole. Select all of it.'**
  String get reasonWholeTable;

  /// No description provided for @reasonTableInUse.
  ///
  /// In en, this message translates to:
  /// **'This table is held or sold, so it cannot be changed now.'**
  String get reasonTableInUse;

  /// No description provided for @reasonAlreadyCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Someone has already checked in with a ticket of this sale.'**
  String get reasonAlreadyCheckedIn;

  /// No description provided for @reasonFeeChanged.
  ///
  /// In en, this message translates to:
  /// **'The fee changed. Check it again.'**
  String get reasonFeeChanged;

  /// No description provided for @reasonEventStarted.
  ///
  /// In en, this message translates to:
  /// **'This event has started, so only Event 360 support can cancel this sale now.'**
  String get reasonEventStarted;

  /// No description provided for @reasonFeeNotPreviewed.
  ///
  /// In en, this message translates to:
  /// **'Check the fee before saving'**
  String get reasonFeeNotPreviewed;

  /// No description provided for @reasonDirectChanged.
  ///
  /// In en, this message translates to:
  /// **'This sale was changed by someone else. Refresh and try again.'**
  String get reasonDirectChanged;

  /// No description provided for @reasonDirectNotFound.
  ///
  /// In en, this message translates to:
  /// **'This sale could not be found.'**
  String get reasonDirectNotFound;

  /// No description provided for @reasonUnknownSeat.
  ///
  /// In en, this message translates to:
  /// **'One of those seats is not on this event\'s seat map.'**
  String get reasonUnknownSeat;

  /// No description provided for @pricePerTable.
  ///
  /// In en, this message translates to:
  /// **'{price} per table'**
  String pricePerTable(String price);

  /// No description provided for @reasonDirectCancelled.
  ///
  /// In en, this message translates to:
  /// **'This sale was already cancelled.'**
  String get reasonDirectCancelled;

  /// No description provided for @reasonSeatHasNoType.
  ///
  /// In en, this message translates to:
  /// **'Some of those seats have no ticket type yet.'**
  String get reasonSeatHasNoType;

  /// No description provided for @tableNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'This table isn\'t fully available'**
  String get tableNotAvailable;

  /// No description provided for @directCancelAskPlain.
  ///
  /// In en, this message translates to:
  /// **'Cancel this sale? Its tickets stop working.'**
  String get directCancelAskPlain;

  /// No description provided for @shGuestOf.
  ///
  /// In en, this message translates to:
  /// **'Guest of {host}'**
  String shGuestOf(String host);

  /// No description provided for @tcPaymentToE360.
  ///
  /// In en, this message translates to:
  /// **'Payment to Event 360'**
  String get tcPaymentToE360;
}

class _L10nDelegate extends LocalizationsDelegate<L10n> {
  const _L10nDelegate();

  @override
  Future<L10n> load(Locale locale) {
    return SynchronousFuture<L10n>(lookupL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'my'].contains(locale.languageCode);

  @override
  bool shouldReload(_L10nDelegate old) => false;
}

L10n lookupL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return L10nEn();
    case 'my':
      return L10nMy();
  }

  throw FlutterError(
    'L10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
