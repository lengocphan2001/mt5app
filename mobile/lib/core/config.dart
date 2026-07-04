import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io' show Platform;

class AppConfig {
  // =========================================================================
  // CẤU HÌNH IP BACKEND TẠI ĐÂY:
  // - Nếu dùng Android Emulator (mặc định của Google): giữ nguyên '10.0.2.2'
  // - Nếu dùng Genymotion Emulator: đổi thành '10.0.3.2'
  // - Nếu dùng THIẾT BỊ THẬT (Real Phone) hoặc giả lập khác (Nox, LDPlayer): 
  //   Đổi thành IP cục bộ của máy tính bạn (ví dụ: '192.168.1.54')
  // =========================================================================
  static const String customIp = '192.168.1.54'; 
  
  static const int backendPort = 8080;

  static String get backendHost {
    if (kIsWeb) {
      return '127.0.0.1';
    }
    if (Platform.isAndroid) {
      return customIp;
    }
    return '127.0.0.1';
  }

  static String get httpUrl => 'http://$backendHost:$backendPort';
  static String get wsUrl => 'ws://$backendHost:$backendPort/ws';
}
