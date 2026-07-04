import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../core/models.dart';
import '../core/config.dart';
import '../core/symbols.dart';

// --- Events ---
abstract class MarketEvent {}

class ConnectMarket extends MarketEvent {}

class UpdateTick extends MarketEvent {
  final Tick tick;
  UpdateTick(this.tick);
}

class AddSymbolToWatchlist extends MarketEvent {
  final String symbol;
  final String? name;
  final String? tdSymbol;
  AddSymbolToWatchlist(this.symbol, {this.name, this.tdSymbol});
}

class RemoveSymbolFromWatchlist extends MarketEvent {
  final String symbol;
  RemoveSymbolFromWatchlist(this.symbol);
}

// --- States ---
abstract class MarketState {}

class MarketInitial extends MarketState {}

class MarketLoading extends MarketState {}

class MarketDataUpdated extends MarketState {
  final Map<String, Tick> ticks;
  MarketDataUpdated(this.ticks);
}

class MarketError extends MarketState {
  final String message;
  MarketError(this.message);
}

// Spread per symbol type (in price units)
double _spreadFor(String symbol) {
  if (symbol.startsWith('BTC')) return 15.0;
  if (symbol.startsWith('PAXG')) return 0.35;
  if (symbol.contains('JPY')) return 0.022;
  return 0.00015;
}

// Decimal digits for display rounding
int _digitsFor(String symbol) {
  if (symbol.startsWith('BTC') || symbol.startsWith('PAXG')) return 2;
  if (symbol.contains('JPY')) return 3;
  return 5;
}

// Simulation tick size per symbol
double _tickSizeFor(String symbol) {
  if (symbol.startsWith('BTC')) return 10.0;
  if (symbol.startsWith('PAXG')) return 0.20;
  if (symbol.contains('JPY')) return 0.010;
  return 0.00005;
}

class MarketBloc extends Bloc<MarketEvent, MarketState> {
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _simulationTimer;
  Timer? _watchdogTimer;

  // Active watchlist
  final List<String> _watchlist = ['EURUSDT', 'GBPUSDT', 'PAXGUSDT', 'BTCUSDT'];

  // All known symbols — seeded with zeros, will be overwritten by live prices
  final Map<String, Tick> _currentTicks = {
    for (var sym in [
      'EURUSDT', 'GBPUSDT', 'PAXGUSDT', 'BTCUSDT',
      'USDTJPY', 'AUDUSDT', 'USDCAD', 'EURGBP', 'EURJPY', 'GBPJPY',
    ])
      sym: Tick(
        symbol: sym,
        tdSymbol: brokerToTdSymbol(sym),
        bid: 0.0,
        ask: 0.0,
        timestamp: 0,
      ),
  };

  MarketBloc() : super(MarketInitial()) {
    on<ConnectMarket>((event, emit) async {
      emit(MarketLoading());
      await _fetchSeedPrices();
      _triggerEmit(emit);
      _connectWebSocket();
    });

    on<UpdateTick>((event, emit) {
      final prev = _currentTicks[event.tick.symbol];
      var direction = 'flat';
      if (prev != null && prev.bid > 0) {
        if (event.tick.bid > prev.bid) {
          direction = 'up';
        } else if (event.tick.bid < prev.bid) {
          direction = 'down';
        }
      }
      _currentTicks[event.tick.symbol] = event.tick.copyWith(
        direction: direction,
        name: event.tick.name ?? prev?.name,
        tdSymbol: event.tick.tdSymbol ?? prev?.tdSymbol ?? brokerToTdSymbol(event.tick.symbol),
      );
      _triggerEmit(emit);
    });

    on<AddSymbolToWatchlist>((event, emit) async {
      if (_watchlist.contains(event.symbol)) return;

      final tdSymbol = (event.tdSymbol != null && event.tdSymbol!.isNotEmpty)
          ? event.tdSymbol!
          : brokerToTdSymbol(event.symbol);

      _watchlist.add(event.symbol);
      final existing = _currentTicks[event.symbol];
      if (existing != null) {
        _currentTicks[event.symbol] = existing.copyWith(
          name: event.name ?? existing.name,
          tdSymbol: tdSymbol,
        );
      } else {
        _currentTicks[event.symbol] = Tick(
          symbol: event.symbol,
          name: event.name,
          tdSymbol: tdSymbol,
          bid: 0.0,
          ask: 0.0,
          timestamp: 0,
        );
      }

      // Show row immediately
      _subscribeToWatchlist();
      _triggerEmit(emit);

      // Always fetch live price for newly added symbols
      await _fetchPriceForSymbol(
        event.symbol,
        preferredName: event.name,
        tdSymbol: tdSymbol,
      );

      // If API still gave no price, seed a fallback so simulation + chart work
      final after = _currentTicks[event.symbol];
      if (after == null || after.bid <= 0) {
        _seedFallbackPrice(event.symbol, name: event.name, tdSymbol: tdSymbol);
      }

      _triggerEmit(emit);
    });

    on<RemoveSymbolFromWatchlist>((event, emit) {
      if (_watchlist.contains(event.symbol)) {
        _watchlist.remove(event.symbol);
        _subscribeToWatchlist();
        _triggerEmit(emit);
      }
    });
  }

