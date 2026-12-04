/// Model Alamat Pengiriman Pelanggan.
///
/// Backend menyimpan alamat terpisah dari profil. Saat membuat pesanan,
/// backend mewajibkan `address_id`, bukan lagi hanya string alamat.
class AddressModel {
  final int id;
  final String recipientName;
  final String phone;
  final String detailAddress;
  final String? province;
  final String? city;
  final String? district;
  final String? postalCode;
  final double? latitude;
  final double? longitude;
  final bool isPrimary;
  final String? createdAt;
  final String? updatedAt;

  AddressModel({
    required this.id,
    required this.recipientName,
    required this.phone,
    required this.detailAddress,
    this.province,
    this.city,
    this.district,
    this.postalCode,
    this.latitude,
    this.longitude,
    required this.isPrimary,
    this.createdAt,
    this.updatedAt,
  });

  factory AddressModel.fromJson(Map<String, dynamic> json) {
    return AddressModel(
      id: int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      recipientName: json['recipient_name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      detailAddress: json['detail_address']?.toString() ?? '',
      province: json['province']?.toString(),
      city: json['city']?.toString(),
      district: json['district']?.toString(),
      postalCode: json['postal_code']?.toString(),
      latitude: double.tryParse(json['latitude']?.toString() ?? ''),
      longitude: double.tryParse(json['longitude']?.toString() ?? ''),
      isPrimary:
          json['is_primary'] == true ||
          json['is_primary'] == 1 ||
          json['is_primary'] == '1' ||
          json['is_primary'] == 'true',
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
    );
  }
}
