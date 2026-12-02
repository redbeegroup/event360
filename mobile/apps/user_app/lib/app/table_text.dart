import 'package:event360_core/event360_core.dart';

import '../l10n/app_localizations.dart';
import 'format.dart';

/// "Whole table · 500,000 MMK" for a place at a whole table; just "Whole table" when no price is shown (direct sale).
String wholeTableText(L10n t, WholeTable table, String lang) {
  final price = table.priceMmk;
  return price == null ? t.wholeTableTicket : t.wholeTablePrice(t.mmk(formatAmount(price, lang)));
}