  Future<void> _fetchSeedPrices() async {
    try {
      final url = Uri.parse('${AppConfig.httpUrl}/prices');
      final response = await http.get(url).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        _applyPricePayload(jsonDecode(response.body) as Map<String, dynamic>);
      } else {
        _applyFallbackPrices();
      }
    } catch (_) {
      _applyFallbackPrices();
    }

    // Ensure every known symbol has a price so add-from-list always works
    for (final sym in _currentTicks.keys.toList()) {
      if ((_currentTicks[sym]?.bid ?? 0) <= 0) {
        _seedFallbackPrice(sym);
      }
    }
  }

  /// Fetch a single symbol quote (used when user adds to watchlist).
  Future<void> _fetchPriceForSymbol(
    String symbol, {
    String? preferredName,
    String? tdSymbol,
  }) async {
    try {
      final td = tdSymbol ?? _currentTicks[symbol]?.tdSymbol ?? brokerToTdSymbol(symbol);
      final url = Uri.parse('${AppConfig.httpUrl}/prices').replace(queryParameters: {
        'symbol': symbol,
        'td': td,
      });
      final response = await http.get(url).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          _applyPricePayload(data, preferredName: preferredName, tdSymbol: td);
        }
      }
    } catch (_) {
      // Caller may apply fallback
    }
  }

  void _applyPricePayload(
    Map<String, dynamic> data, {
    String? preferredName,
    String? tdSymbol,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    data.forEach((symbol, priceData) {
      // Skip non-quote keys like "error"
      if (priceData is! Map) return;
      final map = Map<String, dynamic>.from(priceData);

      final price = _toDouble(map['price']);
      if (price == null || price <= 0) return;

      final ask = _toDouble(map['ask']) ?? price + _spreadFor(symbol);
      final nameFromApi = (map['name'] as String?)?.trim();
      final tdFromApi = (map['td_symbol'] as String?)?.trim();

      final prev = _currentTicks[symbol];
      final name = (preferredName != null && preferredName.isNotEmpty)
          ? preferredName
          : (nameFromApi != null && nameFromApi.isNotEmpty)
              ? nameFromApi
              : prev?.name;

      final resolvedTd = (tdFromApi != null && tdFromApi.isNotEmpty)
          ? tdFromApi
          : (tdSymbol != null && tdSymbol.isNotEmpty)
              ? tdSymbol
              : prev?.tdSymbol ?? brokerToTdSymbol(symbol);

      _currentTicks[symbol] = Tick(
        symbol: symbol,
        name: name,
        tdSymbol: resolvedTd,
        bid: double.parse(price.toStringAsFixed(_digitsFor(symbol))),
        ask: double.parse(ask.toStringAsFixed(_digitsFor(symbol))),
        timestamp: now,
        direction: prev?.direction ?? 'flat',
      );
    });
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString());
  }

  void _seedFallbackPrice(String sym, {String? name, String? tdSymbol}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    const fallback = {
      'EURUSDT': 1.08500,
      'GBPUSDT': 1.27200,
      'PAXGUSDT': 3350.00,
      'BTCUSDT': 62000.00,
      'USDTJPY': 158.450,
      'AUDUSDT': 0.66510,
      'USDCAD': 1.36820,
      'EURGBP': 0.84430,
      'EURJPY': 170.210,
      'GBPJPY': 201.550,
    };
    final price = fallback[sym] ?? 100.0;
    final spread = _spreadFor(sym);
    final prev = _currentTicks[sym];
    _currentTicks[sym] = Tick(
      symbol: sym,
      name: name ?? prev?.name,
      tdSymbol: tdSymbol ?? prev?.tdSymbol ?? brokerToTdSymbol(sym),
      bid: price,
      ask: price + spread,
      timestamp: now,
    );
  }

  void _applyFallbackPrices() {
    for (final sym in [
      'EURUSDT', 'GBPUSDT', 'PAXGUSDT', 'BTCUSDT',
      'USDTJPY', 'AUDUSDT', 'USDCAD', 'EURGBP', 'EURJPY', 'GBPJPY',
    ]) {
      _seedFallbackPrice(sym);
    }
  }

  void _triggerEmit(Emitter<MarketState> emit) {
    final Map<String, Tick> filteredTicks = {};
    for (var sym in _watchlist) {
      final t = _currentTicks[sym];
      if (t != null) {
        filteredTicks[sym] = t;
      } else {
        filteredTicks[sym] = Tick(
          symbol: sym,
          tdSymbol: brokerToTdSymbol(sym),
          bid: 0.0,
          ask: 0.0,
          timestamp: 0,
        );
      }
    }
    emit(MarketDataUpdated(filteredTicks));
  }

  void _subscribeToWatchlist() {
    if (_channel != null) {
      try {
        _channel!.sink.add(jsonEncode({
          'action': 'Subscribe',
          'payload': {'symbols': _watchlist}
        }));
      } catch (_) {}
    }
  }

  void _connectWebSocket() {
    try {
      final wsUrl = Uri.parse(AppConfig.wsUrl);
      _channel = WebSocketChannel.connect(wsUrl);
      _subscribeToWatchlist();

      _watchdogTimer?.cancel();
      _watchdogTimer = Timer(const Duration(seconds: 5), _startSimulationFallback);

      _sub = _channel!.stream.listen(
        (message) {
          _watchdogTimer?.cancel();
          try {
            final data = jsonDecode(message as String);
            if (data['symbol'] != null) {
              add(UpdateTick(Tick.fromJson(data as Map<String, dynamic>)));
            }
          } catch (_) {}
        },
        onError: (_) => _startSimulationFallback(),
        onDone: () => _startSimulationFallback(),
      );
    } catch (_) {
      _startSimulationFallback();
    }
  }

  void _startSimulationFallback() {
    if (_simulationTimer != null) return;

    final random = Random();
    _simulationTimer = Timer.periodic(const Duration(milliseconds: 400), (timer) {
      if (_watchlist.isEmpty) return;

      final symbol = _watchlist[random.nextInt(_watchlist.length)];
      final prev = _currentTicks[symbol];
      if (prev == null || prev.bid <= 0) return;

      final tickSize = _tickSizeFor(symbol);
      final change = (random.nextDouble() - 0.5) * tickSize * 6;
      final newBid = prev.bid + change;
      final digits = _digitsFor(symbol);

      final roundedBid = double.parse(newBid.toStringAsFixed(digits));
      final roundedAsk = double.parse((newBid + _spreadFor(symbol)).toStringAsFixed(digits));

      add(UpdateTick(Tick(
        symbol: symbol,
        name: prev.name,
        tdSymbol: prev.tdSymbol,
        bid: roundedBid,
        ask: roundedAsk,
        timestamp: DateTime.now().millisecondsSinceEpoch,
      )));
    });
  }

  List<String> getAvailableSymbolsToAdd() {
    return _currentTicks.keys.where((k) => !_watchlist.contains(k)).toList();
  }

  String? getSymbolName(String symbol) => _currentTicks[symbol]?.name;

  /// Twelve Data symbol for API calls (candles / prices).
  String getTdSymbol(String symbol) =>
      _currentTicks[symbol]?.tdSymbol ?? brokerToTdSymbol(symbol);

  @override
  Future<void> close() {
    _channel?.sink.close();
    _sub?.cancel();
    _simulationTimer?.cancel();
    _watchdogTimer?.cancel();
    return super.close();
  }
}
