import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/market_bloc.dart';
import '../core/models.dart';

import '../blocs/trading_bloc.dart';

class TradeScreen extends StatefulWidget {
  final String symbol;
  final String? initialType;

  const TradeScreen({super.key, required this.symbol, this.initialType});

  @override
  State<TradeScreen> createState() => _TradeScreenState();
}

class _TradeScreenState extends State<TradeScreen> {
  double _volume = 1.0;
  final TextEditingController _slController = TextEditingController();
  final TextEditingController _tpController = TextEditingController();
  late String _tradeType;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _tradeType = widget.initialType ?? 'BUY';
  }

  @override
  void dispose() {
    _slController.dispose();
    _tpController.dispose();
    super.dispose();
  }

  void _adjustVolume(double val) {
    setState(() {
      _volume = (_volume + val).clamp(0.01, 100.0);
      _volume = double.parse(_volume.toStringAsFixed(2)); // avoid double precision issues
    });
  }

  double _calculateMargin(double price) {
    double contractSize = widget.symbol == 'PAXGUSDT'
        ? 1.0
        : widget.symbol == 'BTCUSDT'
            ? 1.0
            : 100000.0;
    return (_volume * contractSize * price) / 100.0;
  }

  Future<void> _submitTrade() async {
    setState(() => _submitting = true);
    
    // Simulate trade submission request to REST backend
    await Future.delayed(const Duration(milliseconds: 600));

    if (mounted) {
      // Extract current live price for position entry
      double livePrice = 1.0;
      final marketState = context.read<MarketBloc>().state;
      if (marketState is MarketDataUpdated) {
        final tick = marketState.ticks[widget.symbol];
        if (tick != null) {
          livePrice = _tradeType == 'BUY' ? tick.ask : tick.bid;
        }
      }

      double? sl = double.tryParse(_slController.text);
      double? tp = double.tryParse(_tpController.text);

      // Dispatch order execution to Local Trading engine
      context.read<TradingBloc>().add(OpenPosition(
            symbol: widget.symbol,
            positionType: _tradeType,
            volume: _volume,
            openPrice: livePrice,
            sl: sl,
            tp: tp,
          ));

      setState(() => _submitting = false);
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: const Color(0xFF121420),
          title: const Text('Order Placed', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: Text(
            'Successfully executed $_tradeType order of $_volume lots of ${widget.symbol} at ${livePrice.toStringAsFixed(2)}.',
            style: const TextStyle(color: Colors.grey),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context); // close dialog
                Navigator.pop(context); // go back to quotes
              },
              child: const Text('OK', style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
            )
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121420),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'New Order: ${widget.symbol}',
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 18),
        ),
      ),
      body: BlocBuilder<MarketBloc, MarketState>(
        builder: (context, state) {
          double livePrice = 1.0;
          if (state is MarketDataUpdated) {
            final tick = state.ticks[widget.symbol];
            if (tick != null) {
              livePrice = _tradeType == 'BUY' ? tick.ask : tick.bid;
            }
          }

          final estimatedMargin = _calculateMargin(livePrice);
          final digits = widget.symbol.contains('USD') && !widget.symbol.startsWith('PAXG') && !widget.symbol.startsWith('BTC') ? 5 : 2;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. BUY / SELL Toggle
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _tradeType = 'BUY'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: _tradeType == 'BUY' ? const Color(0xFF10B981) : const Color(0xFF121420),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: _tradeType == 'BUY' ? Colors.transparent : const Color(0xFF1C1F30)),
                          ),
                          child: Text(
                            'BUY',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: _tradeType == 'BUY' ? Colors.white : Colors.grey,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _tradeType = 'SELL'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: _tradeType == 'SELL' ? const Color(0xFFEF4444) : const Color(0xFF121420),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: _tradeType == 'SELL' ? Colors.transparent : const Color(0xFF1C1F30)),
                          ),
                          child: Text(
                            'SELL',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: _tradeType == 'SELL' ? Colors.white : Colors.grey,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),

                // 2. Volume Selector (Lots)
                const Text('Volume (Lots)', style: TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildVolumeBtn('-0.1', () => _adjustVolume(-0.1)),
                    _buildVolumeBtn('-0.01', () => _adjustVolume(-0.01)),
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF121420),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF1C1F30)),
                        ),
                        child: Text(
                          _volume.toStringAsFixed(2),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                    _buildVolumeBtn('+0.01', () => _adjustVolume(0.01)),
                    _buildVolumeBtn('+0.1', () => _adjustVolume(0.1)),
                  ],
                ),
                const SizedBox(height: 24),

                // 3. Stop Loss / Take Profit Form Fields
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Stop Loss', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _slController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
                            decoration: InputDecoration(
                              hintText: 'None',
                              hintStyle: const TextStyle(color: Colors.grey),
                              filled: true,
                              fillColor: const Color(0xFF121420),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF1C1F30))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF1C1F30))),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Take Profit', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _tpController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white, fontFamily: 'monospace'),
                            decoration: InputDecoration(
                              hintText: 'None',
                              hintStyle: const TextStyle(color: Colors.grey),
                              filled: true,
                              fillColor: const Color(0xFF121420),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF1C1F30))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF1C1F30))),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),

                // 4. Margin Estimation Info Box
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF121420),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF1C1F30)),
                  ),
                  child: Column(
                    children: [
                      _buildInfoRow('Execution Type', 'Market Execution'),
                      const Divider(color: Color(0xFF1C1F30), height: 24),
                      _buildInfoRow('Target Price', livePrice == 1.0 ? 'Loading...' : livePrice.toStringAsFixed(digits)),
                      const Divider(color: Color(0xFF1C1F30), height: 24),
                      _buildInfoRow(
                        'Estimated Margin Req.',
                        '\$${estimatedMargin.toStringAsFixed(2)}',
                        valueColor: const Color(0xFFF59E0B),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 40),

                // 5. Submit Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _tradeType == 'BUY' ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: _submitting ? null : _submitTrade,
                    child: _submitting
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(
                            'PLACE ${_tradeType} ORDER',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                          ),
                  ),
                )
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildVolumeBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF121420),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF1C1F30)),
        ),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            fontFamily: valueColor != null ? 'monospace' : null,
          ),
        ),
      ],
    );
  }
}
