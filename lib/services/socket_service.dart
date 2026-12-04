import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'api_service.dart';
import 'auth_service.dart';

/// Koneksi Socket.io untuk notifikasi realtime dari backend.
class SocketService {
  static io.Socket? _socket;

  static Future<void> connect() async {
    try {
      if (!AuthService().isLoggedIn) return;

      final token = await ApiService.getToken();
      final user = AuthService().currentUser;

      if (token == null || token.isEmpty || user == null) return;

      disconnect();

      final baseUrl = await ApiService.getBaseUrl();

      _socket = io.io(
        baseUrl,
        io.OptionBuilder()
            // Backend di Vercel (serverless) tidak mendukung upgrade WebSocket.
            // Pakai long-polling saja dan matikan upgrade agar tidak spam error
            // "was not upgraded to websocket" di log.
            .setTransports(['polling'])
            .setUpgrade(false)
            .disableAutoConnect()
            .setAuth({'token': token})
            .setReconnectionAttempts(3)
            .setTimeout(10000)
            .build(),
      );

      final socket = _socket!;

      // Cukup laporkan satu kali agar log tidak banjir saat reconnect.
      var errorReported = false;

      void reportError(String label, dynamic error) {
        if (errorReported) return;
        errorReported = true;
        debugPrint('Socket.IO $label: $error');
      }

      socket.onConnect((_) {
        debugPrint('Socket.IO berhasil terhubung.');
      });

      socket.onConnectError((error) {
        reportError('connection error', error);
      });

      socket.onError((error) {
        reportError('error', error);
      });

      socket.on('new_order', (_) {
        ApiService.notifyRealtime('new_order');
      });

      socket.on('order_status_updated', (_) {
        ApiService.notifyRealtime('order_status_updated');
      });

      socket.on('new_product', (_) {
        ApiService.notifyRealtime('new_product');
      });

      // Event pengeluaran: diteruskan ke listener lokal (dashboard) supaya
      // ringkasan keuangan langsung berubah tanpa refresh manual.
      socket.on('new_expense', (_) {
        ApiService.notifyRealtime('expense_updated');
      });

      socket.on('expense_updated', (_) {
        ApiService.notifyRealtime('expense_updated');
      });

      socket.on('expense_deleted', (_) {
        ApiService.notifyRealtime('expense_updated');
      });

      // Event kategori: diteruskan ke homepage user supaya filter kategori
      // langsung berubah saat admin tambah/ubah/hapus kategori.
      void notifyCategoryChange(_) {
        ApiService.notifyRealtime('category_changed');
      }

      socket.on('new_category', notifyCategoryChange);
      socket.on('category_created', notifyCategoryChange);
      socket.on('category_updated', notifyCategoryChange);
      socket.on('category_deleted', notifyCategoryChange);
      socket.on('category_changed', notifyCategoryChange);

      socket.connect();
    } catch (error) {
      // Notifikasi realtime bersifat opsional. Kegagalan menyiapkan socket
      // (misalnya storage web atau koneksi polling) tidak boleh menggagalkan
      // proses login atau membuat halaman blank.
      debugPrint('Socket.IO tidak dapat disiapkan: $error');
      disconnect();
    }
  }

  static void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
  }
}
