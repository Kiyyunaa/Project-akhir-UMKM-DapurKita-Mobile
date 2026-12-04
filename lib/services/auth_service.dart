import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_model.dart';
import 'api_service.dart';
import 'cart_service.dart';

/// Layanan Autentikasi untuk Login, Register, Profile, dan Role Guard.
class AuthService extends ChangeNotifier {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  UserModel? _currentUser;
  bool _isLoading = false;

  UserModel? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get isAdmin => _currentUser?.isAdmin ?? false;
  bool get isLoading => _isLoading;

  static const String _keyUserData = 'user_data_cache';

  /// Dipanggil saat role/id berubah supaya socket bisa join room yang sesuai.
  static void Function()? onProfileChanged;

  /// Inisialisasi membaca sesi login yang tersimpan
  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString(_keyUserData);
      final token = await ApiService.getToken();

      if (token != null && userJson != null) {
        _currentUser = UserModel.fromJson(jsonDecode(userJson));
        notifyListeners();
        // Profil disegarkan dulu oleh main.dart sebelum socket dan UI dijalankan.
      }
    } catch (_) {}
  }

  /// 1. Masuk Akun (Login)
  Future<UserModel> login(String email, String password) async {
    _isLoading = true;
    // Penanda 401 dari sesi/request sebelumnya harus dibersihkan sebelum
    // mencoba login dengan akun lain.
    ApiService.resetUnauthorized();
    notifyListeners();

    try {
      // Jangan kirim token lama ke endpoint login. Token milik akun sebelumnya
      // bisa membuat login akun lain gagal atau sesi baru tertimpa.
      final res = await ApiService.post('/api/auth/login', {
        'email': email.trim(),
        'password': password,
      }, includeAuth: false);

      final token = res['token']?.toString();
      final userData = res['data'];

      if (token == null || userData == null) {
        throw Exception('Respons masuk tidak valid dari server.');
      }

      await ApiService.setToken(token);
      ApiService.resetUnauthorized();
      _currentUser = UserModel.fromJson(userData);

      // Keranjang tidak boleh diwariskan dari akun sebelumnya.
      CartService().clear();

      // Simpan cache profil user, lalu segarkan data terbaru dari server
      // (alamat/telepon dipakai saat checkout).
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyUserData, jsonEncode(_currentUser!.toJson()));
      await fetchProfile();

      return _currentUser!;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 2. Daftar Akun Pelanggan (Register)
  ///
  /// Register sengaja TIDAK menyimpan token/sesi. Setelah berhasil, user
  /// harus masuk lewat halaman Login terlebih dahulu.
  Future<void> register({
    required String name,
    required String email,
    required String password,
    String? phone,
    String? address,
  }) async {
    _isLoading = true;
    ApiService.resetUnauthorized();
    notifyListeners();

    try {
      // Field opsional tidak boleh dikirim sebagai null (Zod backend menolak null).
      await ApiService.post('/api/auth/register', {
        'name': name.trim(),
        'email': email.trim(),
        'password': password,
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (address != null && address.trim().isNotEmpty)
          'address': address.trim(),
      }, includeAuth: false);

      // Pastikan tidak ada sesi/keranjang lama yang terbawa. Register bukan
      // proses login, jadi state lokal dikembalikan ke kondisi bersih.
      await ApiService.setToken(null);
      _currentUser = null;
      CartService().clear();

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyUserData);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 3. Ambil data profil terbaru dari server
  Future<UserModel?> fetchProfile() async {
    try {
      final res = await ApiService.get('/api/auth/profile');
      if (res['data'] != null) {
        final penggunaBaru = UserModel.fromJson(res['data']);
        final roleBerubah = _currentUser?.role != penggunaBaru.role;
        final idBerubah = _currentUser?.id != penggunaBaru.id;

        _currentUser = penggunaBaru;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_keyUserData, jsonEncode(_currentUser!.toJson()));
        notifyListeners();

        if (roleBerubah || idBerubah) onProfileChanged?.call();
        return _currentUser;
      }
    } catch (_) {}
    return null;
  }

  /// 4. Perbarui data profil
  Future<UserModel> updateProfile({
    String? name,
    String? phone,
    String? address,
  }) async {
    // Field kosong sengaja tidak dikirim. Backend memvalidasi nama minimal 2
    // karakter dan telepon minimal 8 karakter, jadi mengirim string kosong
    // akan membuat update profil gagal (400).
    final res = await ApiService.put('/api/auth/profile', {
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (address != null && address.trim().isNotEmpty)
        'address': address.trim(),
    });

    if (res['data'] != null) {
      _currentUser = UserModel.fromJson(res['data']);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyUserData, jsonEncode(_currentUser!.toJson()));
      notifyListeners();
      return _currentUser!;
    }
    throw Exception('Gagal memperbarui profil pengguna.');
  }

  /// 5. Keluar Akun (Logout)
  Future<void> logout() async {
    // Pastikan penanda 401 bersih. Kalau tidak, setelah 401 sekali saja
    // sesi berikutnya tidak pernah diarahkan ke halaman login lagi.
    ApiService.resetUnauthorized();

    try {
      // Beritahi backend supaya token lama langsung tidak berlaku
      await ApiService.post('/api/auth/logout', {});
    } catch (_) {
      // Walau server gagal, tetap logout di perangkat
    } finally {
      _currentUser = null;
      await ApiService.setToken(null);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyUserData);
      // Keranjang ikut dikosongkan supaya akun berikutnya tidak mewarisi
      // pesanan/total milik akun yang baru logout.
      CartService().clear();
      notifyListeners();
    }
  }
}
