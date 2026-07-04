/// Shared broker ↔ Twelve Data symbol mapping.

const Map<String, String> kBrokerToTd = {
  'EURUSDT': 'EUR/USD',
  'GBPUSDT': 'GBP/USD',
  'PAXGUSDT': 'XAU/USD',
  'BTCUSDT': 'BTC/USD',
  'USDTJPY': 'USD/JPY',
  'AUDUSDT': 'AUD/USD',
  'USDCAD': 'USD/CAD',
  'EURGBP': 'EUR/GBP',
  'EURJPY': 'EUR/JPY',
  'GBPJPY': 'GBP/JPY',
};

const Map<String, String> kTdToBroker = {
  'EUR/USD': 'EURUSDT',
  'GBP/USD': 'GBPUSDT',
  'XAU/USD': 'PAXGUSDT',
  'BTC/USD': 'BTCUSDT',
  'USD/JPY': 'USDTJPY',
  'AUD/USD': 'AUDUSDT',
  'USD/CAD': 'USDCAD',
  'EUR/GBP': 'EURGBP',
  'EUR/JPY': 'EURJPY',
  'GBP/JPY': 'GBPJPY',
};

/// Convert internal broker symbol to Twelve Data format.
String brokerToTdSymbol(String broker) {
  final known = kBrokerToTd[broker];
  if (known != null) return known;
  if (broker.contains('/')) return broker;

  const quotes = ['USDT', 'USD', 'JPY', 'EUR', 'GBP', 'CAD', 'AUD', 'CHF', 'NZD'];
  for (final q in quotes) {
    if (broker.length > q.length && broker.endsWith(q)) {
      final base = broker.substring(0, broker.length - q.length);
      final quote = q == 'USDT' ? 'USD' : q;
      return '$base/$quote';
    }
  }
  return broker;
}

/// Convert Twelve Data symbol to internal broker symbol.
String tdToBrokerSymbol(String tdSymbol) {
  return kTdToBroker[tdSymbol] ?? tdSymbol.replaceAll('/', '');
}
