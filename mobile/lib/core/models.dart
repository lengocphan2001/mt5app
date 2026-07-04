import 'dart:convert';

class Tick {
  final String symbol;
  final String? name; // instrument name from Twelve Data (e.g. "Euro / US Dollar")
  final String? tdSymbol; // Twelve Data symbol (e.g. "EUR/USD") for API calls
  final double bid;
  final double ask;
  final int timestamp; // milliseconds epoch
  final String direction; // 'up', 'down', or 'flat'

  Tick({
    required this.symbol,
    this.name,
    this.tdSymbol,
    required this.bid,
    required this.ask,
    required this.timestamp,
    this.direction = 'flat',
  });

  factory Tick.fromJson(Map<String, dynamic> json) {
    return Tick(
      symbol: json['symbol'] as String,
      name: json['name'] as String?,
      tdSymbol: json['td_symbol'] as String?,
      bid: double.parse(json['bid'].toString()),
      ask: double.parse(json['ask'].toString()),
      timestamp: json['timestamp'] as int,
    );
  }

  Tick copyWith({
    String? name,
    String? tdSymbol,
    double? bid,
    double? ask,
    int? timestamp,
    String? direction,
  }) {
    return Tick(
      symbol: symbol,
      name: name ?? this.name,
      tdSymbol: tdSymbol ?? this.tdSymbol,
      bid: bid ?? this.bid,
      ask: ask ?? this.ask,
      timestamp: timestamp ?? this.timestamp,
      direction: direction ?? this.direction,
    );
  }
}

class Candle {
  final DateTime timestamp;
  final double open;
  final double high;
  final double low;
  final double close;

  Candle({
    required this.timestamp,
    required this.open,
    required this.high,
    required this.low,
    required this.close,
  });
}

class Position {
  final int id;
  final int orderId;
  final int accountId;
  final String symbol;
  final String positionType; // BUY, SELL
  final double volume;
  final double openPrice;
  final double currentPrice;
  final double? sl;
  final double? tp;
  final double swap;
  final double commission;
  final String openTime;

  Position({
    required this.id,
    required this.orderId,
    required this.accountId,
    required this.symbol,
    required this.positionType,
    required this.volume,
    required this.openPrice,
    required this.currentPrice,
    this.sl,
    this.tp,
    required this.swap,
    required this.commission,
    required this.openTime,
  });

  Position copyWith({double? currentPrice}) {
    return Position(
      id: id,
      orderId: orderId,
      accountId: accountId,
      symbol: symbol,
      positionType: positionType,
      volume: volume,
      openPrice: openPrice,
      currentPrice: currentPrice ?? this.currentPrice,
      sl: sl,
      tp: tp,
      swap: swap,
      commission: commission,
      openTime: openTime,
    );
  }

  factory Position.fromJson(Map<String, dynamic> json) {
    return Position(
      id: json['id'] as int,
      orderId: json['order_id'] as int,
      accountId: json['account_id'] as int,
      symbol: json['symbol'] as String,
      positionType: json['position_type'] as String,
      volume: double.parse(json['volume'].toString()),
      openPrice: double.parse(json['open_price'].toString()),
      currentPrice: double.parse((json['current_price'] ?? json['open_price']).toString()),
      sl: json['sl'] != null ? double.parse(json['sl'].toString()) : null,
      tp: json['tp'] != null ? double.parse(json['tp'].toString()) : null,
      swap: double.parse(json['swap'].toString()),
      commission: double.parse(json['commission'].toString()),
      openTime: json['open_time'] as String,
    );
  }
}

class ClosedTrade {
  final int id;
  final String symbol;
  final String positionType; // BUY, SELL
  final double volume;
  final double openPrice;
  final double closePrice;
  final double profit;
  final String time;

  ClosedTrade({
    required this.id,
    required this.symbol,
    required this.positionType,
    required this.volume,
    required this.openPrice,
    required this.closePrice,
    required this.profit,
    required this.time,
  });
}
