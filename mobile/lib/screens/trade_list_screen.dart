import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/trading_bloc.dart';
import '../core/models.dart';
import 'trade_screen.dart';

class TradeListScreen extends StatefulWidget {
  const TradeListScreen({super.key});

  @override
  State<TradeListScreen> createState() => _TradeListScreenState();
}

class _MarketPositionOffsetHelper {
  // Leverage factor (1:100)
  static const double leverage = 100.0;

  static double calculateMargin(Position pos) {
    double contractSize = pos.symbol == 'PAXGUSDT'
        ? 1.0
        : pos.symbol == 'BTCUSDT'
            ? 1.0
            : 100000.0;
    return (pos.volume * contractSize * pos.openPrice) / leverage;
  }
}

class _TradeListScreenState extends State<TradeListScreen> {
  // Format numbers to match MT5 screenshots: thousands separated by space (e.g. 100 000.00)
  String _formatMt5Number(double value) {
    String numStr = value.toStringAsFixed(2);
    int dotIndex = numStr.indexOf('.');
    String integerPart = numStr.substring(0, dotIndex);
    String decimalPart = numStr.substring(dotIndex);

    RegExp reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    String result = integerPart.replaceAllMapped(reg, (Match match) => '${match[1]} ');
    return '$result$decimalPart';
  }

  void _showPositionOptions(BuildContext context, Position pos) {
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
                margin: const EdgeInsets.symmetric(vertical: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[700],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  'Position: ${pos.symbol} (${pos.positionType} ${pos.volume} Lots)',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.close, color: Colors.red),
                title: const Text('Close Position', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(context);
                  context.read<TradingBloc>().add(
                        ClosePosition(positionId: pos.id, closePrice: pos.currentPrice),
                      );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: const Color(0xFF10B981),
                      content: Text('Closed position #${pos.id} of ${pos.symbol} at ${pos.currentPrice.toStringAsFixed(2)}'),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit, color: Colors.blue),
                title: const Text('Modify Position', style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(context);
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSummaryRow(String label, double value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              '........................................................................................................................',
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(color: Colors.grey[850], fontSize: 14),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            _formatMt5Number(value),
            style: TextStyle(
              color: valueColor ?? Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121420),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.menu, color: Colors.white),
          onPressed: () {},
        ),
        title: const Text('Trade', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20)),
        actions: [
          IconButton(
            icon: const Icon(Icons.sort, color: Colors.white), // Sort icon matching screenshot
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.add_box, color: Colors.white), // Add position icon matching screenshot
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const TradeScreen(symbol: 'BTCUSDT')),
              );
            },
          )
        ],
      ),
      body: BlocBuilder<TradingBloc, TradingState>(
        builder: (context, state) {
          double balance = state.balance;
          double totalPl = 0.0;
          double totalMargin = 0.0;

          // Recalculate margins and current P&L based on updated positions
          for (var pos in state.positions) {
            double contractSize = pos.symbol == 'PAXGUSDT'
                ? 1.0
                : pos.symbol == 'BTCUSDT'
                    ? 1.0
                    : 100000.0;

            double priceDiff = pos.currentPrice - pos.openPrice;
            double pl = pos.positionType == 'BUY'
                ? priceDiff * contractSize * pos.volume
                : -priceDiff * contractSize * pos.volume;

            totalPl += pl + pos.commission + pos.swap;
            totalMargin += _MarketPositionOffsetHelper.calculateMargin(pos);
          }

          double equity = balance + totalPl;
          double freeMargin = equity - totalMargin;

          return Column(
            children: [
              // Summary Financial Panel (with Dotted Lines layout matching screenshot)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 16.0),
                decoration: const BoxDecoration(
                  color: Color(0xFF0D0E15),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF1A1D2B), width: 1),
                  ),
                ),
                child: Column(
                  children: [
                    _buildSummaryRow('Balance:', balance),
                    _buildSummaryRow(
                      'Equity:', 
                      equity, 
                      valueColor: totalPl >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                    ),
                    _buildSummaryRow('Free margin:', freeMargin),
                  ],
                ),
              ),

              // Divider
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: const Color(0xFF090A0F),
                child: const Text(
                  'POSITIONS',
                  style: TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),

              // Active Positions List
              Expanded(
                child: state.positions.isEmpty
                    ? const Center(
                        child: Text(
                          'No open positions.\nUse the "+" button or Quotes to open trades.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey, fontSize: 14),
                        ),
                      )
                    : ListView.separated(
                        itemCount: state.positions.length,
                        separatorBuilder: (context, index) => const Divider(color: Color(0xFF1C1F30), height: 1),
                        itemBuilder: (context, index) {
                          final pos = state.positions[index];
                          final rawPl = pos.currentPrice - pos.openPrice;
                          final contractSize = pos.symbol == 'PAXGUSDT' ? 1.0 : pos.symbol == 'BTCUSDT' ? 1.0 : 100000.0;
                          final pl = pos.positionType == 'BUY'
                              ? rawPl * contractSize * pos.volume
                              : -rawPl * contractSize * pos.volume;
                          final totalPosPl = pl + pos.commission + pos.swap;

                          final digits = pos.symbol.contains('USD') && !pos.symbol.startsWith('PAXG') && !pos.symbol.startsWith('BTC') ? 5 : 2;

                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                            onTap: () => _showPositionOptions(context, pos),
                            title: Row(
                              children: [
                                Text(pos.symbol, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: pos.positionType == 'BUY' ? const Color(0xFF10B981).withOpacity(0.15) : const Color(0xFFEF4444).withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    '${pos.positionType} ${pos.volume.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      color: pos.positionType == 'BUY' ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4.0),
                              child: Text(
                                '${pos.openPrice.toStringAsFixed(digits)} → ${pos.currentPrice.toStringAsFixed(digits)}',
                                style: const TextStyle(color: Colors.grey, fontSize: 13, fontFamily: 'monospace'),
                              ),
                            ),
                            trailing: Text(
                              '${totalPosPl >= 0 ? "+" : ""}${totalPosPl.toStringAsFixed(2)}',
                              style: TextStyle(
                                color: totalPosPl >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                fontFamily: 'monospace',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        },
                      ),
              )
            ],
          );
        },
      ),
    );
  }
}
