import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layanan API terpusat untuk komunikasi Flutter dengan backend DapurKita.
class ApiService {
  static const String _keyToken = 'auth_token';

  /// Alamat backend bisa dioverride saat build/run, misalnya untuk web yang
  /// memakai proxy/domain same-origin milik frontend:
  /// `flutter run -d chrome --dart-define=API_BASE_URL=https://domain-anda`
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://project-akhir-umkm-dapur-kita-uxjc.vercel.app',
  );

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static String _normalizeBaseUrl(String url) {
    var normalized = url.trim();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static const int maxImageSize = 5 * 1024 * 1024;

  static void Function()? onUnauthorized;
  static bool _unauthorizedHandled = false;

  static final List<void Function(String)> _realtimeListeners = [];

  static void resetUnauthorized() {
    _unauthorizedHandled = false;
  }

  static void addRealtimeListener(void Function(String) listener) {
    if (!_realtimeListeners.contains(listener)) {
      _realtimeListeners.add(listener);
    }
  }

  static void removeRealtimeListener(void Function(String) listener) {
    _realtimeListeners.remove(listener);
  }

  static void notifyRealtime(String event) {
    for (final listener in List<void Function(String)>.from(
      _realtimeListeners,
    )) {
      listener(event);
    }
  }

  static Future<String> getBaseUrl() async {
    // Pastikan tidak ada trailing slash agar gabungan dengan endpoint
    // tidak menghasilkan "//api/..." yang memicu redirect 308 dari Vercel.
    return _normalizeBaseUrl(defaultBaseUrl);
  }

  static Uri? parseBaseUrl(String url) {
    final uri = Uri.tryParse(url.trim());

    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    return uri;
  }

  static Future<void> setToken(String? token) async {
    final prefs = await SharedPreferences.getInstance();

    if (token == null || token.isEmpty) {
      try {
        await _secureStorage.delete(key: _keyToken);
      } catch (_) {
        // Secure storage bisa tidak tersedia (misalnya web non-HTTPS).
      }
      await prefs.remove(_keyToken);
      return;
    }

    // Di web, flutter_secure_storage hanya berfungsi pada secure context
    // (HTTPS atau localhost). Saat web dibuka lewat http/IP, penyimpanan
    // secure bisa melempar error dan membuat login seolah gagal walau
    // kredensial sudah benar. localStorage (SharedPreferences) selalu bisa
    // dipakai sebagai penyimpanan sesi di web.
    if (kIsWeb) {
      await prefs.setString(_keyToken, token);
      try {
        await _secureStorage.delete(key: _keyToken);
      } catch (_) {}
      return;
    }

    try {
      await _secureStorage.write(key: _keyToken, value: token);
      await prefs.remove(_keyToken);
    } catch (_) {
      // Fallback agar sesi tetap tersimpan bila secure storage bermasalah.
      await prefs.setString(_keyToken, token);
    }
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();

    if (kIsWeb) {
      final webToken = prefs.getString(_keyToken);
      if (webToken != null && webToken.isNotEmpty) return webToken;

      // Migrasi token lama yang sebelumnya disimpan di secure storage.
      try {
        final secureToken = await _secureStorage.read(key: _keyToken);
        if (secureToken != null && secureToken.isNotEmpty) {
          await prefs.setString(_keyToken, secureToken);
          return secureToken;
        }
      } catch (_) {}
      return null;
    }

    try {
      final token = await _secureStorage.read(key: _keyToken);
      if (token != null && token.isNotEmpty) {
        return token;
      }
    } catch (_) {
      // Lanjut ke fallback SharedPreferences.
    }

    final oldToken = prefs.getString(_keyToken);

    if (oldToken != null && oldToken.isNotEmpty) {
      await setToken(oldToken);
      return oldToken;
    }

    return null;
  }

  static Future<Map<String, String>> _getHeaders({
    bool isJson = true,
    bool includeAuth = true,
  }) async {
    final headers = <String, String>{};

    if (isJson) {
      headers['Content-Type'] = 'application/json';
      headers['Accept'] = 'application/json';
    }

    // Endpoint login/register tidak boleh mengirim token lama. Token yang
    // tersisa dari akun sebelumnya bisa membuat request autentikasi ditolak
    // atau membuat sesi baru tertimpa sesi lama.
    if (includeAuth) {
      final token = await getToken();

      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    return headers;
  }

  static Future<Uri> _buildUri(String endpoint) async {
    final base = await getBaseUrl();
    final path = endpoint.trim().replaceFirst(RegExp(r'^/+'), '');
    final uri = Uri.parse('$base/$path');

    debugPrint('API REQUEST URL: $uri');

    return uri;
  }

  /// Mendeteksi format gambar berdasarkan signature isi file.
  /// Tidak hanya mengandalkan ekstensi nama file.
  static Map<String, String>? _detectImageFormat(Uint8List bytes) {
    // JPEG
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return {'extension': 'jpg', 'mime': 'image/jpeg'};
    }

    // PNG
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return {'extension': 'png', 'mime': 'image/png'};
    }

    // WEBP
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return {'extension': 'webp', 'mime': 'image/webp'};
    }

    return null;
  }

  /// Menangani respons HTTP.
  static dynamic _handleResponse(http.Response response, {String? endpoint}) {
    if (response.statusCode == 401 &&
        endpoint != null &&
        !endpoint.contains('/api/auth/login') &&
        !endpoint.contains('/api/auth/logout') &&
        !_unauthorizedHandled) {
      _unauthorizedHandled = true;
      onUnauthorized?.call();
    }

    dynamic body;

    try {
      body = jsonDecode(response.body);
    } catch (_) {
      body = {'message': response.body};
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    String errorMsg = 'Terjadi kesalahan (${response.statusCode})';

    if (response.statusCode == 429) {
      errorMsg = 'Terlalu banyak percobaan. Silakan tunggu beberapa saat.';
    }

    if (body is Map && body['message'] != null) {
      errorMsg = body['message'].toString();

      if (body['errors'] is List) {
        final errList = (body['errors'] as List)
            .map(
              (e) => e is Map ? (e['message'] ?? e.toString()) : e.toString(),
            )
            .join(', ');

        if (errList.isNotEmpty) {
          errorMsg += ': $errList';
        }
      }
    }

    throw Exception(errorMsg);
  }

  static Future<http.Response> _sendJsonRequest(
    String method,
    String endpoint, {
    Map<String, dynamic>? data,
    bool includeAuth = true,
  }) async {
    var uri = await _buildUri(endpoint);
    final body = data == null ? null : jsonEncode(data);

    for (var redirects = 0; redirects <= 5; redirects++) {
      final headers = await _getHeaders(includeAuth: includeAuth);
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = body;

      final streamed = await request.send().timeout(
        const Duration(seconds: 15),
      );
      final response = await http.Response.fromStream(streamed);

      final status = response.statusCode;
      final isRedirect =
          status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308;
      if (!isRedirect || redirects >= 5) return response;

      var location = response.headers['location'];
      if (location == null || location.isEmpty) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map && decoded['redirect'] is String) {
            location = decoded['redirect'] as String;
          }
        } catch (_) {}
      }
      if (location == null || location.isEmpty) return response;

      debugPrint('[API] Redirect $status $method $uri -> $location');
      uri = uri.resolve(location);
      // 303 setelah POST sebaiknya jadi GET tanpa body; untuk API kita pertahankan method/body.
    }

    // Fallback, seharusnya tidak tercapai.
    final headers = await _getHeaders(includeAuth: includeAuth);
    return http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
  }

  /// GET request.
  static Future<dynamic> get(String endpoint) async {
    try {
      final response = await _sendJsonRequest('GET', endpoint);
      return _handleResponse(response, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// POST request.
  static Future<dynamic> post(
    String endpoint,
    Map<String, dynamic> data, {
    bool includeAuth = true,
  }) async {
    try {
      final response = await _sendJsonRequest(
        'POST',
        endpoint,
        data: data,
        includeAuth: includeAuth,
      );
      return _handleResponse(response, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// PUT request.
  static Future<dynamic> put(String endpoint, Map<String, dynamic> data) async {
    try {
      final response = await _sendJsonRequest('PUT', endpoint, data: data);
      return _handleResponse(response, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// PATCH request.
  static Future<dynamic> patch(
    String endpoint,
    Map<String, dynamic> data,
  ) async {
    try {
      final response = await _sendJsonRequest('PATCH', endpoint, data: data);
      return _handleResponse(response, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// DELETE request.
  static Future<dynamic> delete(String endpoint) async {
    try {
      final response = await _sendJsonRequest('DELETE', endpoint);
      return _handleResponse(response, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// Upload file menggunakan multipart/form-data.
  ///
  /// Gambar dibaca sebagai bytes agar MIME type dapat ditentukan
  /// berdasarkan isi file, bukan hanya ekstensi path.
  static Future<dynamic> uploadMultipart(
    String endpoint, {
    Map<String, String>? fields,
    String? fileFieldName,
    String? filePath,
    Uint8List? fileBytes,
    String? filename,
    String method = 'POST',
  }) async {
    try {
      final uri = await _buildUri(endpoint);

      // Siapkan bytes gambar sekali saja supaya tidak perlu dibaca ulang
      // jika request harus diulang setelah redirect.
      Uint8List? uploadBytes;
      String? uploadFilename;
      String? uploadMime;

      if (fileFieldName != null) {
        Uint8List? bytes = fileBytes;

        String originalName = filename ?? 'upload_image';

        if (filePath != null && filePath.isNotEmpty) {
          final file = File(filePath);

          if (!await file.exists()) {
            throw Exception('Berkas gambar tidak ditemukan.');
          }

          bytes = await file.readAsBytes();

          final pathName = file.uri.pathSegments.isNotEmpty
              ? file.uri.pathSegments.last
              : 'upload_image';

          originalName = filename ?? pathName;
        }

        if (bytes == null) {
          throw Exception('Berkas gambar belum dipilih.');
        }

        if (bytes.isEmpty) {
          throw Exception('Berkas gambar kosong.');
        }

        if (bytes.length > maxImageSize) {
          throw Exception('Ukuran gambar maksimal 5MB.');
        }

        final format = _detectImageFormat(bytes);

        if (format == null) {
          throw Exception(
            'Format berkas tidak valid. Gunakan JPG, PNG, atau WEBP.',
          );
        }

        // Nama file dinormalisasi mengikuti format asli file.
        uploadBytes = bytes;
        uploadFilename =
            'product_${DateTime.now().millisecondsSinceEpoch}.'
            '${format['extension']}';
        uploadMime = format['mime'];

        debugPrint('[UPLOAD] Nama asli: $originalName');
        debugPrint('[UPLOAD] Nama upload: $uploadFilename');
        debugPrint('[UPLOAD] MIME: $uploadMime');
        debugPrint('[UPLOAD] Ukuran: ${bytes.length} bytes');
      }

      // MultipartRequest tidak bisa dikirim dua kali, jadi buat request baru
      // untuk setiap attempt (termasuk saat mengikuti redirect). Token juga
      // dibaca ulang tiap attempt supaya tidak memakai token lama kalau sesi
      // berganti di tengah request (misalnya setelah 401).
      Future<http.MultipartRequest> buildRequest(Uri target) async {
        final request = http.MultipartRequest(method, target);
        final token = await getToken();

        request.headers['Accept'] = 'application/json';

        if (token != null && token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }

        if (fields != null) {
          request.fields.addAll(fields);
        }

        if (fileFieldName != null &&
            uploadBytes != null &&
            uploadFilename != null &&
            uploadMime != null) {
          request.files.add(
            http.MultipartFile.fromBytes(
              fileFieldName,
              uploadBytes,
              filename: uploadFilename,
              contentType: MediaType.parse(uploadMime),
            ),
          );
        }

        return request;
      }

      var target = uri;
      http.Response? response;

      // package:http tidak mengikuti redirect untuk multipart, jadi ikuti
      // manual dengan method + body yang sama (semantics 307/308).
      for (var redirects = 0; redirects <= 5; redirects++) {
        final streamedResponse = await (await buildRequest(target))
            .send()
            .timeout(const Duration(seconds: 45));
        response = await http.Response.fromStream(streamedResponse);

        debugPrint('[UPLOAD] HTTP status: ${response.statusCode}');
        debugPrint('[UPLOAD] Response: ${response.body}');

        final status = response.statusCode;
        final isRedirect =
            status == 301 ||
            status == 302 ||
            status == 303 ||
            status == 307 ||
            status == 308;
        if (!isRedirect || redirects >= 5) break;

        var location = response.headers['location'];
        if (location == null || location.isEmpty) {
          try {
            final body = jsonDecode(response.body);
            if (body is Map && body['redirect'] is String) {
              location = body['redirect'] as String;
            }
          } catch (_) {}
        }

        if (location == null || location.isEmpty) break;

        debugPrint('[UPLOAD] Redirect $status ke $location');
        target = target.resolve(location);
      }

      return _handleResponse(response!, endpoint: endpoint);
    } catch (e) {
      await _handleNetworkError(e);
      rethrow;
    }
  }

  /// Menangani kesalahan jaringan.
  static Future<void> _handleNetworkError(dynamic error) async {
    final base = await getBaseUrl();
    final detail = error.toString();

    if (detail.contains('SocketException') ||
        detail.contains('Failed host lookup') ||
        detail.contains('Connection refused')) {
      throw Exception(
        'Gagal terhubung ke server DapurKita ($base). '
        'Periksa koneksi internet dan server.',
      );
    }

    if (error is TimeoutException) {
      throw Exception(
        'Koneksi ke server ($base) terlalu lama. Silakan coba lagi.',
      );
    }

    if (detail.contains('ClientException') ||
        detail.contains('Failed to fetch') ||
        detail.contains('XMLHttpRequest error')) {
      final webHint = kIsWeb
          ? ' Jika memakai web, pastikan alamat aplikasi (origin) diizinkan '
                'oleh server (CORS).'
          : '';
      throw Exception(
        'Gagal terhubung ke server DapurKita ($base). '
        'Periksa koneksi perangkat.$webHint',
      );
    }
  }
}
