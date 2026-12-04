import 'package:material_ui/material_ui.dart';

import '../../models/address_model.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/cart_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/formatters.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';

/// Halaman Checkout Pemesanan (Pilih Alamat, Catatan, & Metode Pembayaran)
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _addressController = TextEditingController();
  final _recipientNameController = TextEditingController();
  final _recipientPhoneController = TextEditingController();
  final _notesController = TextEditingController();
  String _selectedPaymentMethod = 'cod'; // 'cod', 'transfer', 'qris'
  bool _isLoading = false;

  // Backend mewajibkan address_id saat membuat pesanan.
  List<AddressModel> _addresses = [];
  int? _selectedAddressId;
  bool _addressesLoaded = false;
  bool _addressLoadFailed = false;

  /// Dipakai supaya hasil fetch alamat yang datang belakangan tidak menimpa
  /// nilai yang sedang diketik user.
  bool _userEditedAddress = false;

  /// Tandai form alamat sudah disentuh user. Fetch alamat yang selesai
  /// belakangan tidak boleh mengubah isian yang sedang dipakai.
  void _markAddressEdited() {
    _userEditedAddress = true;
  }

  @override
  void initState() {
    super.initState();
    final user = AuthService().currentUser;
    if (user != null) {
      _addressController.text = user.address ?? '';
      _recipientNameController.text = user.name;
      _recipientPhoneController.text = user.phone ?? '';
    }
    _fetchAddresses();
  }

  @override
  void dispose() {
    _addressController.dispose();
    _recipientNameController.dispose();
    _recipientPhoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  /// Ambil alamat tersimpan milik user yang sedang login.
  Future<void> _fetchAddresses() async {
    try {
      final res = await ApiService.get('/api/addresses');
      final list = (res['data'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(AddressModel.fromJson)
          .toList();

      if (!mounted) return;

      setState(() {
        _addresses = list;
        _addressesLoaded = true;
        _addressLoadFailed = false;

        // Jaga agar dropdown tidak memakai id yang sudah tidak ada di daftar.
        if (_selectedAddressId != null &&
            !list.any((a) => a.id == _selectedAddressId)) {
          _selectedAddressId = null;
        }

        // Kalau user sudah mulai mengedit, jangan timpa field-nya.
        if (!_userEditedAddress && list.isNotEmpty) {
          final primary = list.firstWhere(
            (a) => a.isPrimary,
            orElse: () => list.first,
          );
          _selectedAddressId = primary.id;
          if (primary.recipientName.isNotEmpty) {
            _recipientNameController.text = primary.recipientName;
          }
          if (primary.phone.isNotEmpty) {
            _recipientPhoneController.text = primary.phone;
          }
          if (primary.detailAddress.isNotEmpty) {
            _addressController.text = primary.detailAddress;
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      // Jika gagal memuat alamat, form tetap bisa dipakai dan alamat baru
      // akan dibuat otomatis saat pesanan dibuat.
      setState(() {
        _addressesLoaded = true;
        _addressLoadFailed = true;
      });
    }
  }

  void _applyAddress(AddressModel address) {
    setState(() {
      // Pilih alamat = user sengaja mengganti nilai, jadi flag edit di-reset.
      _userEditedAddress = false;
      _selectedAddressId = address.id;
      if (address.recipientName.isNotEmpty) {
        _recipientNameController.text = address.recipientName;
      }
      if (address.phone.isNotEmpty) {
        _recipientPhoneController.text = address.phone;
      }
      if (address.detailAddress.isNotEmpty) {
        _addressController.text = address.detailAddress;
      }
    });
  }

  /// Pastikan alamat yang dipilih tersimpan di backend dan kembalikan id-nya.
  /// Form boleh diedit; perubahannya ikut disinkronkan ke alamat terpilih.
  Future<int> _ensureAddressId({
    required String nama,
    required String telepon,
    required String alamat,
  }) async {
    final payload = <String, dynamic>{
      'recipient_name': nama,
      'phone': telepon,
      'detail_address': alamat,
    };

    if (_selectedAddressId == null) {
      final res = await ApiService.post('/api/addresses', {
        ...payload,
        'is_primary': _addresses.isEmpty,
      });
      final id = int.tryParse(res['data']?['id']?.toString() ?? '') ?? 0;
      if (id == 0) {
        throw Exception('Gagal menyimpan alamat pengiriman.');
      }

      final created = AddressModel.fromJson({
        ...(res['data'] is Map ? res['data'] as Map<String, dynamic> : {}),
        'id': id,
        'recipient_name': nama,
        'phone': telepon,
        'detail_address': alamat,
      });
      if (!mounted) return id;
      setState(() {
        _addresses = [created, ..._addresses];
        _selectedAddressId = id;
      });
      return id;
    }

    final id = _selectedAddressId!;
    final alamatTersimpan = _addresses.where((a) => a.id == id);
    final tersimpan = alamatTersimpan.isEmpty ? null : alamatTersimpan.first;
    final perluDiperbarui =
        tersimpan == null ||
        tersimpan.recipientName != nama ||
        tersimpan.phone != telepon ||
        tersimpan.detailAddress != alamat;

    if (perluDiperbarui) {
      await ApiService.put('/api/addresses/$id', {
        ...payload,
        'is_primary': tersimpan?.isPrimary ?? false,
      });

      if (!mounted) return id;
      setState(() {
        final index = _addresses.indexWhere((a) => a.id == id);
        if (index >= 0) {
          _addresses[index] = AddressModel(
            id: id,
            recipientName: nama,
            phone: telepon,
            detailAddress: alamat,
            province: tersimpan?.province,
            city: tersimpan?.city,
            district: tersimpan?.district,
            postalCode: tersimpan?.postalCode,
            latitude: tersimpan?.latitude,
            longitude: tersimpan?.longitude,
            isPrimary: tersimpan?.isPrimary ?? false,
            createdAt: tersimpan?.createdAt,
            updatedAt: tersimpan?.updatedAt,
          );
        }
      });
    }

    return id;
  }

  Future<void> _handleCreateOrder() async {
    final cart = CartService();
    if (cart.items.isEmpty) return;

    // Jangan mengirim pesanan tanpa sesi yang valid. Ini mencegah pesanan
    // dibuat atas akun yang sudah logout/berganti.
    if (!AuthService().isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sesi berakhir. Silakan masuk kembali.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final alamat = _addressController.text.trim();
    final namaPenerima = _recipientNameController.text.trim();
    final teleponPenerima = _recipientPhoneController.text.trim();

    if (namaPenerima.length < 2 ||
        (teleponPenerima.isNotEmpty && teleponPenerima.length < 8)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nama penerima minimal 2 karakter dan telepon minimal 8 karakter.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    if (alamat.isEmpty || alamat.length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Alamat pengiriman wajib diisi dan minimal 5 karakter.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Periksa stok terbaru setiap produk dari backend.
      for (final item in cart.items) {
        final response = await ApiService.get(
          '/api/products/${item.product.id}',
        );

        final productData = response['data'];

        if (productData == null) {
          throw Exception('Produk ${item.product.name} tidak ditemukan.');
        }

        final stokTerbaru = int.tryParse('${productData['stock']}') ?? 0;

        final statusTersedia = productData['is_available'];

        final tersedia =
            statusTersedia == true ||
            statusTersedia == 1 ||
            statusTersedia == '1' ||
            statusTersedia == 'true';

        if (!tersedia || stokTerbaru <= 0) {
          throw Exception('${item.product.name} sedang habis.');
        }

        if (item.quantity > stokTerbaru) {
          throw Exception(
            'Stok ${item.product.name} hanya tersisa $stokTerbaru. '
            'Silakan sesuaikan jumlah di keranjang.',
          );
        }
      }

      // Siapkan data pesanan.
      final itemsPayload = cart.items.map((item) {
        return {'product_id': item.product.id, 'quantity': item.quantity};
      }).toList();

      final notes = _notesController.text.trim();

      // Simpan/sinkronkan alamat lebih dulu karena backend sekarang mewajibkan
      // address_id di payload pesanan.
      final addressId = await _ensureAddressId(
        nama: namaPenerima,
        telepon: teleponPenerima,
        alamat: alamat,
      );

      // Kirim pesanan ke backend.
      debugPrint(
        '[CHECKOUT] POST /api/orders address_id=$addressId '
        'items=$itemsPayload payment=$_selectedPaymentMethod',
      );
      final res = await ApiService.post('/api/orders', {
        'items': itemsPayload,
        'address_id': addressId,
        'delivery_address': alamat,
        'recipient_name': namaPenerima,
        'recipient_phone': teleponPenerima,
        if (notes.isNotEmpty) 'notes': notes,
        'payment_method': _selectedPaymentMethod,
      });

      // Keranjang hanya dikosongkan jika pesanan berhasil.
      cart.clear();

      if (!mounted) return;

      final orderData = res['data'];
      final orderCode = orderData?['order_code']?.toString() ?? '';
      final navigator = Navigator.of(context);

      // Dialog tidak boleh ditutup lewat tombol back. Setelah pesanan dibuat,
      // checkout harus selesai supaya user tidak membuat pesanan ganda dari
      // keranjang yang sudah dikosongkan.
      final lihatPesanan = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: AppColors.success, size: 28),
                SizedBox(width: 8),
                Text('Pesanan Dibuat!'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  orderCode.isEmpty
                      ? 'Pesanan Anda berhasil dibuat.'
                      : 'Nomor Pesanan: $orderCode',
                ),
                const SizedBox(height: 8),
                Text(
                  _selectedPaymentMethod == 'cod'
                      ? 'Pesanan Anda dengan metode Bayar di Tempat (COD) sedang diproses penjual.'
                      : 'Silakan lakukan pembayaran lalu unggah foto bukti transfer di halaman Pesanan Saya.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forestGreen,
                  foregroundColor: AppColors.white,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Lihat Pesanan'),
              ),
            ],
          ),
        ),
      );

      // Tutup halaman checkout dan beri tahu CartScreen untuk membuka tab
      // Pesanan. Ini memperbaiki tombol Lihat Pesanan yang sebelumnya kembali
      // ke tab Keranjang.
      if (!mounted) return;
      navigator.pop(lihatPesanan ?? false);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = CartService();

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: const Text(
          'Konfirmasi Pesanan',
          style: TextStyle(
            color: AppColors.charcoal,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        backgroundColor: AppColors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: AppColors.charcoal),
      ),
      body: SingleChildScrollView(
        // Biarkan keyboard tertutup saat user menggulir form, sehingga area
        // isian tidak terasa "hilang" di balik keyboard.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ringkasan Item
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ringkasan Pesanan',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.charcoal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...cart.items.map(
                    (it) => Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${it.product.name} (x${it.quantity})',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.charcoal,
                            ),
                          ),
                          Text(
                            Formatters.formatRupiah(it.subtotal),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Pembayaran',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        Formatters.formatRupiah(cart.totalAmount),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.forestGreen,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Form Pengiriman
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Informasi Pengiriman',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.charcoal,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Pilih alamat tersimpan. Field di bawahnya bisa diedit;
                  // perubahannya akan disinkronkan ke alamat terpilih.
                  _buildAddressPicker(),
                  const SizedBox(height: 12),
                  CustomTextField(
                    controller: _recipientNameController,
                    label: 'Nama Penerima',
                    hint: 'Nama orang yang menerima pesanan',
                    prefixIcon: Icons.person_outline,
                    onTap: _markAddressEdited,
                    onChanged: (_) => _markAddressEdited(),
                  ),
                  const SizedBox(height: 12),
                  CustomTextField(
                    controller: _recipientPhoneController,
                    label: 'Telepon Penerima',
                    hint: '08xxxxxxxxxx',
                    prefixIcon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                    onTap: _markAddressEdited,
                    onChanged: (_) => _markAddressEdited(),
                  ),
                  const SizedBox(height: 12),
                  CustomTextField(
                    controller: _addressController,
                    label: 'Alamat Lengkap Pengiriman',
                    hint: 'Contoh: Jl. Melati No. 5, RT 02/03, Bandung',
                    prefixIcon: Icons.location_on_outlined,
                    maxLines: 2,
                    onTap: _markAddressEdited,
                    onChanged: (_) => _markAddressEdited(),
                  ),
                  const SizedBox(height: 14),
                  CustomTextField(
                    controller: _notesController,
                    label: 'Catatan untuk Penjual (Opsional)',
                    hint: 'Contoh: Jangan terlalu pedas, bungkus terpisah',
                    prefixIcon: Icons.note_outlined,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Pilihan Metode Pembayaran
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pilih Metode Pembayaran',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.charcoal,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildPaymentRadio(
                    value: 'cod',
                    title: 'COD (Bayar di Tempat)',
                    subtitle: 'Bayar tunai langsung saat pesanan diantar kurir',
                    icon: Icons.local_shipping_outlined,
                  ),
                  const Divider(height: 1),
                  _buildPaymentRadio(
                    value: 'transfer',
                    title: 'Transfer Bank',
                    subtitle: 'BCA / Mandiri / BRI (Upload bukti transfer setelah pesan)',
                    icon: Icons.account_balance_outlined,
                  ),
                  const Divider(height: 1),
                  _buildPaymentRadio(
                    value: 'qris',
                    title: 'QRIS',
                    subtitle: 'Scan QRIS dari aplikasi GoPay, OVO, Dana, atau Mobile Banking',
                    icon: Icons.qr_code_scanner,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Tombol Pesan
            CustomButton(
              text: 'Konfirmasi & Buat Pesanan',
              isLoading: _isLoading,
              onPressed: _handleCreateOrder,
              icon: Icons.check_circle_outline,
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  /// Bagian alamat sengaja selalu dirender (walaupun daftar alamat masih
  /// dimuat atau kosong). Sebelumnya widget ini berganti dari teks menjadi
  /// dropdown saat fetch selesai, sehingga form terlihat berubah/berkedip dan
  /// isian bisa tertimpa data alamat yang datang belakangan.
  Widget _buildAddressPicker() {
    final hasAddresses = _addresses.isNotEmpty;

    final String helperText;
    if (hasAddresses) {
      helperText =
          'Pilih alamat tersimpan atau ubah kolom di bawah. '
          'Perubahan disimpan saat pesanan dibuat.';
    } else if (!_addressesLoaded) {
      helperText = 'Memuat alamat tersimpan...';
    } else if (_addressLoadFailed) {
      helperText =
          'Alamat tersimpan gagal dimuat. Silakan isi alamat secara manual.';
    } else {
      helperText =
          'Belum ada alamat tersimpan. Alamat yang Anda isi akan disimpan '
          'otomatis saat memesan.';
    }

    return DropdownButtonFormField<int>(
      // FormField hanya memakai initialValue saat pertama dibuat. Key ini
      // memastikan pilihan ikut berubah ketika alamat utama selesai dimuat
      // atau alamat baru berhasil disimpan.
      key: ValueKey<int?>(_selectedAddressId),
      initialValue: _selectedAddressId,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Pilih Alamat Tersimpan',
        helperText: helperText,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
      items: _addresses.map((address) {
        return DropdownMenuItem<int>(
          value: address.id,
          child: Text(
            address.detailAddress,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        );
      }).toList(),
      onChanged: hasAddresses
          ? (id) {
              if (id == null) return;
              final selected = _addresses.firstWhere((a) => a.id == id);
              _applyAddress(selected);
            }
          : null,
    );
  }

  Widget _buildPaymentRadio({
    required String value,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _selectedPaymentMethod == value;
    return InkWell(
      onTap: () => setState(() => _selectedPaymentMethod = value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10.0),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? AppColors.forestGreen : AppColors.textMuted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: AppColors.charcoal,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            Radio<String>(
              value: value,
              groupValue: _selectedPaymentMethod,
              activeColor: AppColors.forestGreen,
              onChanged: (val) {
                if (val != null) setState(() => _selectedPaymentMethod = val);
              },
            ),
          ],
        ),
      ),
    );
  }
}
