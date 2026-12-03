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
  /// **'Event 360'**
  String get appTitle;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @explore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get explore;

  /// No description provided for @myTickets.
  ///
  /// In en, this message translates to:
  /// **'My tickets'**
  String get myTickets;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @tabDiscover.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get tabDiscover;

  /// No description provided for @tabTickets.
  ///
  /// In en, this message translates to:
  /// **'Tickets'**
  String get tabTickets;

  /// No description provided for @tabAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get tabAccount;

  /// No description provided for @findThingsToDo.
  ///
  /// In en, this message translates to:
  /// **'Find things to do'**
  String get findThingsToDo;

  /// No description provided for @inCity.
  ///
  /// In en, this message translates to:
  /// **'in {city}'**
  String inCity(String city);

  /// No description provided for @inMyanmar.
  ///
  /// In en, this message translates to:
  /// **'in Myanmar'**
  String get inMyanmar;

  /// No description provided for @popular.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get popular;

  /// No description provided for @filters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filters;

  /// No description provided for @reservedSeating.
  ///
  /// In en, this message translates to:
  /// **'Reserved seating'**
  String get reservedSeating;

  /// No description provided for @switchLanguage.
  ///
  /// In en, this message translates to:
  /// **'Switch language'**
  String get switchLanguage;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search events'**
  String get searchHint;

  /// No description provided for @allCategories.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get allCategories;

  /// No description provided for @upcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming events'**
  String get upcoming;

  /// No description provided for @freeEvents.
  ///
  /// In en, this message translates to:
  /// **'Free events'**
  String get freeEvents;

  /// No description provided for @seeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get seeAll;

  /// No description provided for @noEvents.
  ///
  /// In en, this message translates to:
  /// **'No events found.'**
  String get noEvents;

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

  /// No description provided for @free.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get free;

  /// No description provided for @freeTicketsAvailable.
  ///
  /// In en, this message translates to:
  /// **'Free tickets available'**
  String get freeTicketsAvailable;

  /// No description provided for @soldOut.
  ///
  /// In en, this message translates to:
  /// **'Sold out'**
  String get soldOut;

  /// No description provided for @fromPrice.
  ///
  /// In en, this message translates to:
  /// **'From {price}'**
  String fromPrice(String price);

  /// No description provided for @mmk.
  ///
  /// In en, this message translates to:
  /// **'{amount} MMK'**
  String mmk(String amount);

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @registerFree.
  ///
  /// In en, this message translates to:
  /// **'Register for free'**
  String get registerFree;

  /// No description provided for @quantity.
  ///
  /// In en, this message translates to:
  /// **'Tickets'**
  String get quantity;

  /// No description provided for @perPersonLimit.
  ///
  /// In en, this message translates to:
  /// **'Up to {n} per person'**
  String perPersonLimit(int n);

  /// No description provided for @remaining.
  ///
  /// In en, this message translates to:
  /// **'{n} left'**
  String remaining(String n);

  /// No description provided for @remainingTables.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 table left} other{{n} tables left}}'**
  String remainingTables(int count, String n);

  /// No description provided for @tableLimitOrder.
  ///
  /// In en, this message translates to:
  /// **'You can buy up to {n} tables for this event'**
  String tableLimitOrder(String n);

  /// No description provided for @waitlistNoTables.
  ///
  /// In en, this message translates to:
  /// **'Waiting lists are not offered for tables'**
  String get waitlistNoTables;

  /// No description provided for @tickets.
  ///
  /// In en, this message translates to:
  /// **'Tickets'**
  String get tickets;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// No description provided for @organizer.
  ///
  /// In en, this message translates to:
  /// **'Organizer'**
  String get organizer;

  /// No description provided for @verified.
  ///
  /// In en, this message translates to:
  /// **'Verified organizer'**
  String get verified;

  /// No description provided for @venue.
  ///
  /// In en, this message translates to:
  /// **'Venue'**
  String get venue;

  /// No description provided for @formatOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get formatOnline;

  /// No description provided for @formatInPerson.
  ///
  /// In en, this message translates to:
  /// **'In person'**
  String get formatInPerson;

  /// No description provided for @formatHybrid.
  ///
  /// In en, this message translates to:
  /// **'In person + online'**
  String get formatHybrid;

  /// No description provided for @paidSoon.
  ///
  /// In en, this message translates to:
  /// **'Paid tickets will be available soon.'**
  String get paidSoon;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signInToRegister.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your phone number to register.'**
  String get signInToRegister;

  /// No description provided for @phoneNumber.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get phoneNumber;

  /// No description provided for @phoneHint.
  ///
  /// In en, this message translates to:
  /// **'09xxxxxxxxx'**
  String get phoneHint;

  /// No description provided for @sendCode.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get sendCode;

  /// No description provided for @codeSentTo.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code sent to {phone}'**
  String codeSentTo(String phone);

  /// No description provided for @code.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get code;

  /// No description provided for @verify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get verify;

  /// No description provided for @changeNumber.
  ///
  /// In en, this message translates to:
  /// **'Change number'**
  String get changeNumber;

  /// No description provided for @devCode.
  ///
  /// In en, this message translates to:
  /// **'Test environment code: {code}'**
  String devCode(String code);

  /// No description provided for @invalidPhone.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid Myanmar mobile number (09…)'**
  String get invalidPhone;

  /// No description provided for @invalidCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code'**
  String get invalidCode;

  /// No description provided for @tooManyCodes.
  ///
  /// In en, this message translates to:
  /// **'Too many codes requested. Please wait a few minutes.'**
  String get tooManyCodes;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {phone}'**
  String signedInAs(String phone);

  /// No description provided for @notSignedIn.
  ///
  /// In en, this message translates to:
  /// **'You are not signed in.'**
  String get notSignedIn;

  /// No description provided for @registered.
  ///
  /// In en, this message translates to:
  /// **'You\'re registered! 🎉'**
  String get registered;

  /// No description provided for @viewTickets.
  ///
  /// In en, this message translates to:
  /// **'View my tickets'**
  String get viewTickets;

  /// No description provided for @showAtEntrance.
  ///
  /// In en, this message translates to:
  /// **'Show this QR code at the entrance'**
  String get showAtEntrance;

  /// No description provided for @offlineReady.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get offlineReady;

  /// No description provided for @noTickets.
  ///
  /// In en, this message translates to:
  /// **'No tickets yet. Find an event to join!'**
  String get noTickets;

  /// No description provided for @past.
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get past;

  /// No description provided for @upcomingTickets.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get upcomingTickets;

  /// No description provided for @ticketCancelled.
  ///
  /// In en, this message translates to:
  /// **'This ticket is no longer valid'**
  String get ticketCancelled;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @freeOnly.
  ///
  /// In en, this message translates to:
  /// **'Free only'**
  String get freeOnly;

  /// No description provided for @city.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get city;

  /// No description provided for @anyCity.
  ///
  /// In en, this message translates to:
  /// **'Any city'**
  String get anyCity;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clearFilters;

  /// No description provided for @eventCancelled.
  ///
  /// In en, this message translates to:
  /// **'This event has been cancelled'**
  String get eventCancelled;

  /// No description provided for @eventEnded.
  ///
  /// In en, this message translates to:
  /// **'This event has ended'**
  String get eventEnded;

  /// No description provided for @chooseLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get chooseLanguage;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @addToCalendar.
  ///
  /// In en, this message translates to:
  /// **'Add to calendar'**
  String get addToCalendar;

  /// No description provided for @openInMaps.
  ///
  /// In en, this message translates to:
  /// **'Open in Maps'**
  String get openInMaps;

  /// No description provided for @schedule.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get schedule;

  /// No description provided for @lineup.
  ///
  /// In en, this message translates to:
  /// **'Lineup'**
  String get lineup;

  /// No description provided for @gallery.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get gallery;

  /// No description provided for @practicalInfo.
  ///
  /// In en, this message translates to:
  /// **'Practical info'**
  String get practicalInfo;

  /// No description provided for @ageLimit.
  ///
  /// In en, this message translates to:
  /// **'Ages {n}+'**
  String ageLimit(int n);

  /// No description provided for @dressCode.
  ///
  /// In en, this message translates to:
  /// **'Dress code'**
  String get dressCode;

  /// No description provided for @languages.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get languages;

  /// No description provided for @parking.
  ///
  /// In en, this message translates to:
  /// **'Parking'**
  String get parking;

  /// No description provided for @accessibility.
  ///
  /// In en, this message translates to:
  /// **'Accessibility'**
  String get accessibility;

  /// No description provided for @whatToBring.
  ///
  /// In en, this message translates to:
  /// **'What to bring'**
  String get whatToBring;

  /// No description provided for @faq.
  ///
  /// In en, this message translates to:
  /// **'FAQ'**
  String get faq;

  /// No description provided for @terms.
  ///
  /// In en, this message translates to:
  /// **'Terms & conditions'**
  String get terms;

  /// No description provided for @refundPolicy.
  ///
  /// In en, this message translates to:
  /// **'Refund policy'**
  String get refundPolicy;

  /// No description provided for @directions.
  ///
  /// In en, this message translates to:
  /// **'Getting there'**
  String get directions;

  /// No description provided for @viewOrganizer.
  ///
  /// In en, this message translates to:
  /// **'View organizer'**
  String get viewOrganizer;

  /// No description provided for @organizerEvents.
  ///
  /// In en, this message translates to:
  /// **'Upcoming events'**
  String get organizerEvents;

  /// No description provided for @website.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get website;

  /// No description provided for @facebook.
  ///
  /// In en, this message translates to:
  /// **'Facebook'**
  String get facebook;

  /// No description provided for @contact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get contact;

  /// No description provided for @noUpcomingEvents.
  ///
  /// In en, this message translates to:
  /// **'No upcoming events right now.'**
  String get noUpcomingEvents;

  /// No description provided for @watch.
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get watch;

  /// No description provided for @liveNow.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get liveNow;

  /// No description provided for @watchLive.
  ///
  /// In en, this message translates to:
  /// **'Watch live'**
  String get watchLive;

  /// No description provided for @recordingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Recordings'**
  String get recordingsTitle;

  /// No description provided for @startsAtTime.
  ///
  /// In en, this message translates to:
  /// **'Starts {time}'**
  String startsAtTime(String time);

  /// No description provided for @availableUntil.
  ///
  /// In en, this message translates to:
  /// **'Available until {date}'**
  String availableUntil(String date);

  /// No description provided for @needTicketToWatch.
  ///
  /// In en, this message translates to:
  /// **'Register for this event to watch.'**
  String get needTicketToWatch;

  /// No description provided for @notLiveNow.
  ///
  /// In en, this message translates to:
  /// **'This stream is not live right now.'**
  String get notLiveNow;

  /// No description provided for @otherDevice.
  ///
  /// In en, this message translates to:
  /// **'You started watching on another device, so playback here stopped.'**
  String get otherDevice;

  /// No description provided for @videoError.
  ///
  /// In en, this message translates to:
  /// **'The video could not be played. Check your connection and try again.'**
  String get videoError;

  /// No description provided for @liveEnded.
  ///
  /// In en, this message translates to:
  /// **'The live stream has ended. A recording may be available soon.'**
  String get liveEnded;

  /// No description provided for @getTickets.
  ///
  /// In en, this message translates to:
  /// **'Get tickets'**
  String get getTickets;

  /// No description provided for @checkout.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get checkout;

  /// No description provided for @total.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get total;

  /// No description provided for @payWith.
  ///
  /// In en, this message translates to:
  /// **'Pay with'**
  String get payWith;

  /// No description provided for @payNow.
  ///
  /// In en, this message translates to:
  /// **'Pay {amount}'**
  String payNow(String amount);

  /// No description provided for @holdExpiresIn.
  ///
  /// In en, this message translates to:
  /// **'Tickets held for {time}'**
  String holdExpiresIn(String time);

  /// No description provided for @waitingForPayment.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your payment…'**
  String get waitingForPayment;

  /// No description provided for @waitingHint.
  ///
  /// In en, this message translates to:
  /// **'Finish paying in your wallet app, then come back here. This page updates by itself.'**
  String get waitingHint;

  /// No description provided for @openWalletAgain.
  ///
  /// In en, this message translates to:
  /// **'Open payment page again'**
  String get openWalletAgain;

  /// No description provided for @scanToPay.
  ///
  /// In en, this message translates to:
  /// **'Scan this QR with your wallet app'**
  String get scanToPay;

  /// No description provided for @paymentReceived.
  ///
  /// In en, this message translates to:
  /// **'Payment received. Your tickets are ready.'**
  String get paymentReceived;

  /// No description provided for @holdExpired.
  ///
  /// In en, this message translates to:
  /// **'The hold expired before payment arrived. If you paid, you will be refunded or get your tickets shortly.'**
  String get holdExpired;

  /// No description provided for @startAgain.
  ///
  /// In en, this message translates to:
  /// **'Start again'**
  String get startAgain;

  /// No description provided for @cancelOrder.
  ///
  /// In en, this message translates to:
  /// **'Cancel order'**
  String get cancelOrder;

  /// No description provided for @orderCancelled.
  ///
  /// In en, this message translates to:
  /// **'Order cancelled.'**
  String get orderCancelled;

  /// No description provided for @paymentNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'No payment method is available right now.'**
  String get paymentNotAvailable;

  /// No description provided for @continuePayment.
  ///
  /// In en, this message translates to:
  /// **'Continue payment'**
  String get continuePayment;

  /// No description provided for @pendingPayments.
  ///
  /// In en, this message translates to:
  /// **'Awaiting payment'**
  String get pendingPayments;

  /// No description provided for @ticketRefunded.
  ///
  /// In en, this message translates to:
  /// **'This ticket was refunded.'**
  String get ticketRefunded;

  /// No description provided for @choosePayment.
  ///
  /// In en, this message translates to:
  /// **'Choose how to pay'**
  String get choosePayment;

  /// No description provided for @orderSummary.
  ///
  /// In en, this message translates to:
  /// **'{qty} × {name}'**
  String orderSummary(String qty, String name);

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
  /// **'No notifications yet. Ticket updates, reminders and organizer announcements will appear here.'**
  String get noNotifications;

  /// No description provided for @promoCode.
  ///
  /// In en, this message translates to:
  /// **'Promo code'**
  String get promoCode;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @addPromoCode.
  ///
  /// In en, this message translates to:
  /// **'Add promo code'**
  String get addPromoCode;

  /// No description provided for @removePromo.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removePromo;

  /// No description provided for @promoInvalid.
  ///
  /// In en, this message translates to:
  /// **'This code is not valid'**
  String get promoInvalid;

  /// No description provided for @promoUsedUp.
  ///
  /// In en, this message translates to:
  /// **'This code has been used up'**
  String get promoUsedUp;

  /// No description provided for @promoExpired.
  ///
  /// In en, this message translates to:
  /// **'This code has expired'**
  String get promoExpired;

  /// No description provided for @promoNotStarted.
  ///
  /// In en, this message translates to:
  /// **'This code is not active yet'**
  String get promoNotStarted;

  /// No description provided for @promoNotApplicable.
  ///
  /// In en, this message translates to:
  /// **'This code does not apply to these tickets'**
  String get promoNotApplicable;

  /// No description provided for @priceRisesTo.
  ///
  /// In en, this message translates to:
  /// **'Price rises to {price} on {date}'**
  String priceRisesTo(String price, String date);

  /// No description provided for @groupDiscountLine.
  ///
  /// In en, this message translates to:
  /// **'Group discount −{amount}'**
  String groupDiscountLine(String amount);

  /// No description provided for @groupDiscountHint.
  ///
  /// In en, this message translates to:
  /// **'Buy {n}+ tickets to save {percent}%'**
  String groupDiscountHint(int n, String percent);

  /// No description provided for @promoLostToGroup.
  ///
  /// In en, this message translates to:
  /// **'Your code isn\'t applied — the group discount is bigger'**
  String get promoLostToGroup;

  /// No description provided for @promoChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking your code…'**
  String get promoChecking;

  /// No description provided for @promoApplied.
  ///
  /// In en, this message translates to:
  /// **'Code applied: {amount} off'**
  String promoApplied(String amount);

  /// No description provided for @discount.
  ///
  /// In en, this message translates to:
  /// **'Discount'**
  String get discount;

  /// No description provided for @transferTicket.
  ///
  /// In en, this message translates to:
  /// **'Send to someone'**
  String get transferTicket;

  /// No description provided for @transferHint.
  ///
  /// In en, this message translates to:
  /// **'Enter the Myanmar phone number of the person who will use this ticket. Your QR stops working and they will find the ticket in the app after signing in with that number.'**
  String get transferHint;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @eventGuide.
  ///
  /// In en, this message translates to:
  /// **'Event guide'**
  String get eventGuide;

  /// No description provided for @happeningToday.
  ///
  /// In en, this message translates to:
  /// **'Happening today'**
  String get happeningToday;

  /// No description provided for @openGuide.
  ///
  /// In en, this message translates to:
  /// **'Open your guide'**
  String get openGuide;

  /// No description provided for @todayMore.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{+{n} more}}'**
  String todayMore(int count, String n);

  /// No description provided for @checkedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in'**
  String get checkedIn;

  /// No description provided for @checkedInAt.
  ///
  /// In en, this message translates to:
  /// **'Checked in at {time}'**
  String checkedInAt(String time);

  /// No description provided for @ticketUsed.
  ///
  /// In en, this message translates to:
  /// **'This ticket has been used to enter'**
  String get ticketUsed;

  /// No description provided for @ticketStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get ticketStatusCancelled;

  /// No description provided for @ticketStatusRefunded.
  ///
  /// In en, this message translates to:
  /// **'Refunded'**
  String get ticketStatusRefunded;

  /// No description provided for @transferDone.
  ///
  /// In en, this message translates to:
  /// **'Ticket sent to {phone}'**
  String transferDone(String phone);

  /// No description provided for @chooseSeats.
  ///
  /// In en, this message translates to:
  /// **'Choose seats'**
  String get chooseSeats;

  /// No description provided for @seatPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your seats'**
  String get seatPickerTitle;

  /// No description provided for @standingTickets.
  ///
  /// In en, this message translates to:
  /// **'Standing tickets'**
  String get standingTickets;

  /// No description provided for @chooseTicketKind.
  ///
  /// In en, this message translates to:
  /// **'Choose ticket type'**
  String get chooseTicketKind;

  /// No description provided for @tapSeatHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a seat to select it'**
  String get tapSeatHint;

  /// No description provided for @zoomToPick.
  ///
  /// In en, this message translates to:
  /// **'Zoom in to pick seats, or tap a section'**
  String get zoomToPick;

  /// No description provided for @bestAvailable.
  ///
  /// In en, this message translates to:
  /// **'Best available'**
  String get bestAvailable;

  /// No description provided for @bestAvailableHint.
  ///
  /// In en, this message translates to:
  /// **'We\'ll pick the best seats together that are still free.'**
  String get bestAvailableHint;

  /// No description provided for @findSeats.
  ///
  /// In en, this message translates to:
  /// **'Find seats'**
  String get findSeats;

  /// No description provided for @ticketTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Ticket type'**
  String get ticketTypeLabel;

  /// No description provided for @seatLimit.
  ///
  /// In en, this message translates to:
  /// **'You can choose up to {n} seats'**
  String seatLimit(int n);

  /// No description provided for @seatsJustTaken.
  ///
  /// In en, this message translates to:
  /// **'Just taken: {seats}. They were removed from your choice. Pick others to continue.'**
  String seatsJustTaken(String seats);

  /// No description provided for @seatNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'That seat isn\'t available'**
  String get seatNotAvailable;

  /// No description provided for @seatsChosen.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 seat} other{{n} seats}}'**
  String seatsChosen(int n);

  /// No description provided for @moreSeats.
  ///
  /// In en, this message translates to:
  /// **'+{n} more'**
  String moreSeats(int n);

  /// No description provided for @legendYours.
  ///
  /// In en, this message translates to:
  /// **'Yours'**
  String get legendYours;

  /// No description provided for @legendTaken.
  ///
  /// In en, this message translates to:
  /// **'Taken'**
  String get legendTaken;

  /// No description provided for @legendWheelchair.
  ///
  /// In en, this message translates to:
  /// **'Wheelchair space'**
  String get legendWheelchair;

  /// No description provided for @legendRestricted.
  ///
  /// In en, this message translates to:
  /// **'Restricted view'**
  String get legendRestricted;

  /// No description provided for @complimentary.
  ///
  /// In en, this message translates to:
  /// **'Complimentary'**
  String get complimentary;

  /// No description provided for @complimentaryLabel.
  ///
  /// In en, this message translates to:
  /// **'Complimentary · {label}'**
  String complimentaryLabel(String label);

  /// No description provided for @cancelTicket.
  ///
  /// In en, this message translates to:
  /// **'Cancel ticket'**
  String get cancelTicket;

  /// No description provided for @cancelTicketTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel this ticket?'**
  String get cancelTicketTitle;

  /// No description provided for @cancelTicketBody.
  ///
  /// In en, this message translates to:
  /// **'Your seat goes back on sale. This can\'t be undone.'**
  String get cancelTicketBody;

  /// No description provided for @keepTicket.
  ///
  /// In en, this message translates to:
  /// **'Keep ticket'**
  String get keepTicket;

  /// No description provided for @ticketCancelledDone.
  ///
  /// In en, this message translates to:
  /// **'Ticket cancelled'**
  String get ticketCancelledDone;

  /// No description provided for @joinWaitlist.
  ///
  /// In en, this message translates to:
  /// **'Join waitlist'**
  String get joinWaitlist;

  /// No description provided for @waitlistSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Join the waitlist'**
  String get waitlistSheetTitle;

  /// No description provided for @waitlistHint.
  ///
  /// In en, this message translates to:
  /// **'If tickets come back we\'ll tell you, and you\'ll have 30 minutes to buy them.'**
  String get waitlistHint;

  /// No description provided for @waitlistJoinAction.
  ///
  /// In en, this message translates to:
  /// **'Join the line'**
  String get waitlistJoinAction;

  /// No description provided for @waitlistPosition.
  ///
  /// In en, this message translates to:
  /// **'You\'re #{n} in line'**
  String waitlistPosition(int n);

  /// No description provided for @leaveWaitlist.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leaveWaitlist;

  /// No description provided for @waitlistLeft.
  ///
  /// In en, this message translates to:
  /// **'You left the waitlist'**
  String get waitlistLeft;

  /// No description provided for @waitlistOfferedInline.
  ///
  /// In en, this message translates to:
  /// **'Tickets are reserved for you'**
  String get waitlistOfferedInline;

  /// No description provided for @buyNow.
  ///
  /// In en, this message translates to:
  /// **'Buy now'**
  String get buyNow;

  /// No description provided for @offerBanner.
  ///
  /// In en, this message translates to:
  /// **'Tickets are waiting for you — {time} left'**
  String offerBanner(String time);

  /// No description provided for @offerSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Your reserved tickets'**
  String get offerSheetTitle;

  /// No description provided for @offerSheetHint.
  ///
  /// In en, this message translates to:
  /// **'You can buy up to {n} now · {time} left'**
  String offerSheetHint(int n, String time);

  /// No description provided for @offerEnded.
  ///
  /// In en, this message translates to:
  /// **'This offer has ended'**
  String get offerEnded;

  /// No description provided for @reservedForYou.
  ///
  /// In en, this message translates to:
  /// **'Reserved for you'**
  String get reservedForYou;

  /// No description provided for @reservedForYouLeft.
  ///
  /// In en, this message translates to:
  /// **'Reserved for you · {time} left'**
  String reservedForYouLeft(String time);

  /// No description provided for @waitlistClosed.
  ///
  /// In en, this message translates to:
  /// **'The waitlist is closed'**
  String get waitlistClosed;

  /// No description provided for @waitlistPaused.
  ///
  /// In en, this message translates to:
  /// **'The waitlist is paused while the event is being reviewed'**
  String get waitlistPaused;

  /// No description provided for @waitlistAlreadyIn.
  ///
  /// In en, this message translates to:
  /// **'You are already on this waitlist'**
  String get waitlistAlreadyIn;

  /// No description provided for @waitlistNotSoldOut.
  ///
  /// In en, this message translates to:
  /// **'These tickets are not sold out: you can buy them now'**
  String get waitlistNotSoldOut;

  /// No description provided for @waitlistLimit.
  ///
  /// In en, this message translates to:
  /// **'You have reached the per-person ticket limit for this type'**
  String get waitlistLimit;

  /// No description provided for @offerClosed.
  ///
  /// In en, this message translates to:
  /// **'This offer is no longer open'**
  String get offerClosed;

  /// No description provided for @waitlistNotIn.
  ///
  /// In en, this message translates to:
  /// **'You are not on this waitlist'**
  String get waitlistNotIn;

  /// No description provided for @waitlistGenericError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get waitlistGenericError;

  /// No description provided for @waitlistCheckoutPending.
  ///
  /// In en, this message translates to:
  /// **'Finish or cancel the checkout from your waitlist offer first'**
  String get waitlistCheckoutPending;

  /// No description provided for @offerTotalEstimate.
  ///
  /// In en, this message translates to:
  /// **'Estimated total'**
  String get offerTotalEstimate;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @goodToKnow.
  ///
  /// In en, this message translates to:
  /// **'Good to know'**
  String get goodToKnow;

  /// No description provided for @readMore.
  ///
  /// In en, this message translates to:
  /// **'Read more'**
  String get readMore;

  /// No description provided for @continueToPayment.
  ///
  /// In en, this message translates to:
  /// **'Continue to payment'**
  String get continueToPayment;

  /// No description provided for @byOrganizer.
  ///
  /// In en, this message translates to:
  /// **'By {name}'**
  String byOrganizer(String name);

  /// No description provided for @priceRiseSoon.
  ///
  /// In en, this message translates to:
  /// **'Price rises soon'**
  String get priceRiseSoon;

  /// No description provided for @priceRiseCard.
  ///
  /// In en, this message translates to:
  /// **'{type} goes to {price} on {date}'**
  String priceRiseCard(String type, String price, String date);

  /// No description provided for @groupDiscountTitle.
  ///
  /// In en, this message translates to:
  /// **'Group discount'**
  String get groupDiscountTitle;

  /// No description provided for @groupTierLine.
  ///
  /// In en, this message translates to:
  /// **'{n}+ tickets: {percent}% off'**
  String groupTierLine(int n, String percent);

  /// No description provided for @ticketsTotal.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 ticket} other{{n} tickets}} · Total'**
  String ticketsTotal(int n);

  /// No description provided for @fewerTickets.
  ///
  /// In en, this message translates to:
  /// **'One fewer {type} ticket'**
  String fewerTickets(String type);

  /// No description provided for @moreTickets.
  ///
  /// In en, this message translates to:
  /// **'One more {type} ticket'**
  String moreTickets(String type);

  /// No description provided for @ticketDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get ticketDate;

  /// No description provided for @ticketTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get ticketTime;

  /// No description provided for @ticketSeatLabel.
  ///
  /// In en, this message translates to:
  /// **'Seat'**
  String get ticketSeatLabel;

  /// No description provided for @ticketKind.
  ///
  /// In en, this message translates to:
  /// **'Ticket'**
  String get ticketKind;

  /// No description provided for @getDirections.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get getDirections;

  /// No description provided for @openFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open that. Try again.'**
  String get openFailed;

  /// No description provided for @guideStartsInDays.
  ///
  /// In en, this message translates to:
  /// **'Starts in {count, plural, =1{1 day} other{{n} days}}'**
  String guideStartsInDays(int count, String n);

  /// No description provided for @guideStartsInHours.
  ///
  /// In en, this message translates to:
  /// **'Starts in {count, plural, =1{1 hour} other{{n} hours}}'**
  String guideStartsInHours(int count, String n);

  /// No description provided for @guideStartsInMinutes.
  ///
  /// In en, this message translates to:
  /// **'Starts in {count, plural, =1{1 minute} other{{n} minutes}}'**
  String guideStartsInMinutes(int count, String n);

  /// No description provided for @guideOnNow.
  ///
  /// In en, this message translates to:
  /// **'On now'**
  String get guideOnNow;

  /// No description provided for @guideEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get guideEnded;

  /// No description provided for @guideCancelled.
  ///
  /// In en, this message translates to:
  /// **'This event was cancelled'**
  String get guideCancelled;

  /// No description provided for @yourTickets.
  ///
  /// In en, this message translates to:
  /// **'Your tickets'**
  String get yourTickets;

  /// No description provided for @showTicket.
  ///
  /// In en, this message translates to:
  /// **'Show ticket'**
  String get showTicket;

  /// No description provided for @nowTitle.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get nowTitle;

  /// No description provided for @nextTitle.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get nextTitle;

  /// No description provided for @fullSchedule.
  ///
  /// In en, this message translates to:
  /// **'Full schedule'**
  String get fullSchedule;

  /// No description provided for @announcements.
  ///
  /// In en, this message translates to:
  /// **'Announcements'**
  String get announcements;

  /// No description provided for @guideThanks.
  ///
  /// In en, this message translates to:
  /// **'Thank you for coming'**
  String get guideThanks;

  /// No description provided for @savedCopy.
  ///
  /// In en, this message translates to:
  /// **'Saved copy · updated {time}. Newer announcements may exist.'**
  String savedCopy(String time);

  /// No description provided for @neverSaved.
  ///
  /// In en, this message translates to:
  /// **'Connect once to save this event for offline use.'**
  String get neverSaved;

  /// No description provided for @needsConnection.
  ///
  /// In en, this message translates to:
  /// **'Needs a connection'**
  String get needsConnection;

  /// No description provided for @guideGone.
  ///
  /// In en, this message translates to:
  /// **'This event is no longer available'**
  String get guideGone;

  /// No description provided for @guideStreamNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Stream not started yet'**
  String get guideStreamNotStarted;

  /// No description provided for @searchThisEvent.
  ///
  /// In en, this message translates to:
  /// **'Search this event'**
  String get searchThisEvent;

  /// No description provided for @searchEventHint.
  ///
  /// In en, this message translates to:
  /// **'Sessions, line-up, questions'**
  String get searchEventHint;

  /// No description provided for @searchNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found for “{query}”'**
  String searchNoResults(String query);

  /// No description provided for @ticketsUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get ticketsUpdating;

  /// No description provided for @myProgramme.
  ///
  /// In en, this message translates to:
  /// **'My programme'**
  String get myProgramme;

  /// No description provided for @allSessions.
  ///
  /// In en, this message translates to:
  /// **'All sessions'**
  String get allSessions;

  /// No description provided for @doorsAt.
  ///
  /// In en, this message translates to:
  /// **'Doors {time}'**
  String doorsAt(String time);

  /// No description provided for @whatToWear.
  ///
  /// In en, this message translates to:
  /// **'What to wear'**
  String get whatToWear;

  /// No description provided for @speakers.
  ///
  /// In en, this message translates to:
  /// **'Speakers'**
  String get speakers;

  /// No description provided for @programmeTitle.
  ///
  /// In en, this message translates to:
  /// **'Programme'**
  String get programmeTitle;

  /// No description provided for @fullProgramme.
  ///
  /// In en, this message translates to:
  /// **'Full programme'**
  String get fullProgramme;

  /// No description provided for @sessionFor.
  ///
  /// In en, this message translates to:
  /// **'For'**
  String get sessionFor;

  /// No description provided for @sessionNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get sessionNote;

  /// No description provided for @programmeNothingMine.
  ///
  /// In en, this message translates to:
  /// **'Nothing for you on this day.'**
  String get programmeNothingMine;

  /// No description provided for @programmeNothing.
  ///
  /// In en, this message translates to:
  /// **'No sessions on this day.'**
  String get programmeNothing;

  /// No description provided for @sessionGone.
  ///
  /// In en, this message translates to:
  /// **'This session is no longer on the programme.'**
  String get sessionGone;

  /// No description provided for @performerSessions.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get performerSessions;

  /// No description provided for @infoTitle.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get infoTitle;

  /// No description provided for @emergency.
  ///
  /// In en, this message translates to:
  /// **'Emergency'**
  String get emergency;

  /// No description provided for @eventTeam.
  ///
  /// In en, this message translates to:
  /// **'Event team'**
  String get eventTeam;

  /// No description provided for @searchDayNotes.
  ///
  /// In en, this message translates to:
  /// **'Day introductions'**
  String get searchDayNotes;

  /// No description provided for @searchGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get searchGroups;

  /// No description provided for @infoCallNumber.
  ///
  /// In en, this message translates to:
  /// **'Call {number}'**
  String infoCallNumber(String number);

  /// No description provided for @myProfile.
  ///
  /// In en, this message translates to:
  /// **'My profile'**
  String get myProfile;

  /// No description provided for @myProfileHint.
  ///
  /// In en, this message translates to:
  /// **'What other attendees can see about you'**
  String get myProfileHint;

  /// No description provided for @profileIntro.
  ///
  /// In en, this message translates to:
  /// **'Other attendees see only what you tick. Your account\'s phone number is never shown. A contact number you add and tick is.'**
  String get profileIntro;

  /// No description provided for @profileName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get profileName;

  /// No description provided for @profileNameHelp.
  ///
  /// In en, this message translates to:
  /// **'Shown on attendee lists. Organizers see it too.'**
  String get profileNameHelp;

  /// No description provided for @profileNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your name.'**
  String get profileNameRequired;

  /// No description provided for @profileNamePhone.
  ///
  /// In en, this message translates to:
  /// **'Use a name, not a phone number.'**
  String get profileNamePhone;

  /// No description provided for @profileNameLong.
  ///
  /// In en, this message translates to:
  /// **'At most 60 characters.'**
  String get profileNameLong;

  /// No description provided for @profileCompany.
  ///
  /// In en, this message translates to:
  /// **'Company'**
  String get profileCompany;

  /// No description provided for @profileJobTitle.
  ///
  /// In en, this message translates to:
  /// **'Job title'**
  String get profileJobTitle;

  /// No description provided for @profileHeadline.
  ///
  /// In en, this message translates to:
  /// **'A short line about you'**
  String get profileHeadline;

  /// No description provided for @profileShowThis.
  ///
  /// In en, this message translates to:
  /// **'Show to other attendees'**
  String get profileShowThis;

  /// No description provided for @profilePhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get profilePhoto;

  /// No description provided for @profilePhotoChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get profilePhotoChoose;

  /// No description provided for @profilePhotoChange.
  ///
  /// In en, this message translates to:
  /// **'Change photo'**
  String get profilePhotoChange;

  /// No description provided for @profilePhotoRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get profilePhotoRemove;

  /// No description provided for @profilePhotoTooBig.
  ///
  /// In en, this message translates to:
  /// **'That photo is over 5 MB. Choose a smaller one.'**
  String get profilePhotoTooBig;

  /// No description provided for @profilePhotoBadType.
  ///
  /// In en, this message translates to:
  /// **'Only JPEG, PNG or WebP photos can be used.'**
  String get profilePhotoBadType;

  /// No description provided for @profilePhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be uploaded.'**
  String get profilePhotoFailed;

  /// No description provided for @profileContacts.
  ///
  /// In en, this message translates to:
  /// **'Ways to reach you'**
  String get profileContacts;

  /// No description provided for @profileContactsHint.
  ///
  /// In en, this message translates to:
  /// **'Up to 3. Other attendees use them outside the app.'**
  String get profileContactsHint;

  /// No description provided for @contactEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get contactEmail;

  /// No description provided for @contactPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get contactPhone;

  /// No description provided for @contactLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get contactLink;

  /// No description provided for @contactValueEmail.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get contactValueEmail;

  /// No description provided for @contactValuePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone number (your own, to be shown)'**
  String get contactValuePhone;

  /// No description provided for @contactValueLink.
  ///
  /// In en, this message translates to:
  /// **'Web link, starting with https://'**
  String get contactValueLink;

  /// No description provided for @contactLabel.
  ///
  /// In en, this message translates to:
  /// **'Label (optional)'**
  String get contactLabel;

  /// No description provided for @contactAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a contact'**
  String get contactAdd;

  /// No description provided for @contactRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove this contact'**
  String get contactRemove;

  /// No description provided for @contactBad.
  ///
  /// In en, this message translates to:
  /// **'Check this contact detail.'**
  String get contactBad;

  /// No description provided for @profileSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get profileSave;

  /// No description provided for @profileSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get profileSaved;

  /// No description provided for @profileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save. Check your connection and try again.'**
  String get profileSaveFailed;

  /// No description provided for @profileDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete my profile'**
  String get profileDelete;

  /// No description provided for @profileDeleteAsk.
  ///
  /// In en, this message translates to:
  /// **'Delete your profile?'**
  String get profileDeleteAsk;

  /// No description provided for @profileDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'You will be removed from every attendee list and your posts will go. Your name stays on your account.'**
  String get profileDeleteBody;

  /// No description provided for @profileDeleteYes.
  ///
  /// In en, this message translates to:
  /// **'Delete profile'**
  String get profileDeleteYes;

  /// No description provided for @profileListedHeading.
  ///
  /// In en, this message translates to:
  /// **'Where you are listed'**
  String get profileListedHeading;

  /// No description provided for @communityTitle.
  ///
  /// In en, this message translates to:
  /// **'Community'**
  String get communityTitle;

  /// No description provided for @communityAttendees.
  ///
  /// In en, this message translates to:
  /// **'Who\'s attending'**
  String get communityAttendees;

  /// No description provided for @communityAttendeesCount.
  ///
  /// In en, this message translates to:
  /// **'Who\'s attending ({count})'**
  String communityAttendeesCount(String count);

  /// No description provided for @communityConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to see this'**
  String get communityConnect;

  /// No description provided for @communityTryAgain.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work. Check your connection and try again.'**
  String get communityTryAgain;

  /// No description provided for @communityJoin.
  ///
  /// In en, this message translates to:
  /// **'Join the list'**
  String get communityJoin;

  /// No description provided for @communityJoinBody.
  ///
  /// In en, this message translates to:
  /// **'Let other attendees find you. You choose what they see.'**
  String get communityJoinBody;

  /// No description provided for @communityListed.
  ///
  /// In en, this message translates to:
  /// **'You are listed'**
  String get communityListed;

  /// No description provided for @communityListedByName.
  ///
  /// In en, this message translates to:
  /// **'You are listed by name'**
  String get communityListedByName;

  /// No description provided for @communityHideMe.
  ///
  /// In en, this message translates to:
  /// **'Hide me'**
  String get communityHideMe;

  /// No description provided for @communityRemoved.
  ///
  /// In en, this message translates to:
  /// **'The organizer removed you from this list.'**
  String get communityRemoved;

  /// No description provided for @communityClosed.
  ///
  /// In en, this message translates to:
  /// **'This list has closed.'**
  String get communityClosed;

  /// No description provided for @communityYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get communityYou;

  /// No description provided for @joinShows.
  ///
  /// In en, this message translates to:
  /// **'Other attendees will see'**
  String get joinShows;

  /// No description provided for @joinNameOnly.
  ///
  /// In en, this message translates to:
  /// **'Only your name. You can add more in My profile.'**
  String get joinNameOnly;

  /// No description provided for @joinEditProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit my profile'**
  String get joinEditProfile;

  /// No description provided for @joinNameNeeded.
  ///
  /// In en, this message translates to:
  /// **'Add your name first. It is shown on the attendee list.'**
  String get joinNameNeeded;

  /// No description provided for @joinSaveAndJoin.
  ///
  /// In en, this message translates to:
  /// **'Save name and join'**
  String get joinSaveAndJoin;

  /// No description provided for @joinYourPhoto.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get joinYourPhoto;

  /// No description provided for @attendeesSearch.
  ///
  /// In en, this message translates to:
  /// **'Search by name or company'**
  String get attendeesSearch;

  /// No description provided for @attendeesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No one is on the list yet.'**
  String get attendeesEmpty;

  /// No description provided for @attendeesNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No one matches \"{q}\".'**
  String attendeesNoMatch(String q);

  /// No description provided for @attendeesMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get attendeesMore;

  /// No description provided for @personNoDetails.
  ///
  /// In en, this message translates to:
  /// **'{name} has not added any details.'**
  String personNoDetails(String name);

  /// No description provided for @personContact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get personContact;

  /// No description provided for @personGone.
  ///
  /// In en, this message translates to:
  /// **'This person is no longer on the list.'**
  String get personGone;

  /// No description provided for @listedNotice.
  ///
  /// In en, this message translates to:
  /// **'This event lists attendees by name to other attendees. You can hide yourself at any time.'**
  String get listedNotice;

  /// No description provided for @profileDeleted.
  ///
  /// In en, this message translates to:
  /// **'Your profile was deleted.'**
  String get profileDeleted;

  /// No description provided for @profileNameChars.
  ///
  /// In en, this message translates to:
  /// **'This name has characters that cannot be used.'**
  String get profileNameChars;

  /// No description provided for @profileSaveRejected.
  ///
  /// In en, this message translates to:
  /// **'Some details were not accepted. Check them and try again.'**
  String get profileSaveRejected;

  /// No description provided for @communityCompanies.
  ///
  /// In en, this message translates to:
  /// **'Companies'**
  String get communityCompanies;

  /// No description provided for @communityCompaniesCount.
  ///
  /// In en, this message translates to:
  /// **'Companies ({count})'**
  String communityCompaniesCount(String count);

  /// No description provided for @communityNeeds.
  ///
  /// In en, this message translates to:
  /// **'Needs and leads'**
  String get communityNeeds;

  /// No description provided for @communityNeedsCount.
  ///
  /// In en, this message translates to:
  /// **'Needs and leads ({count})'**
  String communityNeedsCount(String count);

  /// No description provided for @companiesAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get companiesAll;

  /// No description provided for @companyWebsite.
  ///
  /// In en, this message translates to:
  /// **'Visit website'**
  String get companyWebsite;

  /// No description provided for @companyGone.
  ///
  /// In en, this message translates to:
  /// **'This company is no longer listed.'**
  String get companyGone;

  /// No description provided for @needsLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for'**
  String get needsLooking;

  /// No description provided for @needsOffering.
  ///
  /// In en, this message translates to:
  /// **'Offering'**
  String get needsOffering;

  /// No description provided for @needsEmptyLooking.
  ///
  /// In en, this message translates to:
  /// **'No one is looking for anything yet.'**
  String get needsEmptyLooking;

  /// No description provided for @needsEmptyOffering.
  ///
  /// In en, this message translates to:
  /// **'No one is offering anything yet.'**
  String get needsEmptyOffering;

  /// No description provided for @needsPost.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get needsPost;

  /// No description provided for @needsJoinFirst.
  ///
  /// In en, this message translates to:
  /// **'Join the attendee list to post. Your name is shown with your post.'**
  String get needsJoinFirst;

  /// No description provided for @needsClosed.
  ///
  /// In en, this message translates to:
  /// **'Posting has closed for this event.'**
  String get needsClosed;

  /// No description provided for @needsOff.
  ///
  /// In en, this message translates to:
  /// **'Needs and leads is not available for this event.'**
  String get needsOff;

  /// No description provided for @postSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get postSheetTitle;

  /// No description provided for @postHintNeed.
  ///
  /// In en, this message translates to:
  /// **'What are you looking for?'**
  String get postHintNeed;

  /// No description provided for @postHintOffer.
  ///
  /// In en, this message translates to:
  /// **'What can you offer?'**
  String get postHintOffer;

  /// No description provided for @postCounter.
  ///
  /// In en, this message translates to:
  /// **'{used}/{max}'**
  String postCounter(String used, String max);

  /// No description provided for @postLimit.
  ///
  /// In en, this message translates to:
  /// **'You have 5 open posts. Delete one to post again.'**
  String get postLimit;

  /// No description provided for @postRateLimit.
  ///
  /// In en, this message translates to:
  /// **'You are posting too fast. Wait a minute and try again.'**
  String get postRateLimit;

  /// No description provided for @postBodyBad.
  ///
  /// In en, this message translates to:
  /// **'Write between 1 and 280 characters.'**
  String get postBodyBad;

  /// No description provided for @postJoinFirst.
  ///
  /// In en, this message translates to:
  /// **'Join the attendee list first, then post.'**
  String get postJoinFirst;

  /// No description provided for @postDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get postDelete;

  /// No description provided for @postDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'The post could not be deleted. It is back in the list.'**
  String get postDeleteFailed;

  /// No description provided for @postReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get postReport;

  /// No description provided for @postReported.
  ///
  /// In en, this message translates to:
  /// **'Reported'**
  String get postReported;

  /// No description provided for @postReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Report this post?'**
  String get postReportTitle;

  /// No description provided for @postReportBody.
  ///
  /// In en, this message translates to:
  /// **'The organizer will look at it.'**
  String get postReportBody;

  /// No description provided for @postReportReason.
  ///
  /// In en, this message translates to:
  /// **'Reason (optional)'**
  String get postReportReason;

  /// No description provided for @postReportDone.
  ///
  /// In en, this message translates to:
  /// **'Thank you. The organizer will review this post.'**
  String get postReportDone;

  /// No description provided for @postAlreadyReported.
  ///
  /// In en, this message translates to:
  /// **'You already reported this post.'**
  String get postAlreadyReported;

  /// No description provided for @postGone.
  ///
  /// In en, this message translates to:
  /// **'That post is gone.'**
  String get postGone;

  /// No description provided for @communityPostLimitDay.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached today\'s posting limit for this event.'**
  String get communityPostLimitDay;

  /// No description provided for @communityViewLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve viewed a lot of profiles today. Try again tomorrow.'**
  String get communityViewLimit;

  /// No description provided for @communityTooMany.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again in a moment.'**
  String get communityTooMany;

  /// No description provided for @communityPostsHidden.
  ///
  /// In en, this message translates to:
  /// **'Hiding yourself also hides your posts.'**
  String get communityPostsHidden;

  /// No description provided for @profileShownEverywhere.
  ///
  /// In en, this message translates to:
  /// **'Shown at every event where you are listed.'**
  String get profileShownEverywhere;

  /// No description provided for @profilePhotoVisibleNow.
  ///
  /// In en, this message translates to:
  /// **'A new photo is visible to others as soon as it uploads.'**
  String get profilePhotoVisibleNow;

  /// No description provided for @contactLinkBad.
  ///
  /// In en, this message translates to:
  /// **'Enter a web address, for example https://example.com'**
  String get contactLinkBad;

  /// No description provided for @tableName.
  ///
  /// In en, this message translates to:
  /// **'Table {label}'**
  String tableName(String label);

  /// No description provided for @tableLine.
  ///
  /// In en, this message translates to:
  /// **'{table} · {places} places · {price}'**
  String tableLine(String table, int places, String price);

  /// No description provided for @tablesChosen.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 table} other{{n} tables}}'**
  String tablesChosen(int n);

  /// No description provided for @tableLimit.
  ///
  /// In en, this message translates to:
  /// **'You can choose up to {n} tables'**
  String tableLimit(int n);

  /// No description provided for @tablesAndPlaces.
  ///
  /// In en, this message translates to:
  /// **'{tables, plural, =1{1 table} other{{tables} tables}} · {places, plural, =1{1 place} other{{places} places}}'**
  String tablesAndPlaces(int tables, int places);

  /// No description provided for @wholeTableOnly.
  ///
  /// In en, this message translates to:
  /// **'A table is sold whole. Pick the whole table to continue.'**
  String get wholeTableOnly;

  /// No description provided for @wholeTableTicket.
  ///
  /// In en, this message translates to:
  /// **'Whole table'**
  String get wholeTableTicket;

  /// No description provided for @wholeTablePrice.
  ///
  /// In en, this message translates to:
  /// **'Whole table · {price}'**
  String wholeTablePrice(String price);

  /// No description provided for @perTable.
  ///
  /// In en, this message translates to:
  /// **'per table'**
  String get perTable;

  /// No description provided for @tablesQuantityLabel.
  ///
  /// In en, this message translates to:
  /// **'Tables'**
  String get tablesQuantityLabel;

  /// No description provided for @pricePerTable.
  ///
  /// In en, this message translates to:
  /// **'{price} per table'**
  String pricePerTable(String price);

  /// No description provided for @tablesFrom.
  ///
  /// In en, this message translates to:
  /// **'Tables from {price}'**
  String tablesFrom(String price);

  /// No description provided for @shYourPlaces.
  ///
  /// In en, this message translates to:
  /// **'Your places · {sent} of {total} sent'**
  String shYourPlaces(String sent, String total);

  /// No description provided for @shMyPlaces.
  ///
  /// In en, this message translates to:
  /// **'My places'**
  String get shMyPlaces;

  /// No description provided for @shFromHost.
  ///
  /// In en, this message translates to:
  /// **'From {host}\'s places'**
  String shFromHost(String host);

  /// No description provided for @shSendPlaces.
  ///
  /// In en, this message translates to:
  /// **'Send places'**
  String get shSendPlaces;

  /// No description provided for @shStateNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get shStateNotSent;

  /// No description provided for @shStateSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get shStateSent;

  /// No description provided for @shStateOpened.
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get shStateOpened;

  /// No description provided for @shStateArrived.
  ///
  /// In en, this message translates to:
  /// **'Arrived'**
  String get shStateArrived;

  /// No description provided for @shStateGivenAway.
  ///
  /// In en, this message translates to:
  /// **'Given away'**
  String get shStateGivenAway;

  /// No description provided for @shPlaceNumber.
  ///
  /// In en, this message translates to:
  /// **'Place {n}'**
  String shPlaceNumber(String n);

  /// No description provided for @shTakeBack.
  ///
  /// In en, this message translates to:
  /// **'Take back'**
  String get shTakeBack;

  /// No description provided for @shTakeBackTitle.
  ///
  /// In en, this message translates to:
  /// **'Take this place back?'**
  String get shTakeBackTitle;

  /// No description provided for @shTakeBackBody.
  ///
  /// In en, this message translates to:
  /// **'Your guest will no longer be able to use it. You can send it to someone else afterwards.'**
  String get shTakeBackBody;

  /// No description provided for @shSendElse.
  ///
  /// In en, this message translates to:
  /// **'Send to someone else'**
  String get shSendElse;

  /// No description provided for @shSendElseBody.
  ///
  /// In en, this message translates to:
  /// **'Your current guest will lose this place.'**
  String get shSendElseBody;

  /// No description provided for @shGiveAway.
  ///
  /// In en, this message translates to:
  /// **'Give away fully'**
  String get shGiveAway;

  /// No description provided for @shGiveAwayTitle.
  ///
  /// In en, this message translates to:
  /// **'Give this place away fully?'**
  String get shGiveAwayTitle;

  /// No description provided for @shGiveAwayBody.
  ///
  /// In en, this message translates to:
  /// **'It will belong to your guest for good. You won\'t be able to take it back, and it will no longer be yours to send. This can\'t be undone.'**
  String get shGiveAwayBody;

  /// No description provided for @shGiveAwayConfirm.
  ///
  /// In en, this message translates to:
  /// **'Give away'**
  String get shGiveAwayConfirm;

  /// No description provided for @shNameOptional.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get shNameOptional;

  /// No description provided for @shPasteNumbers.
  ///
  /// In en, this message translates to:
  /// **'Paste numbers'**
  String get shPasteNumbers;

  /// No description provided for @shPasteTitle.
  ///
  /// In en, this message translates to:
  /// **'Paste phone numbers'**
  String get shPasteTitle;

  /// No description provided for @shPasteHint.
  ///
  /// In en, this message translates to:
  /// **'One number per line, or separated by commas'**
  String get shPasteHint;

  /// No description provided for @shPasteApply.
  ///
  /// In en, this message translates to:
  /// **'Fill the rows'**
  String get shPasteApply;

  /// No description provided for @shChoosePlaces.
  ///
  /// In en, this message translates to:
  /// **'Choose the places to send'**
  String get shChoosePlaces;

  /// No description provided for @shGuestsHeading.
  ///
  /// In en, this message translates to:
  /// **'Who gets each place'**
  String get shGuestsHeading;

  /// No description provided for @shAlsoText.
  ///
  /// In en, this message translates to:
  /// **'Also text guests who don\'t have the app ({n} left today)'**
  String shAlsoText(String n);

  /// No description provided for @shSentTitle.
  ///
  /// In en, this message translates to:
  /// **'Places sent'**
  String get shSentTitle;

  /// No description provided for @shSentBody.
  ///
  /// In en, this message translates to:
  /// **'Share a message so your guests know where to find their places.'**
  String get shSentBody;

  /// No description provided for @shShareMessage.
  ///
  /// In en, this message translates to:
  /// **'Share message'**
  String get shShareMessage;

  /// No description provided for @shClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get shClose;

  /// No description provided for @shTableSemantics.
  ///
  /// In en, this message translates to:
  /// **'Table {label}, {n} places'**
  String shTableSemantics(String label, String n);

  /// No description provided for @shNoPlaces.
  ///
  /// In en, this message translates to:
  /// **'You have no places to show for this event.'**
  String get shNoPlaces;

  /// No description provided for @shTakenBack.
  ///
  /// In en, this message translates to:
  /// **'Place taken back'**
  String get shTakenBack;

  /// No description provided for @shSentElse.
  ///
  /// In en, this message translates to:
  /// **'Place sent'**
  String get shSentElse;

  /// No description provided for @shGivenAway.
  ///
  /// In en, this message translates to:
  /// **'Place given away'**
  String get shGivenAway;

  /// No description provided for @shErrInvalidPhone.
  ///
  /// In en, this message translates to:
  /// **'Check the phone number. It should be a Myanmar mobile number starting with 09.'**
  String get shErrInvalidPhone;

  /// No description provided for @shErrOwnNumber.
  ///
  /// In en, this message translates to:
  /// **'That\'s your own number. Enter your guest\'s number.'**
  String get shErrOwnNumber;

  /// No description provided for @shErrDuplicate.
  ///
  /// In en, this message translates to:
  /// **'A place was listed twice. Each place can be sent once.'**
  String get shErrDuplicate;

  /// No description provided for @shErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find that place. Refresh and try again.'**
  String get shErrNotFound;

  /// No description provided for @shErrNotSendable.
  ///
  /// In en, this message translates to:
  /// **'This place can\'t be sent right now.'**
  String get shErrNotSendable;

  /// No description provided for @shErrChanged.
  ///
  /// In en, this message translates to:
  /// **'This place just changed. Refresh to see where it stands now.'**
  String get shErrChanged;

  /// No description provided for @shErrEnded.
  ///
  /// In en, this message translates to:
  /// **'This event has ended, so places can no longer be changed.'**
  String get shErrEnded;

  /// No description provided for @shErrCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'This guest has already arrived, so the place can\'t be taken back or changed.'**
  String get shErrCheckedIn;

  /// No description provided for @shErrHosted.
  ///
  /// In en, this message translates to:
  /// **'This place was sent to you, so it can\'t be passed on or cancelled.'**
  String get shErrHosted;

  /// No description provided for @shErrGuestTicket.
  ///
  /// In en, this message translates to:
  /// **'Complimentary tickets can\'t be given away fully.'**
  String get shErrGuestTicket;

  /// No description provided for @shErrTransfersOff.
  ///
  /// In en, this message translates to:
  /// **'The organizer has turned off passing tickets on, so this place can\'t be given away.'**
  String get shErrTransfersOff;

  /// No description provided for @shErrCutoff.
  ///
  /// In en, this message translates to:
  /// **'It\'s too close to the event to give this place away.'**
  String get shErrCutoff;

  /// No description provided for @shErrTransferLimit.
  ///
  /// In en, this message translates to:
  /// **'This ticket has already been passed on as many times as allowed.'**
  String get shErrTransferLimit;

  /// No description provided for @shErrSame.
  ///
  /// In en, this message translates to:
  /// **'This place is already with that number'**
  String get shErrSame;

  /// No description provided for @shErrPlacesLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached today\'s limit for sending places. Try again tomorrow.'**
  String get shErrPlacesLimit;

  /// No description provided for @shErrTextsLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve used today\'s text messages. Untick the text option, or try again tomorrow.'**
  String get shErrTextsLimit;

  /// No description provided for @shErrFailed.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work. Try again.'**
  String get shErrFailed;

  /// No description provided for @shAlsoTextNone.
  ///
  /// In en, this message translates to:
  /// **'No texts left today. Try again tomorrow.'**
  String get shAlsoTextNone;

  /// No description provided for @shPasteLeftOut.
  ///
  /// In en, this message translates to:
  /// **'{n} left out (no empty row). Tick more places and paste again.'**
  String shPasteLeftOut(String n);

  /// No description provided for @shPlacesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your places.'**
  String get shPlacesLoadFailed;

  /// No description provided for @shErrTooQuick.
  ///
  /// In en, this message translates to:
  /// **'You\'re doing that too quickly. Wait a minute and try again.'**
  String get shErrTooQuick;

  /// No description provided for @shErrNameLooksPhone.
  ///
  /// In en, this message translates to:
  /// **'A name can\'t contain a phone number'**
  String get shErrNameLooksPhone;

  /// No description provided for @shErrCheckDetails.
  ///
  /// In en, this message translates to:
  /// **'Check the details and try again'**
  String get shErrCheckDetails;

  /// No description provided for @shErrSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send — try again'**
  String get shErrSendFailed;

  /// No description provided for @shErrActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t do that — try again'**
  String get shErrActionFailed;

  /// No description provided for @shErrOtherNumber.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t the number this place was sent to'**
  String get shErrOtherNumber;

  /// No description provided for @shKeepOne.
  ///
  /// In en, this message translates to:
  /// **'Keep a place for yourself — leave it unticked'**
  String get shKeepOne;

  /// No description provided for @shSendAllBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re sending all your places. You won\'t have a ticket for yourself.'**
  String get shSendAllBody;

  /// No description provided for @shSendAnyway.
  ///
  /// In en, this message translates to:
  /// **'Send anyway'**
  String get shSendAnyway;

  /// No description provided for @shTableSemanticsYours.
  ///
  /// In en, this message translates to:
  /// **'Table {label}, {n} places, {yours} yours'**
  String shTableSemanticsYours(String label, String n, String yours);

  /// No description provided for @shChangeName.
  ///
  /// In en, this message translates to:
  /// **'Change name'**
  String get shChangeName;

  /// No description provided for @shChangeNameBody.
  ///
  /// In en, this message translates to:
  /// **'Type the guest\'s number again and the new name. Your guest isn\'t told.'**
  String get shChangeNameBody;

  /// No description provided for @shNameChanged.
  ///
  /// In en, this message translates to:
  /// **'Name changed'**
  String get shNameChanged;

  /// No description provided for @shPlacesNeedConnection.
  ///
  /// In en, this message translates to:
  /// **'Your places need a connection'**
  String get shPlacesNeedConnection;

  /// No description provided for @shFromYourHost.
  ///
  /// In en, this message translates to:
  /// **'From your host\'s places'**
  String get shFromYourHost;

  /// No description provided for @shAlsoTextSelected.
  ///
  /// In en, this message translates to:
  /// **'Also text guests who don\'t have the app ({n} of the selected places can still get a text)'**
  String shAlsoTextSelected(String n);

  /// No description provided for @shAlsoTextNoneHere.
  ///
  /// In en, this message translates to:
  /// **'No texts left for the selected places'**
  String get shAlsoTextNoneHere;

  /// No description provided for @shAlsoTextNoneThis.
  ///
  /// In en, this message translates to:
  /// **'No texts left for this place'**
  String get shAlsoTextNoneThis;

  /// No description provided for @shNoPlacesForEvent.
  ///
  /// In en, this message translates to:
  /// **'You have no places for this event'**
  String get shNoPlacesForEvent;

  /// No description provided for @shMessage.
  ///
  /// In en, this message translates to:
  /// **'I\'ve sent you a place for {event} on Event 360. Get the app and sign in with THIS phone number to see your ticket: {link}'**
  String shMessage(String event, String link);

  /// No description provided for @tcChangesClose.
  ///
  /// In en, this message translates to:
  /// **'Changes close {when}'**
  String tcChangesClose(String when);

  /// No description provided for @tcChangesClosed.
  ///
  /// In en, this message translates to:
  /// **'Taking back and sending to someone else are closed. You can still send places you haven\'t sent, change a guest\'s name or give a place away.'**
  String get tcChangesClosed;

  /// No description provided for @tcErrChangesClosed.
  ///
  /// In en, this message translates to:
  /// **'Changes to sent places are closed for this event.'**
  String get tcErrChangesClosed;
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
