import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/trading_bloc.dart';
import '../core/models.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Widget _buildEmptyState(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.inbox_rounded, // Matches the inbox tray shape in the screenshot
            size: 110,
            color: Color(0xFF1E2235), // Subtle grey-dark color
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(color: Colors.grey, fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildPositionsTab(BuildContext context) {
    return BlocBuilder<TradingBloc, TradingState>(
      builder: (context, state) {
        if (state.history.isEmpty) {
          return _buildEmptyState('Empty history');
        }

        // Calculate summary metrics dynamically
        double totalProfit = 0.0;
        double totalDeposits = 0.0;
        double totalCommission = 0.0;

        for (var trade in state.history) {
          if (trade.positionType == 'CREDIT' || trade.symbol == 'Deposit') {
            totalDeposits += trade.profit;
          } else {
            totalProfit += trade.profit;
            totalCommission -= 2.00 * trade.volume;
          }
        }

        return Column(
          children: [
            // Financial Summary header card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              color: const Color(0xFF0D0E15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildSummaryItem('Profit', '\$${totalProfit.toStringAsFixed(2)}', totalProfit >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444)),
                  _buildSummaryItem('Deposit', '\$${totalDeposits.toStringAsFixed(2)}', Colors.white),
                  _buildSummaryItem('Swap', '\$0.00', Colors.white),
                  _buildSummaryItem('Commission', '\$${totalCommission.toStringAsFixed(2)}', totalCommission < 0 ? const Color(0xFFEF4444) : Colors.white),
                ],
              ),
            ),

            // Divider
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: const Color(0xFF090A0F),
              child: const Text(
                'CLOSED POSITIONS',
                style: TextStyle(color: Colors.grey, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),

            // Closed Positions List
            Expanded(
              child: ListView.separated(
                itemCount: state.history.length,
                separatorBuilder: (context, index) => const Divider(color: Color(0xFF1A1D2B), height: 1),
                itemBuilder: (context, index) {
                  final trade = state.history[index];
                  final isDeposit = trade.symbol == 'Deposit' || trade.positionType == 'CREDIT';

                  return _buildClosedTradeItem(
                    symbol: trade.symbol,
                    type: trade.positionType,
                    volume: trade.volume,
                    openPrice: trade.openPrice,
                    closePrice: trade.closePrice,
                    time: trade.time,
                    profit: trade.profit,
                    isDeposit: isDeposit,
                  );
                },
              ),
            )
          ],
        );
      },
    );
  }

  Widget _buildSummaryItem(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(color: valueColor, fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'monospace'),
        )
      ],
    );
  }

  Widget _buildClosedTradeItem({
    required String symbol,
    required String type,
    required double volume,
    required double openPrice,
    required double closePrice,
    required String time,
    required double profit,
    bool isDeposit = false,
  }) {
    final profitColor = profit >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final digits = symbol.contains('USD') && !symbol.startsWith('PAXG') && !symbol.startsWith('BTC') ? 5 : 2;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(symbol, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                  if (!isDeposit) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: type == 'BUY' ? const Color(0xFF10B981).withOpacity(0.15) : const Color(0xFFEF4444).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        '$type ${volume.toStringAsFixed(2)}',
                        style: TextStyle(
                          color: type == 'BUY' ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                          fontWeight: FontWeight.bold,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ]
                ],
              ),
              const SizedBox(height: 4),
              Text(
                isDeposit ? 'Initial Account Balance' : '${openPrice.toStringAsFixed(digits)} → ${closePrice.toStringAsFixed(digits)}',
                style: const TextStyle(color: Colors.grey, fontSize: 12, fontFamily: 'monospace'),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${profit >= 0 ? "+" : ""}${profit.toStringAsFixed(2)}',
                style: TextStyle(
                  color: profitColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 4),
              Text(time, style: const TextStyle(color: Colors.grey, fontSize: 11)),
            ],
          )
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: const Color(0xFF090A0F),
        appBar: AppBar(
          backgroundColor: const Color(0xFF121420),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.menu, color: Colors.white),
            onPressed: () {},
          ),
          title: const Text('History', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20)),
          actions: [
            IconButton(
              icon: const Icon(Icons.currency_exchange_rounded, color: Colors.white),
              onPressed: () {},
            ),
            IconButton(
              icon: const Icon(Icons.sort, color: Colors.white),
              onPressed: () {},
            ),
            IconButton(
              icon: const Icon(Icons.calendar_month, color: Colors.white),
              onPressed: () {},
            ),
          ],
          bottom: const TabBar(
            indicatorColor: Colors.blue,
            labelColor: Colors.blue,
            unselectedLabelColor: Colors.grey,
            labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            tabs: [
              Tab(text: 'POSITIONS'),
              Tab(text: 'ORDERS'),
              Tab(text: 'DEALS'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildPositionsTab(context),
            _buildEmptyState('Empty history'),
            _buildEmptyState('Empty history'),
          ],
        ),
      ),
    );
  }
}
