import 'package:event360_core/event360_core.dart';

import '../l10n/app_localizations.dart';
import 'format.dart';

/// "Whole table · 500,000 MMK" for a place at a whole table; just "Whole table" when no price is shown (direct sale).
String wholeTableText(L10n t, WholeTable table, String lang) {
  final price = table.priceMmk;
  return price == null ? t.wholeTableTicket : t.wholeTablePrice(t.mmk(formatAmount(price, lang)));
}

/// Whether the "Whole table · price" line belongs on this ticket: only for the buyer of the table. A place held from a host never has
/// it, and neither has a ticket without the table's price unless the sale is a recorded direct sale (which shows "Whole table" alone).
bool showsWholeTable(MyTicket x) => x.wholeTable != null && !x.isHosted && (x.wholeTable!.priceMmk != null || x.directSale);
