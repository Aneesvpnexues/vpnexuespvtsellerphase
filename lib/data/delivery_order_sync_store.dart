import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The partner-side identity of one synced seller order.
///
/// Stored locally so a retry or a later screen can refer to the Delivery
/// Partner's UUID without ever putting the seller's text order id in a partner
/// path.
class DeliveryOrderLink {
  const DeliveryOrderLink({
    required this.sellerOrderId,
    required this.deliveryOrderId,
    required this.syncedAt,
    this.orderCode,
    this.status,
  });

  final String sellerOrderId;
  final String deliveryOrderId;
  final DateTime syncedAt;
  final String? orderCode;
  final String? status;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'seller_order_id': sellerOrderId,
    'delivery_order_id': deliveryOrderId,
    'synced_at': syncedAt.toUtc().toIso8601String(),
    if (orderCode != null && orderCode!.isNotEmpty) 'order_code': orderCode,
    if (status != null && status!.isNotEmpty) 'status': status,
  };

  factory DeliveryOrderLink.fromJson(
    String sellerOrderId,
    Map<String, dynamic> json,
  ) {
    final DateTime? syncedAt = DateTime.tryParse(
      (json['synced_at'] ?? '').toString(),
    );
    return DeliveryOrderLink(
      sellerOrderId: sellerOrderId,
      deliveryOrderId: (json['delivery_order_id'] ?? '').toString(),
      syncedAt: syncedAt?.toUtc() ?? DateTime.now().toUtc(),
      orderCode: (json['order_code'] ?? '').toString().isEmpty
          ? null
          : json['order_code'].toString(),
      status: (json['status'] ?? '').toString().isEmpty
          ? null
          : json['status'].toString(),
    );
  }
}

/// Persists the seller order → delivery order link and the last sync error.
///
/// Nothing sensitive is stored: no auth token, no customer phone/address. Only
/// the two order identifiers and the partner's status label are kept.
class DeliveryOrderSyncStore {
  DeliveryOrderSyncStore._() {
    _ready = _load();
  }

  static final DeliveryOrderSyncStore instance = DeliveryOrderSyncStore._();

  static const String _linksStorageKey = 'seller_delivery_order_links_v1';
  static const String _errorsStorageKey = 'seller_delivery_order_errors_v1';

  Map<String, DeliveryOrderLink> _links = <String, DeliveryOrderLink>{};
  Map<String, String> _errors = <String, String>{};
  late final Future<void> _ready;

  Future<void> get ready => _ready;

  Future<DeliveryOrderLink?> linkFor(String sellerOrderId) async {
    await _ready;
    return _links[sellerOrderId];
  }

  Future<String?> errorFor(String sellerOrderId) async {
    await _ready;
    return _errors[sellerOrderId];
  }

  Future<void> recordSuccess(
    String sellerOrderId, {
    required String deliveryOrderId,
    String? orderCode,
    String? status,
    DateTime? syncedAt,
  }) async {
    if (sellerOrderId.isEmpty || deliveryOrderId.isEmpty) return;
    await _ready;
    _links = <String, DeliveryOrderLink>{
      ..._links,
      sellerOrderId: DeliveryOrderLink(
        sellerOrderId: sellerOrderId,
        deliveryOrderId: deliveryOrderId,
        orderCode: orderCode,
        status: status,
        syncedAt: (syncedAt ?? DateTime.now()).toUtc(),
      ),
    };
    _errors = <String, String>{..._errors}..remove(sellerOrderId);
    await _persist();
  }

  Future<void> recordFailure(String sellerOrderId, String message) async {
    if (sellerOrderId.isEmpty) return;
    await _ready;
    _errors = <String, String>{
      ..._errors,
      sellerOrderId: message.trim(),
    };
    await _persist();
  }

  Future<void> clear(String sellerOrderId) async {
    if (sellerOrderId.isEmpty) return;
    await _ready;
    _links = <String, DeliveryOrderLink>{..._links}..remove(sellerOrderId);
    _errors = <String, String>{..._errors}..remove(sellerOrderId);
    await _persist();
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? rawLinks = prefs.getString(_linksStorageKey);
      if (rawLinks != null && rawLinks.isNotEmpty) {
        final Object? decoded = jsonDecode(rawLinks);
        if (decoded is Map) {
          _links = <String, DeliveryOrderLink>{
            for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
              if (entry.value is Map)
                entry.key.toString(): DeliveryOrderLink.fromJson(
                  entry.key.toString(),
                  Map<String, dynamic>.from(entry.value as Map),
                ),
          };
        }
      }
      final String? rawErrors = prefs.getString(_errorsStorageKey);
      if (rawErrors != null && rawErrors.isNotEmpty) {
        final Object? decoded = jsonDecode(rawErrors);
        if (decoded is Map) {
          _errors = <String, String>{
            for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
              entry.key.toString(): entry.value.toString(),
          };
        }
      }
    } catch (error) {
      debugPrint('[DeliveryOrderSyncStore] could not load saved state: $error');
    }
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _linksStorageKey,
        jsonEncode(
          _links.map(
            (String key, DeliveryOrderLink value) =>
                MapEntry<String, dynamic>(key, value.toJson()),
          ),
        ),
      );
      await prefs.setString(_errorsStorageKey, jsonEncode(_errors));
    } catch (error) {
      debugPrint('[DeliveryOrderSyncStore] could not save state: $error');
    }
  }
}
