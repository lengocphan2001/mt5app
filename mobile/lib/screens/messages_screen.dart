import 'package:flutter/material.dart';

class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Simulated market news and system notifications
    final List<Map<String, String>> messages = [
      {
        'title': 'Market Alert: NFP Volatility Warning',
        'content': 'US Non-Farm Payrolls (NFP) data is scheduled for release today at 15:30. High volatility is expected in EURUSD, GBPUSD and Gold pairs. Adjust your risk limits accordingly.',
        'time': '10:15 AM',
        'category': 'News',
      },
      {
        'title': 'System Connect: Binance WebSocket Live Feed',
        'content': 'Successfully connected to stream.binance.com gộp. Streaming direct ticks for BTCUSDT, EURUSDT, GBPUSDT and PAXGUSDT at ultra-low latency.',
        'time': '09:30 AM',
        'category': 'System',
      },
      {
        'title': 'Trading Tips: Bollinger Bands Squeeze',
        'content': 'Bollinger Bands on the M15 chart for EURUSDT are tightening. Low volatility periods are usually followed by strong price breakouts. Watch the boundaries.',
        'time': 'Yesterday',
        'category': 'Education',
      },
      {
        'title': 'Demo Account Created Successfully',
        'content': 'Welcome Nguyen Van A! Your MetaTrader 5 Demo Account #100001 has been initialized with 10 000.00 USD virtual balance and 1:100 leverage.',
        'time': '2 Jul',
        'category': 'Account',
      },
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121420),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.menu, color: Colors.white),
          onPressed: () {},
        ),
        title: const Text('Messages', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20)),
        actions: [
          IconButton(
            icon: const Icon(Icons.search, color: Colors.white),
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white),
            onPressed: () {},
          ),
        ],
      ),
      body: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: messages.length,
        separatorBuilder: (context, index) => const Divider(color: Color(0xFF1A1D2B), height: 1),
        itemBuilder: (context, index) {
          final msg = messages[index];
          final catColor = msg['category'] == 'News'
              ? Colors.redAccent
              : msg['category'] == 'System'
                  ? Colors.blue
                  : msg['category'] == 'Education'
                      ? Colors.orange
                      : Colors.green;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
            child: CrossAxisAlignmentRow(
              categoryColor: catColor,
              category: msg['category']!,
              title: msg['title']!,
              content: msg['content']!,
              time: msg['time']!,
            ),
          );
        },
      ),
    );
  }
}

class CrossAxisAlignmentRow extends StatelessWidget {
  final Color categoryColor;
  final String category;
  final String title;
  final String content;
  final String time;

  const CrossAxisAlignmentRow({
    super.key,
    required this.categoryColor,
    required this.category,
    required this.title,
    required this.content,
    required this.time,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left category tag box
        Container(
          width: 55,
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: categoryColor.withOpacity(0.12),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: categoryColor.withOpacity(0.3)),
          ),
          child: Text(
            category.toUpperCase(),
            style: TextStyle(color: categoryColor, fontSize: 8.5, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(width: 14),
        // Middle message details
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 5),
              Text(
                content,
                style: TextStyle(color: Colors.grey[400], fontSize: 12, height: 1.35),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Right time indicator
        Text(
          time,
          style: TextStyle(color: Colors.grey[600], fontSize: 10),
        ),
      ],
    );
  }
}
