import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import '../blocs/market_bloc.dart';
import '../core/config.dart';
import '../core/models.dart';
import 'trade_screen.dart';

class ChartScreen extends StatefulWidget {
  final String symbol;

  const ChartScreen({super.key, required this.symbol});

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  final List<Candle> _history = [];
  DateTime? _lastCandleTime;
  String _timeframe = 'M5';
  bool _isLoading = true;
  String? _error;

  /// Visible candles on the chart pane.
  static const int visibleCandleCount = 22;

  // Standard MT5-style timeframes → Twelve Data interval strings
  final Map<String, String> _tdIntervalMap = {
    'M1':  '1min',
    'M5':  '5min',
    'M15': '15min',
    'M30': '30min',
    'H1':  '1h',
    'H4':  '4h',
    'D1':  '1day',
    'W1':  '1week',
  };

  final Map<String, String> _timeframeLabels = {
    'M1':  'M1  ·  1 minute',
    'M5':  'M5  ·  5 minutes',
    'M15': 'M15 ·  15 minutes',
    'M30': 'M30 ·  30 minutes',
    'H1':  'H1  ·  1 hour',
    'H4':  'H4  ·  4 hours',
    'D1':  'D1  ·  Daily',
    'W1':  'W1  ·  Weekly',
  };

  // Timeframe configurations
  final Map<String, Duration> _timeframeDurations = {
    'M1':  const Duration(minutes: 1),
    'M5':  const Duration(minutes: 5),
    'M15': const Duration(minutes: 15),
    'M30': const Duration(minutes: 30),
    'H1':  const Duration(hours: 1),
    'H4':  const Duration(hours: 4),
    'D1':  const Duration(days: 1),
    'W1':  const Duration(days: 7),
  };

  @override
  void initState() {
    super.initState();
    _fetchCandles();
  }

  Future<void> _fetchCandles() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final interval = _tdIntervalMap[_timeframe] ?? '5min';
    // Fetch extra bars so EMA/BB have enough history; chart shows last 22.
    const outputsize = 80;
    final tdSymbol = context.read<MarketBloc>().getTdSymbol(widget.symbol);
    final url = Uri.parse('${AppConfig.httpUrl}/candles').replace(queryParameters: {
      'symbol': widget.symbol,
      'td': tdSymbol,
      'interval': interval,
      'outputsize': '$outputsize',
    });

    try {
      final response = await http.get(url).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['error'] != null) {
          // API error from Twelve Data (e.g. plan limit)
          setState(() {
            _error = 'Twelve Data: ${data['error']}';
            _isLoading = false;
          });
          _generateFallbackHistory(); // show simulation while error
          return;
        }

        final values = data['values'] as List<dynamic>?;
        if (values == null || values.isEmpty) {
          _generateFallbackHistory();
          return;
        }

        // Twelve Data returns newest-first; reverse to get chronological order
        final candles = values.reversed.map((v) {
          return Candle(
            timestamp: DateTime.parse(v['datetime']),
            open:  double.tryParse(v['open'].toString())  ?? 0.0,
            high:  double.tryParse(v['high'].toString())  ?? 0.0,
            low:   double.tryParse(v['low'].toString())   ?? 0.0,
            close: double.tryParse(v['close'].toString()) ?? 0.0,
          );
        }).toList();

