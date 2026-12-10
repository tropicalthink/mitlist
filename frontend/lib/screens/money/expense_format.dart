import '../../utils/format_currency.dart';

/// Currency formatting for the expenses screen and its widgets, which hold
/// amounts as major units. One formatter for all money: [formatCurrency].
String formatExpenseCurrency(double value, {String currency = 'USD'}) =>
    formatCurrency((value * 100).round(), currency);
