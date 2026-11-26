import 'dart:convert';

import 'json_fields.dart';

/// ESP32 answer to one command, carrying the same `id`.
class Ack {
  const Ack({required this.id, required this.accepted, this.reason});

  final int id;
  final bool accepted;
  final String? reason;

  static Ack? tryDecode(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) return null;
      return fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  static Ack? fromJson(Map<String, Object?> json) {
    if (json['type'] != 'ack') return null;
    final id = readInt(json, 'id');
    final accepted = readBool(json, 'accepted');
    if (id == null || accepted == null) return null;
    final reason = json['reason'];
    if (reason != null && reason is! String) return null;
    return Ack(id: id, accepted: accepted, reason: reason as String?);
  }

  Map<String, Object?> toJson() => {
    'type': 'ack',
    'id': id,
    'accepted': accepted,
    'reason': reason,
  };

  String encode() => jsonEncode(toJson());
}
