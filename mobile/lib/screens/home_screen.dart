import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/market_bloc.dart';
import '../blocs/trading_bloc.dart';
import 'market_screen.dart';
import 'chart_screen.dart';
import 'trade_list_screen.dart';
import 'history_screen.dart';
import 'messages_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  String _currentSymbol = 'PAXGUSDT'; // Matches Binance Gold Symbol

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  // Formats balance to compact MT5 labels (e.g. 100 000.00 -> 100K)
  String _formatBalanceLabel(double balance) {
    if (balance >= 1000000) {
      return '${(balance / 1000000).toStringAsFixed(0)}M';
    } else if (balance >= 1000) {
      return '${(balance / 1000).toStringAsFixed(0)}K';
    }
    return balance.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocListener<MarketBloc, MarketState>(
        listener: (context, state) {
          if (state is MarketDataUpdated) {
            context.read<TradingBloc>().add(UpdatePrices(state.ticks));
          }
        },
        child: IndexedStack(
          index: _selectedIndex,
          children: [
            MarketScreen(
              onChartSelected: (symbol) {
                setState(() {
                  _currentSymbol = symbol;
                  _selectedIndex = 1; // Auto-switch to chart tab
                });
              },
            ),
            ChartScreen(key: ValueKey(_currentSymbol), symbol: _currentSymbol),
            const TradeListScreen(),
            const HistoryScreen(),
            const MessagesScreen(),
          ],
        ),
      ),
      bottomNavigationBar: BlocBuilder<TradingBloc, TradingState>(
        builder: (context, state) {
          final balanceLabel = _formatBalanceLabel(state.balance);
          return BottomNavigationBar(
            backgroundColor: const Color(0xFF121420),
            selectedItemColor: Colors.blue,
            unselectedItemColor: Colors.grey,
            type: BottomNavigationBarType.fixed,
            currentIndex: _selectedIndex,
            onTap: _onItemTapped,
            selectedFontSize: 11,
            unselectedFontSize: 11,
            items: [
              const BottomNavigationBarItem(
                icon: Icon(Icons.swap_vert), // Up/Down arrows matching MT5
                label: 'Quotes',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.candlestick_chart_outlined), // Candlesticks matching MT5
                label: 'Charts',
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.show_chart_rounded), // Trendline matching MT5
                label: balanceLabel,
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.history), // Clock matching MT5
                label: 'History',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.forum_outlined), // Messages matching MT5
                label: 'Messages',
              ),
            ],
          );
        },
      ),
    );
  }
}
