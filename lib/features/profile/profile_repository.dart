import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_endpoints.dart';

class MobileUserProfile {
  const MobileUserProfile({
    required this.id,
    required this.email,
    required this.firstName,
    required this.lastName,
    required this.role,
    required this.countryCode,
    required this.phoneNumber,
    required this.profile,
    required this.isActive,
    this.companyName = '',
    this.createdAt,
    this.lastLogin,
  });

  final int id;
  final String email;
  final String companyName;
  final String firstName;
  final String lastName;
  final String role;
  final String countryCode;
  final String phoneNumber;
  final Map<String, dynamic> profile;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? lastLogin;

  String get companyLogoUrl {
    final preferences = profile['preferences'];
    for (final value in [
      profile['company_logo_url'],
      preferences is Map ? preferences['company_logo_url'] : null,
    ]) {
      final url = safeCompanyLogoUrl(value);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  static String safeCompanyLogoUrl(Object? value) {
    final uri = Uri.tryParse(value?.toString().trim() ?? '');
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri.toString()
        : '';
  }

  String get fullName => '$firstName $lastName'.trim();

  factory MobileUserProfile.fromResponse(dynamic response) {
    final root = response is Map
        ? Map<String, dynamic>.from(response)
        : <String, dynamic>{};
    final data = root['data'] is Map
        ? Map<String, dynamic>.from(root['data'] as Map)
        : root;
    final user = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : data;
    return MobileUserProfile(
      id: int.tryParse('${user['id'] ?? 0}') ?? 0,
      email: (user['email'] ?? '').toString(),
      companyName: (user['company_name'] ?? '').toString().trim(),
      firstName: (user['first_name'] ?? '').toString(),
      lastName: (user['last_name'] ?? '').toString(),
      role: (user['role'] ?? '').toString(),
      countryCode: (user['country_code'] ?? '').toString(),
      phoneNumber: (user['phone_number'] ?? '').toString(),
      profile: {
        if (user['profile'] is Map)
          ...Map<String, dynamic>.from(user['profile'] as Map),
        if (safeCompanyLogoUrl(user['company_logo_url']).isNotEmpty)
          'company_logo_url': user['company_logo_url'],
      },
      isActive: user['is_active'] != false,
      createdAt: DateTime.tryParse(
        (user['created_at'] ?? user['date_joined'] ?? '').toString(),
      ),
      lastLogin: DateTime.tryParse((user['last_login'] ?? '').toString()),
    );
  }
}

class ProfileRepository {
  ProfileRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Future<MobileUserProfile> fetchProfile() => _apiClient.get<MobileUserProfile>(
    ApiEndpoints.userProfile,
    parser: MobileUserProfile.fromResponse,
  );

  Future<String> uploadCompanyLogo(Uint8List bytes, String filename) async {
    final extension = filename.split('.').last.toLowerCase();
    final mime = switch (extension) {
      'png' => 'png',
      'jpg' || 'jpeg' => 'jpeg',
      'webp' => 'webp',
      _ => null,
    };
    if (mime == null || bytes.isEmpty || bytes.length > 3 * 1024 * 1024) {
      throw const FormatException('Use PNG, JPG or WebP up to 3 MB.');
    }
    return _apiClient.post<String>(
      ApiEndpoints.uploadCompanyLogo,
      data: FormData.fromMap({
        'image': MultipartFile.fromBytes(
          bytes,
          filename: filename,
          contentType: DioMediaType('image', mime),
        ),
      }),
      parser: (response) {
        final data = response is Map ? response['data'] : null;
        final url = MobileUserProfile.safeCompanyLogoUrl(
          data is Map ? data['company_logo_url'] : null,
        );
        if (response is! Map || response['success'] != true || url.isEmpty) {
          throw const FormatException('Company logo upload failed.');
        }
        return url;
      },
    );
  }

  Future<MobileUserProfile> updateProfile({
    String? firstName,
    String? lastName,
    String? countryCode,
    String? phoneNumber,
    String? address,
    String? city,
    String? state,
    String? country,
    String? postalCode,
  }) => _apiClient.patch<MobileUserProfile>(
    ApiEndpoints.updateUserProfile,
    data: {
      if (firstName != null) 'first_name': firstName.trim(),
      if (lastName != null) 'last_name': lastName.trim(),
      if (countryCode != null) 'country_code': countryCode.trim(),
      if (phoneNumber != null) 'phone_number': phoneNumber.trim(),
      if (address != null) 'address': address.trim(),
      if (city != null) 'city': city.trim(),
      if (state != null) 'state': state.trim(),
      if (country != null) 'country': country.trim(),
      if (postalCode != null) 'postal_code': postalCode.trim(),
    },
    parser: MobileUserProfile.fromResponse,
  );

  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
    required String confirmPassword,
  }) => _apiClient.post<void>(
    ApiEndpoints.passwordChange,
    data: {
      'old_password': oldPassword,
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    },
    parser: (_) {},
  );
}
