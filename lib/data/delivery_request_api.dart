import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'order_store.dart';
import 'seller_profile_store.dart';

class DeliveryRequestApi {
  DeliveryRequestApi({http.Client? client, String? supabaseUrl, String? anonKey})
      : _client = client ?? http.Client(),
        _supabaseUrl = (supabaseUrl ?? ApiConfig.supabaseUrl).trim().replaceFirst(RegExp(r'/+$'), ''),
        _anonKey = (anonKey ?? ApiConfig.supabaseAnonKey).trim();

  final http.Client _client;
  final String _supabaseUrl;
  final String _anonKey;

  Future<void> notifyOrderReady(Order order) async {
    if (_supabaseUrl.isEmpty || _anonKey.isEmpty) return;
    final SellerProfileStore profile = SellerProfileStore.instance;
    final payload = <String, dynamic>{
      'order_id': order.id,
      'seller_id': profile.userId.trim().isNotEmpty ? profile.userId.trim() : profile.registrationId.trim(),
      'seller_name': profile.name.trim(),
      'seller_phone': profile.mobile.trim(),
      'seller_address': profile.businessAddress.trim().isNotEmpty
          ? profile.businessAddress.trim()
          : profile.displayLocation.trim(),
      'pickup_type': order.pickupType.name,
      'order_payload': <String, dynamic>{
        'id': order.id,
        'quantity': order.items.fold<int>(0, (sum, item) => sum + item.quantity),
        'price': order.totalAmount,
        'pickupType': order.pickupType.name,
      },
      'status': 'pending',
    };

    try {
      final response = await _client
          .post(
            Uri.parse('$_supabaseUrl/rest/v1/delivery_order_requests?on_conflict=order_id'),
            headers: <String, String>{
              'apikey': _anonKey,
              'Authorization': 'Bearer $_anonKey',
              'Content-Type': 'application/json',
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('[DeliveryRequestApi] notify failed ${response.statusCode}: ${response.body}');
      } else {
        debugPrint('[DeliveryRequestApi] notified order ${order.id}');
      }
    } catch (e) {
      debugPrint('[DeliveryRequestApi] notify error: $e');
    }
  }
}
