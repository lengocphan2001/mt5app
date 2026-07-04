import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../blocs/market_bloc.dart';
import '../core/models.dart';
import '../core/config.dart';
import '../core/symbols.dart';
import 'chart_screen.dart';

class MarketScreen extends StatefulWidget {
  final Function(String)? onChartSelected;

  const MarketScreen({super.key, this.onChartSelected});

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  void _showAddSymbolSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF121420),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => const _AddSymbolSheet(),
    );
  }

  void _showActionsBottomSheet(BuildContext context, Tick tick) {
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
              Container(
                margin: const EdgeInsets.only(top: 8),
                height: 4,
                width: 40,
                decoration: BoxDecoration(
                  color: Colors.grey[700],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Text(
                      tick.symbol,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                    if (tick.name != null && tick.name!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        tick.name!,
                        style: TextStyle(color: Colors.grey[400], fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.show_chart, color: Colors.blue),
                title: const Text('Chart', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(context);
                  if (widget.onChartSelected != null) {
                    widget.onChartSelected!(tick.symbol);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => ChartScreen(symbol: tick.symbol)),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete, color: Colors.red),
                title: const Text('Delete from Watchlist', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(context);
                  context.read<MarketBloc>().add(RemoveSymbolFromWatchlist(tick.symbol));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: const Color(0xFFEF4444),
                      content: Text('Removed ${tick.symbol} from Quotes watchlist.'),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121420),
        elevation: 0,
        title: const Text(
          'Quotes',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add, color: Colors.white),
            onPressed: () => _showAddSymbolSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.edit, color: Colors.white),
            onPressed: () {}, // Pencil edit mode
          ),
        ],
      ),
      body: BlocBuilder<MarketBloc, MarketState>(
        builder: (context, state) {
          if (state is MarketInitial || state is MarketLoading) {
            return const Center(child: CircularProgressIndicator(color: Colors.blue));
          }

          if (state is MarketDataUpdated) {
            final ticks = state.ticks.values.toList();
            return ListView.separated(
              itemCount: ticks.length,
              separatorBuilder: (context, index) => const Divider(color: Color(0xFF1A1D2B), height: 1),
              itemBuilder: (context, index) {
                final tick = ticks[index];
                return _buildQuoteRow(context, tick);
              },
            );
          }

          return const Center(child: Text('No quotes loaded.', style: TextStyle(color: Colors.white)));
        },
      ),
    );
  }

  Widget _buildQuoteRow(BuildContext context, Tick tick) {
    final hasPrice = tick.bid > 0;
    final isUp = tick.direction == 'up';
    final isDown = tick.direction == 'down';

    // Color code transitions: Blue/Green for up, Red for down
    final priceColor = !hasPrice
        ? Colors.grey[500]!
        : isUp
            ? const Color(0xFF3B82F6) // Electric Blue
            : isDown
                ? const Color(0xFFEF4444) // Bright Red
                : Colors.grey[400]!;

    final pctColor = !hasPrice
        ? Colors.grey
        : isUp
            ? const Color(0xFF10B981)
            : isDown
                ? const Color(0xFFEF4444)
                : Colors.grey;

    final pctText = !hasPrice
        ? '—'
        : isUp
            ? '+79  0.07%'
            : isDown
                ? '-45  -0.04%'
                : '0  0.00%';

    final digits = tick.symbol.contains('USD') && !tick.symbol.startsWith('PAXG') && !tick.symbol.startsWith('BTC') ? 5 : 2;
    final finalDigits = tick.symbol.contains('JPY') ? 3 : digits;

    final spread = tick.symbol.startsWith('BTC')
        ? 12.0
        : tick.symbol.startsWith('PAXG')
            ? 0.35
            : tick.symbol.contains('JPY')
                ? 0.022
                : 0.00015;

    final double lowPrice = tick.bid * 0.9985;
    final double highPrice = (tick.bid + spread) * 1.0015;

    final timeStr = tick.timestamp > 0
        ? DateTime.fromMillisecondsSinceEpoch(tick.timestamp).toLocal().toString().substring(11, 19)
        : '--:--:--';

    return InkWell(
      onTap: () => _showActionsBottomSheet(context, tick),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
        child: Row(
          children: [
            // Left Column (Percent change, symbol, time/spread)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pctText,
                    style: TextStyle(color: pctColor, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tick.symbol,
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 16),
                  ),
                  if (tick.name != null && tick.name!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      tick.name!,
                      style: TextStyle(color: Colors.grey[400], fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    hasPrice
                        ? '$timeStr ⇲ ${spread.toStringAsFixed(0)}'
                        : 'Loading price…',
                    style: TextStyle(color: Colors.grey[500], fontSize: 11),
                  ),
                ],
              ),
            ),
            // Right Column (Bid/Ask in MT5 pip styling & Low/High limits)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      width: 82,
                      alignment: Alignment.centerRight,
                      child: hasPrice
                          ? _buildPipPrice(tick.bid, finalDigits, priceColor)
                          : Text('—', style: TextStyle(color: Colors.grey[500], fontSize: 16, fontFamily: 'monospace')),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 82,
                      alignment: Alignment.centerRight,
                      child: hasPrice
                          ? _buildPipPrice(tick.bid + spread, finalDigits, priceColor)
                          : Text('—', style: TextStyle(color: Colors.grey[500], fontSize: 16, fontFamily: 'monospace')),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(
                        hasPrice ? 'L: ${lowPrice.toStringAsFixed(finalDigits)}' : 'L: —',
                        style: TextStyle(color: Colors.grey[600], fontSize: 9, fontFamily: 'monospace'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 82,
                      child: Text(
                        hasPrice ? 'H: ${highPrice.toStringAsFixed(finalDigits)}' : 'H: —',
                        style: TextStyle(color: Colors.grey[600], fontSize: 9, fontFamily: 'monospace'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  // Tokenize and build MT5 pip price format (e.g. 1.14 39 9)
  Widget _buildPipPrice(double price, int digits, Color color) {
    final priceStr = price.toStringAsFixed(digits);
    String part1 = '';
    String part2 = '';
    String part3 = '';

    if (digits == 5) {
      if (priceStr.length >= 7) {
        part1 = priceStr.substring(0, 4);
        part2 = priceStr.substring(4, 6);
        part3 = priceStr.substring(6);
      } else {
        part1 = priceStr;
      }
    } else if (digits == 3) {
      if (priceStr.length >= 7) {
        part1 = priceStr.substring(0, 4);
        part2 = priceStr.substring(4, 6);
        part3 = priceStr.substring(6);
      } else {
        part1 = priceStr;
      }
    } else if (digits == 2) {
      int dotIdx = priceStr.indexOf('.');
      if (dotIdx != -1 && dotIdx >= 2) {
        part1 = priceStr.substring(0, dotIdx - 2);
        part2 = priceStr.substring(dotIdx - 2, dotIdx);
        part3 = priceStr.substring(dotIdx);
      } else {
        part1 = priceStr;
      }
    } else {
      part1 = priceStr;
    }

    final textStyleColor = color == Colors.grey ? Colors.white : color;

    return RichText(
      textAlign: TextAlign.right,
      text: TextSpan(
        style: TextStyle(
          color: textStyleColor,
          fontFamily: 'monospace',
          fontSize: 13,
        ),
        children: [
          TextSpan(text: part1),
          TextSpan(
            text: part2,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (part3.isNotEmpty)
            WidgetSpan(
              child: Transform.translate(
                offset: const Offset(0, -6),
                child: Text(
                  part3,
                  style: TextStyle(
                    color: textStyleColor,
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AddSymbolSheet extends StatefulWidget {
  const _AddSymbolSheet();

  @override
  State<_AddSymbolSheet> createState() => _AddSymbolSheetState();
}

class _AddSymbolSheetState extends State<_AddSymbolSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<Map<String, dynamic>> _searchResults = [];
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _loading = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final url = Uri.parse('${AppConfig.httpUrl}/symbols/search?q=${Uri.encodeComponent(query)}');
      final response = await http.get(url).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data != null && data['status'] == 'error') {
          setState(() {
            _error = 'Twelve Data: ${data['message']}';
            _loading = false;
          });
        } else if (data != null && data['data'] != null) {
          final List<dynamic> list = data['data'];
          setState(() {
            _searchResults = list.map((item) => item as Map<String, dynamic>).toList();
            _loading = false;
          });
        } else {
          setState(() {
            _searchResults = [];
            _loading = false;
          });
        }
      } else {
        setState(() {
          _error = 'Error from server: ${response.statusCode}';
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Connection error. Check backend.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableInWatchlist = context.read<MarketBloc>().getAvailableSymbolsToAdd();

    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 12),
            height: 4,
            width: 40,
            decoration: BoxDecoration(
              color: Colors.grey[700],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const Text(
            'Add Symbol (Twelve Data)',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 12),
          
          // Search Input Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: TextField(
              controller: _searchController,
              onChanged: (val) {
                setState(() {
                  _searchQuery = val;
                });
                _performSearch(val);
              },
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Search symbol or asset name...',
                hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, color: Colors.grey),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            _searchResults = [];
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF1E2130),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          
          if (_loading)
            const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: Colors.blue),
              ),
            )
          else if (_error.isNotEmpty)
            Expanded(
              child: Center(
                child: Text(_error, style: const TextStyle(color: Colors.redAccent)),
              ),
            )
          else if (_searchQuery.isEmpty)
            // Show default list of available symbols (names from Twelve Data via /prices)
            Expanded(
              child: ListView.builder(
                itemCount: availableInWatchlist.length,
                itemBuilder: (context, index) {
                  final symbol = availableInWatchlist[index];
                  final bloc = context.read<MarketBloc>();
                  final name = bloc.getSymbolName(symbol);
                  final tdSymbol = bloc.getTdSymbol(symbol);

                  return ListTile(
                    title: Text(symbol, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: name != null && name.isNotEmpty
                        ? Text(name, style: const TextStyle(color: Colors.grey, fontSize: 11))
                        : Text(tdSymbol, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    trailing: IconButton(
                      icon: const Icon(Icons.add_circle, color: Colors.blue),
                      onPressed: () {
                        context.read<MarketBloc>().add(AddSymbolToWatchlist(
                          symbol,
                          name: name,
                          tdSymbol: tdSymbol,
                        ));
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF10B981),
                            content: Text('Added $symbol to Quotes watchlist.'),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            )
          else if (_searchResults.isEmpty)
            const Expanded(
              child: Center(
                child: Text('No matching symbols found on Twelve Data.', style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: _searchResults.length,
                itemBuilder: (context, index) {
                  final item = _searchResults[index];
                  final rawSymbol = item['symbol']?.toString() ?? '';
                  final name = item['instrument_name']?.toString() ?? '';
                  final type = item['instrument_type']?.toString() ?? '';
                  final currency = item['currency']?.toString() ?? '';
                  
                  final mappedSymbol = tdToBrokerSymbol(rawSymbol);
                  final subtitleParts = <String>[
                    if (name.isNotEmpty) name,
                    if (type.isNotEmpty) type,
                    if (currency.isNotEmpty) currency,
                  ];

                  return ListTile(
                    title: Row(
                      children: [
                        Text(rawSymbol, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                        if (mappedSymbol != rawSymbol) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.blue.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '→ $mappedSymbol',
                              style: const TextStyle(color: Colors.blue, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ],
                    ),
                    subtitle: subtitleParts.isNotEmpty
                        ? Text(subtitleParts.join(' · '), style: const TextStyle(color: Colors.grey, fontSize: 11))
                        : null,
                    trailing: IconButton(
                      icon: const Icon(Icons.add_circle, color: Colors.blue),
                      onPressed: () {
                        context.read<MarketBloc>().add(AddSymbolToWatchlist(
                          mappedSymbol,
                          name: name.isNotEmpty ? name : null,
                          tdSymbol: rawSymbol,
                        ));
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF10B981),
                            content: Text('Added $mappedSymbol to Quotes watchlist.'),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
