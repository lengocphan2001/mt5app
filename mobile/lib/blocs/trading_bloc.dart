import 'dart:math';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../core/models.dart';

// --- Events ---
abstract class TradingEvent {}

class OpenPosition extends TradingEvent {
  final String symbol;
  final String positionType;
  final double volume;
  final double openPrice;
  final double? sl;
  final double? tp;

  OpenPosition({
    required this.symbol,
    required this.positionType,
    required this.volume,
    required this.openPrice,
    this.sl,
    this.tp,
  });
}

class ClosePosition extends TradingEvent {
  final int positionId;
  final double closePrice;

  ClosePosition({required this.positionId, required this.closePrice});
}

class UpdatePrices extends TradingEvent {
  final Map<String, Tick> ticks;
  UpdatePrices(this.ticks);
}

// --- States ---
class TradingState {
  final double balance;
  final List<Position> positions;
  final List<ClosedTrade> history;

  TradingState({
    required this.balance,
    required this.positions,
    required this.history,
  });

  TradingState copyWith({
    double? balance,
    List<Position>? positions,
    List<ClosedTrade>? history,
  }) {
    return TradingState(
      balance: balance ?? this.balance,
      positions: positions ?? this.positions,
      history: history ?? this.history,
    );
  }
}

class TradingBloc extends Bloc<TradingEvent, TradingState> {
  TradingBloc()
      : super(TradingState(
          balance: 10000.00,
          positions: [
            Position(
              id: 100201,
              orderId: 900501,
              accountId: 100001,
              symbol: 'PAXGUSDT',
              positionType: 'BUY',
              volume: 1.0,
              openPrice: 2320.00,
              currentPrice: 2330.00,
              swap: 0.00,
              commission: -2.00,
              openTime: '2026-07-03 14:30:22',
            ),
            Position(
              id: 100202,
              orderId: 900502,
              accountId: 100001,
              symbol: 'EURUSDT',
              positionType: 'SELL',
              volume: 2.0,
              openPrice: 1.08750,
              currentPrice: 1.08500,
              swap: 0.00,
              commission: -4.00,
              openTime: '2026-07-03 15:10:45',
            ),
          ],
          history: [
            ClosedTrade(
              id: 100198,
              symbol: 'GBPUSDT',
              positionType: 'BUY',
              volume: 1.0,
              openPrice: 1.27100,
              closePrice: 1.27200,
              profit: 100.00,
              time: '11:45:00',
            ),
            ClosedTrade(
              id: 100199,
              symbol: 'Deposit',
              positionType: 'CREDIT',
              volume: 0.0,
              openPrice: 0.0,
              closePrice: 0.0,
              profit: 10000.00,
              time: '10:00:00',
            ),
          ],
        )) {
    
    // Open Position
    on<OpenPosition>((event, emit) {
      final random = Random();
      final id = 100000 + random.nextInt(900000);
      final orderId = 800000 + random.nextInt(200000);

      final newPos = Position(
        id: id,
        orderId: orderId,
        accountId: 100001,
        symbol: event.symbol,
        positionType: event.positionType,
        volume: event.volume,
        openPrice: event.openPrice,
        currentPrice: event.openPrice,
        sl: event.sl,
        tp: event.tp,
        swap: 0.0,
        commission: -2.00 * event.volume,
        openTime: DateTime.now().toString().substring(0, 19),
      );

      final updatedPositions = List<Position>.from(state.positions)..add(newPos);
      emit(state.copyWith(positions: updatedPositions));
    });

    // Close Position
    on<ClosePosition>((event, emit) {
      final index = state.positions.indexWhere((p) => p.id == event.positionId);
      if (index == -1) return;

      final pos = state.positions[index];
      final contractSize = pos.symbol == 'PAXGUSDT'
          ? 1.0
          : pos.symbol == 'BTCUSDT'
              ? 1.0
              : 100000.0;

      final priceDiff = pos.currentPrice - pos.openPrice;
      final grossProfit = pos.positionType == 'BUY'
          ? priceDiff * contractSize * pos.volume
          : -priceDiff * contractSize * pos.volume;

      final netProfit = grossProfit + pos.commission + pos.swap;
      final newBalance = state.balance + netProfit;

      final newClosedTrade = ClosedTrade(
        id: pos.id,
        symbol: pos.symbol,
        positionType: pos.positionType,
        volume: pos.volume,
        openPrice: pos.openPrice,
        closePrice: event.closePrice,
        profit: netProfit,
        time: DateTime.now().toString().substring(11, 19),
      );

      final updatedPositions = List<Position>.from(state.positions)..removeAt(index);
      final updatedHistory = List<ClosedTrade>.from(state.history)..insert(0, newClosedTrade);

      emit(state.copyWith(
        balance: newBalance,
        positions: updatedPositions,
        history: updatedHistory,
      ));
    });

    // Update prices & recalculate P&L in state
    on<UpdatePrices>((event, emit) {
      final updatedPositions = state.positions.map((pos) {
        final tick = event.ticks[pos.symbol];
        if (tick != null) {
          final currentPrice = pos.positionType == 'BUY' ? tick.bid : tick.ask;
          return pos.copyWith(currentPrice: currentPrice);
        }
        return pos;
      }).toList();

      emit(state.copyWith(positions: updatedPositions));
    });
  }
}
