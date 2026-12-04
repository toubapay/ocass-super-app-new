import 'package:get/get.dart';
import 'package:sixam_mart/api/api_client.dart';

/// Noor points (fidelity and referral programme) from the backend:
/// GET customer/noor-points, GET customer/noor-points/history,
/// POST customer/noor-points/redeem.
class NoorPointsApi {
  static const String _summary = '/api/v1/customer/noor-points';
  static const String _history = '/api/v1/customer/noor-points/history';
  static const String _redeem = '/api/v1/customer/noor-points/redeem';

  /// Cached so the home card shows the last figures at once.
  static Map<String, dynamic>? last;

  static Future<Map<String, dynamic>?> summary() async {
    final Response r = await Get.find<ApiClient>().getData(_summary, handleError: false);
    if (r.statusCode == 200 && r.body is Map) {
      last = Map<String, dynamic>.from(r.body);
      return last;
    }
    return null;
  }

  static Future<Map<String, dynamic>?> history() async {
    final Response r = await Get.find<ApiClient>().getData(_history, handleError: false);
    return r.statusCode == 200 && r.body is Map ? Map<String, dynamic>.from(r.body) : null;
  }

  /// Returns the server's message; throws the error text when refused.
  static Future<String> redeem(String type, int points, String? phone) async {
    final Response r = await Get.find<ApiClient>().postData(_redeem, {
      'type': type,
      'points': points,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
    }, handleError: false);
    if (r.statusCode == 200 && r.body is Map) {
      return (r.body['message'] ?? 'OK').toString();
    }
    final errors = r.body is Map ? r.body['errors'] : null;
    throw (errors is List && errors.isNotEmpty ? errors.first['message'] : null) ?? 'Échange impossible pour le moment.';
  }
}

/// 1940 -> "1 940"
String groupPoints(num? n) {
  final s = (n ?? 0).round().toString();
  return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
}