        setState(() {
          _history.clear();
          _history.addAll(candles);
          _lastCandleTime = _history.isNotEmpty ? _history.last.timestamp : null;
          _isLoading = false;
        });
      } else {
        _generateFallbackHistory();
      }
    } catch (e) {
      // Backend offline — use smooth simulation as fallback
      _generateFallbackHistory();
    }
  }

  // Fallback: generate smooth realistic price simulation when API unavailable
  void _generateFallbackHistory() {
    final marketState = context.read<MarketBloc>().state;
    double currentLivePrice = 0.0;
    if (marketState is MarketDataUpdated) {
      final tick = marketState.ticks[widget.symbol];
      if (tick != null && tick.bid > 0) currentLivePrice = tick.bid;
    }
    if (currentLivePrice <= 0) {
      currentLivePrice = _defaultPrice(widget.symbol);
    }

    final now = DateTime.now();
    final duration = _timeframeDurations[_timeframe] ?? const Duration(minutes: 5);
    final volatility = _defaultVolatility(widget.symbol, _timeframe);
    final rng = math.Random();

    double base = currentLivePrice;
    final List<Candle> generated = [];

    for (int i = 80; i >= 1; i--) {
      final time = now.subtract(duration * i);
      final chg = (rng.nextDouble() - 0.5) * volatility * 2;
      final open  = base;
      final close = base + chg;
      final high  = math.max(open, close) + rng.nextDouble() * volatility * 0.5;
      final low   = math.min(open, close) - rng.nextDouble() * volatility * 0.5;
      generated.add(Candle(timestamp: time, open: open, high: high, low: low, close: close));
      base = close;
    }

    setState(() {
      _history.clear();
      _history.addAll(generated);
      _lastCandleTime = generated.isNotEmpty ? generated.last.timestamp : null;
      _isLoading = false;
    });
  }

  double _defaultPrice(String symbol) {
    switch (symbol) {
      case 'EURUSDT':  return 1.08500;
      case 'GBPUSDT':  return 1.27200;
      case 'PAXGUSDT': return 4174.66;
      case 'BTCUSDT':  return 62180.00;
      case 'USDTJPY':  return 158.45;
      case 'AUDUSDT':  return 0.66510;
      case 'USDCAD':   return 1.36820;
      case 'EURGBP':   return 0.84430;
      case 'EURJPY':   return 170.21;
      case 'GBPJPY':   return 201.55;
      default:         return 100.00;
    }
  }

  double _defaultVolatility(String symbol, String timeframe) {
    final tfFactor = {
      'M1': 1.0, 'M5': 1.8, 'M15': 2.8, 'M30': 4.0,
      'H1': 5.5, 'H4': 10.0, 'D1': 22.0, 'W1': 45.0,
    }[timeframe] ?? 1.0;
    double base;
    switch (symbol) {
      case 'EURUSDT': case 'GBPUSDT': base = 0.00020; break;
      case 'AUDUSDT': case 'EURGBP':  base = 0.00015; break;
      case 'PAXGUSDT': base = 0.80; break;
      case 'BTCUSDT':  base = 35.0; break;
      case 'USDTJPY': case 'EURJPY': case 'GBPJPY': base = 0.015; break;
      default: base = 0.00020;
    }
    return base * tfFactor;
  }

  DateTime _roundToTimeframe(DateTime time, Duration duration) {
    if (duration == const Duration(minutes: 1)) {
      return DateTime(time.year, time.month, time.day, time.hour, time.minute);
    } else if (duration == const Duration(minutes: 5)) {
      return DateTime(time.year, time.month, time.day, time.hour, (time.minute / 5).floor() * 5);
    } else if (duration == const Duration(minutes: 15)) {
      return DateTime(time.year, time.month, time.day, time.hour, (time.minute / 15).floor() * 15);
    } else if (duration == const Duration(minutes: 30)) {
      return DateTime(time.year, time.month, time.day, time.hour, (time.minute / 30).floor() * 30);
    } else if (duration == const Duration(hours: 1)) {
      return DateTime(time.year, time.month, time.day, time.hour);
    } else if (duration == const Duration(hours: 4)) {
      return DateTime(time.year, time.month, time.day, (time.hour / 4).floor() * 4);
    } else if (duration == const Duration(days: 7)) {
      // Align to Monday (ISO weekday 1)
      final day = time.subtract(Duration(days: time.weekday - 1));
      return DateTime(day.year, day.month, day.day);
    } else {
      return DateTime(time.year, time.month, time.day);
    }
  }

  void _updateChartWithTick(Tick tick) {
    if (_history.isEmpty) return;

    final now = DateTime.now();
    final duration = _timeframeDurations[_timeframe] ?? const Duration(minutes: 5);
    final roundedTime = _roundToTimeframe(now, duration);

    setState(() {
      if (_lastCandleTime == null || roundedTime.isAfter(_lastCandleTime!)) {
        _history.add(Candle(
          timestamp: roundedTime,
          open: tick.bid,
          high: tick.bid,
          low: tick.bid,
          close: tick.bid,
        ));
        _lastCandleTime = roundedTime;
        if (_history.length > 80) _history.removeAt(0);
      } else {
        final lastIndex = _history.length - 1;
        final c = _history[lastIndex];
        _history[lastIndex] = Candle(
          timestamp: c.timestamp,
          open: c.open,
          high: tick.bid > c.high ? tick.bid : c.high,
          low: tick.bid < c.low ? tick.bid : c.low,
          close: tick.bid,
        );
      }
    });
  }

  String _getSymbolDescription(String symbol) {
    // Prefer live instrument name from Twelve Data (via MarketBloc /prices)
    final fromApi = context.read<MarketBloc>().getSymbolName(symbol);
    if (fromApi != null && fromApi.isNotEmpty) return fromApi;
    return 'Twelve Data Live Feed';
  }

  List<double> _calculateEma7() {
    List<double> ema = List.filled(_history.length, 0.0);
    if (_history.isEmpty) return ema;
    double k = 2.0 / (7.0 + 1.0);
    ema[0] = _history[0].close;
    for (int i = 1; i < _history.length; i++) {
      ema[i] = _history[i].close * k + ema[i - 1] * (1.0 - k);
    }
    return ema;
  }

  List<List<double>> _calculateBollingerBands20() {
    List<double> middle = List.filled(_history.length, 0.0);
    List<double> upper  = List.filled(_history.length, 0.0);
    List<double> lower  = List.filled(_history.length, 0.0);
    const int period = 20;

    for (int i = 0; i < _history.length; i++) {
      if (i < period - 1) {
        middle[i] = upper[i] = lower[i] = _history[i].close;
        continue;
      }
      double sum = 0.0;
      for (int j = i - period + 1; j <= i; j++) { sum += _history[j].close; }
      double sma = sum / period;
      middle[i] = sma;
      double varSum = 0.0;
      for (int j = i - period + 1; j <= i; j++) { varSum += math.pow(_history[j].close - sma, 2); }
      double std = math.sqrt(varSum / period);
      upper[i] = sma + 2 * std;
      lower[i] = sma - 2 * std;
    }
    return [upper, middle, lower];
  }

  void _showTimeframeMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121420),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Timeframe',
                    style: TextStyle(color: Colors.grey, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              ..._tdIntervalMap.keys.map((tf) {
                final selected = _timeframe == tf;
                return ListTile(
                  title: Text(
                    _timeframeLabels[tf] ?? tf,
                    style: TextStyle(
                      color: selected ? Colors.blue : Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  trailing: selected ? const Icon(Icons.check, color: Colors.blue) : null,
                  onTap: () {
                    Navigator.pop(context);
                    if (_timeframe == tf) return;
                    setState(() { _timeframe = tf; });
                    _fetchCandles();
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final digits = widget.symbol.contains('USD') && !widget.symbol.startsWith('PAXG') && !widget.symbol.startsWith('BTC') ? 5 : 2;
    final finalDigits = widget.symbol.contains('JPY') ? 3 : digits;

    double latestBid = _history.isNotEmpty ? _history.last.close : 0.0;
    double latestAsk = latestBid;

    // Retrieve active real-time Bid/Ask from MarketBloc if available
    final marketState = context.read<MarketBloc>().state;
    if (marketState is MarketDataUpdated) {
      final tick = marketState.ticks[widget.symbol];
      if (tick != null) {
        latestBid = tick.bid;
        latestAsk = tick.ask;
      }
    }

    if (latestAsk == latestBid && latestBid > 0) {
      // Calculate a small mock spread if they are equal
      final double spreadValue = widget.symbol.startsWith('BTC')
          ? 12.0
          : widget.symbol.startsWith('PAXG')
              ? 0.35
              : widget.symbol.contains('JPY')
                  ? 0.022
                  : 0.00015;
      latestAsk = latestBid + spreadValue;
    }

    final ema7 = _calculateEma7();
    final bb = _calculateBollingerBands20();

    return BlocListener<MarketBloc, MarketState>(
      listener: (context, state) {
        if (state is MarketDataUpdated) {
          final tick = state.ticks[widget.symbol];
          if (tick != null) {
            _updateChartWithTick(tick);
          }
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.menu, color: Colors.white),
            onPressed: () {},
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.add, color: Colors.white), // Crosshair tool
              onPressed: () {},
            ),
            IconButton(
              icon: const Icon(Icons.functions, color: Colors.white), // Indicator 'f'
              onPressed: () {},
            ),
            // Timeframe display button
            TextButton(
              onPressed: _showTimeframeMenu,
              child: Text(
                _timeframe,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.interests_outlined, color: Colors.white), // Objects selection
              onPressed: () {},
            ),
            // Quick order split Sell/Buy entry box
            IconButton(
              icon: const Icon(Icons.grid_view_rounded, color: Colors.blue),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => TradeScreen(symbol: widget.symbol, initialType: 'BUY'),
                  ),
                );
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          children: [
            // Loading indicator bar when fetching from Twelve Data
            if (_isLoading)
              const LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Color(0xFF1A1C29),
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF3B82F6)),
              ),
            // Error message if Twelve Data failed
            if (_error != null)
              Container(
                color: const Color(0xFF1A1C29),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 12),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.amber, fontSize: 10),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: _fetchCandles,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('Retry', style: TextStyle(color: Colors.blue, fontSize: 10)),
                    ),
                  ],
                ),
              ),
            // Full-width chart area
            Expanded(
              child: _history.isEmpty && _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6)))
                  : Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: CandlestickPainter(
                              candles: _history,
                              digits: finalDigits,
                              ema7: ema7,
                              bb: bb,
                              bid: latestBid,
                              ask: latestAsk,
                              timeframe: _timeframe,
                              maxVisible: visibleCandleCount,
                            ),
                          ),
                        ),
                        // Overlay Text Info at top-left
                        Positioned(
                          left: 12,
                          top: 8,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '${widget.symbol} ▾',
                                    style: const TextStyle(
                                      color: Colors.blue,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _timeframe,
                                    style: TextStyle(
                                      color: Colors.blue[300],
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class CandlestickPainter extends CustomPainter {
  final List<Candle> candles;
  final int digits;
  final List<double> ema7;
  final List<List<double>> bb;
  final double bid;
  final double ask;
  final String timeframe;
  final int maxVisible;

  CandlestickPainter({
    required this.candles,
    required this.digits,
    required this.ema7,
    required this.bb,
    required this.bid,
    required this.ask,
    required this.timeframe,
    this.maxVisible = 22,
  });

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    double dashWidth = 4,
    double dashSpace = 3,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) return;

    final unitX = dx / length;
    final unitY = dy / length;
    double drawn = 0;
    while (drawn < length) {
      final double segEnd = math.min(drawn + dashWidth, length);
      canvas.drawLine(
        Offset(start.dx + unitX * drawn, start.dy + unitY * drawn),
        Offset(start.dx + unitX * segEnd, start.dy + unitY * segEnd),
        paint,
      );
      drawn += dashWidth + dashSpace;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Full black background
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black..style = PaintingStyle.fill,
    );

    if (candles.isEmpty) return;

    final double totalWidth  = size.width;
    final double totalHeight = size.height;

    // ─── Layout constants ──────────────────────────────────────────────────
    const double priceAxisWidth = 56.0;
    const double timeAxisHeight = 22.0;  // bottom time axis

    final double chartWidth  = totalWidth - priceAxisWidth;
    final double chartHeight = totalHeight - timeAxisHeight;

    // Render last N candles (default 22)
    final int startIdx = candles.length > maxVisible ? candles.length - maxVisible : 0;
    final List<Candle> visible = candles.sublist(startIdx);
    final List<double> visEma7  = ema7.sublist(startIdx);
    final List<List<double>> visBb = [
      bb[0].sublist(startIdx),
      bb[1].sublist(startIdx),
      bb[2].sublist(startIdx),
    ];

    // ─── Price range ───────────────────────────────────────────────────────
    double maxPrice = visible.map((c) => c.high).reduce((a, b) => a > b ? a : b);
    double minPrice = visible.map((c) => c.low).reduce((a, b) => a < b ? a : b);

    for (int i = 0; i < visible.length; i++) {
      if (visBb[0][i] > maxPrice) maxPrice = visBb[0][i];
      if (visBb[2][i] < minPrice) minPrice = visBb[2][i];
    }
    if (bid > maxPrice) maxPrice = bid;
    if (ask > maxPrice) maxPrice = ask;
    if (bid < minPrice) minPrice = bid;

    double padding = (maxPrice - minPrice) * 0.10;
    if (padding < 1e-8) padding = maxPrice * 0.001;
    maxPrice += padding;
    minPrice -= padding;

    // ─── Candle geometry ──────────────────────────────────────────────────
    final double n = visible.length.toDouble();
    final double slotWidth  = chartWidth / n;
    final double candleWidth = slotWidth * 0.70;

    // ─── Paints ───────────────────────────────────────────────────────────
    final bullFillPaint  = Paint()..color = const Color(0xFF10B981)..style = PaintingStyle.fill;
    final bearFillPaint  = Paint()..color = const Color(0xFFEF4444)..style = PaintingStyle.fill;
    final gridPaint      = Paint()
      ..color = const Color(0xFF2A2A2A)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;
    final axisLinePaint  = Paint()
      ..color = const Color(0xFF3A3A3A)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    final bbFillPaint    = Paint()..color = const Color(0x0A3B82F6)..style = PaintingStyle.fill;
    final bbLinePaint    = Paint()..color = const Color(0x3F3B82F6)..strokeWidth = 0.9;
    final emaPaint       = Paint()..color = const Color(0xFFF59E0B)..strokeWidth = 1.4..style = PaintingStyle.stroke;
    final askLinePaint   = Paint()..color = const Color(0x66EF4444)..strokeWidth = 0.9..style = PaintingStyle.stroke;
    final bidLinePaint   = Paint()..color = const Color(0x800F9B8E)..strokeWidth = 0.9..style = PaintingStyle.stroke;

    // ─── Helpers ──────────────────────────────────────────────────────────
    double getPriceY(double price) =>
        chartHeight - ((price - minPrice) / (maxPrice - minPrice) * chartHeight);

    // Center X of candle i
    double getCandleX(int i) => i * slotWidth + slotWidth / 2;

    // ─── Outer chart border (solid) ───────────────────────────────────────
    canvas.drawRect(
      Rect.fromLTWH(0, 0, chartWidth, chartHeight),
      axisLinePaint,
    );

    // ─── Price Grid (dashed horizontal) & Labels (right axis) ─────────────
    const int gridCount = 5;
    for (int i = 0; i <= gridCount; i++) {
      final double y = (chartHeight / gridCount) * i;
      if (i > 0 && i < gridCount) {
        _drawDashedLine(canvas, Offset(0, y), Offset(chartWidth, y), gridPaint);
      }

      final double priceVal = maxPrice - i * (maxPrice - minPrice) / gridCount;
      final tp = TextPainter(
        text: TextSpan(
          text: priceVal.toStringAsFixed(digits),
          style: TextStyle(color: Colors.grey[500], fontSize: 9, fontFamily: 'monospace'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chartWidth + 4, y - tp.height / 2));
    }

    // ─── Vertical dashed grid lines ───────────────────────────────────────
    final int vGridEvery = visible.length > 16 ? 4 : (visible.length > 10 ? 3 : 2);
    for (int i = 0; i < visible.length; i++) {
      if (i % vGridEvery != 0) continue;
      final double x = getCandleX(i);
      _drawDashedLine(canvas, Offset(x, 0), Offset(x, chartHeight), gridPaint);
    }

    // Price axis separator (dashed)
    _drawDashedLine(
      canvas,
      Offset(chartWidth, 0),
      Offset(chartWidth, totalHeight),
      axisLinePaint,
    );

    // ─── Time Axis (bottom strip) ─────────────────────────────────────────
    final double timeAxisTop = chartHeight;
    final timeLabelPaintStyle = TextStyle(color: Colors.grey[500], fontSize: 8.5, fontFamily: 'monospace');

    // Decide label format based on timeframe
    String formatLabel(DateTime dt) {
      switch (timeframe) {
        case 'W1':
        case 'D1':
          return '${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}';
        case 'H4':
        case 'H1':
          return '${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:00';
        case 'M30':
        case 'M15':
          return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        default:
          return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
    }

    // Space labels so ~6–7 ticks appear across 22 candles
    final int labelEvery = visible.length > 16 ? 4 : (visible.length > 10 ? 3 : 2);
    for (int i = 0; i < visible.length; i++) {
      if (i % labelEvery != labelEvery ~/ 2) continue;
      final double cx = getCandleX(i);
      final label = formatLabel(visible[i].timestamp);

      // Tick mark on time axis
      canvas.drawLine(
        Offset(cx, timeAxisTop),
        Offset(cx, timeAxisTop + 4),
        Paint()..color = const Color(0xFF3A3D50)..strokeWidth = 1.0,
      );

      final tp = TextPainter(
        text: TextSpan(text: label, style: timeLabelPaintStyle),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: slotWidth * labelEvery.toDouble());
      tp.paint(canvas, Offset(cx - tp.width / 2, timeAxisTop + 5));
    }

    // ─── 1. Bollinger Bands ───────────────────────────────────────────────
    final Path bbPath = Path();
    bool bbStarted = false;
    for (int i = 0; i < visible.length; i++) {
      if (visBb[0][i] == visBb[2][i]) continue;
      final double x = getCandleX(i);
      final double yU = getPriceY(visBb[0][i]);
      if (!bbStarted) { bbPath.moveTo(x, yU); bbStarted = true; }
      else { bbPath.lineTo(x, yU); }
    }
    for (int i = visible.length - 1; i >= 0; i--) {
      if (visBb[0][i] == visBb[2][i]) continue;
      bbPath.lineTo(getCandleX(i), getPriceY(visBb[2][i]));
    }
    if (bbStarted) { bbPath.close(); canvas.drawPath(bbPath, bbFillPaint); }

    for (int i = 1; i < visible.length; i++) {
      if (visBb[0][i] == visBb[2][i]) continue;
      final x1 = getCandleX(i - 1); final x2 = getCandleX(i);
      canvas.drawLine(Offset(x1, getPriceY(visBb[0][i-1])), Offset(x2, getPriceY(visBb[0][i])), bbLinePaint);
      canvas.drawLine(Offset(x1, getPriceY(visBb[2][i-1])), Offset(x2, getPriceY(visBb[2][i])), bbLinePaint);
    }

    // ─── 2. EMA-7 ─────────────────────────────────────────────────────────
    for (int i = 1; i < visible.length; i++) {
      canvas.drawLine(
        Offset(getCandleX(i-1), getPriceY(visEma7[i-1])),
        Offset(getCandleX(i),   getPriceY(visEma7[i])),
        emaPaint,
      );
    }

    // ─── 3. Candlestick bodies & wicks ────────────────────────────────────
    for (int i = 0; i < visible.length; i++) {
      final c = visible[i];
      final double cx = getCandleX(i);
      final double left = cx - candleWidth / 2;

      final double yHigh  = getPriceY(c.high);
      final double yLow   = getPriceY(c.low);
      final double yOpen  = getPriceY(c.open);
      final double yClose = getPriceY(c.close);

      final bool isBull = c.close >= c.open;
      final Color candleColor = isBull ? const Color(0xFF10B981) : const Color(0xFFEF4444);

      // Wick
      canvas.drawLine(
        Offset(cx, yHigh), Offset(cx, yLow),
        Paint()..color = candleColor..strokeWidth = 1.2,
      );

      // Body
      double bodyTop    = isBull ? yClose : yOpen;
      double bodyBottom = isBull ? yOpen  : yClose;
      if (bodyBottom - bodyTop < 1.5) bodyBottom = bodyTop + 1.5;

      canvas.drawRect(
        Rect.fromLTRB(left, bodyTop, left + candleWidth, bodyBottom),
        isBull ? bullFillPaint : bearFillPaint,
      );
    }

    // ─── 4. Bid / Ask lines & tags ────────────────────────────────────────
    if (bid > 0) {
      final double yBid = getPriceY(bid);
      final double yAsk = ask > 0 ? getPriceY(ask) : yBid;

      // Dashed-style by drawing short segments
      canvas.drawLine(Offset(0, yAsk), Offset(chartWidth, yAsk), askLinePaint);
      canvas.drawLine(Offset(0, yBid), Offset(chartWidth, yBid), bidLinePaint);

      // Bid tag (teal)
      final bidTp = TextPainter(
        text: TextSpan(
          text: bid.toStringAsFixed(digits),
          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final double tagH = bidTp.height + 4;
      final double tagW = bidTp.width + 8;
      canvas.drawRect(
        Rect.fromLTWH(chartWidth + 1, yBid - tagH / 2, tagW, tagH),
        Paint()..color = const Color(0xFF0F9B8E)..style = PaintingStyle.fill,
      );
      bidTp.paint(canvas, Offset(chartWidth + 4, yBid - bidTp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
