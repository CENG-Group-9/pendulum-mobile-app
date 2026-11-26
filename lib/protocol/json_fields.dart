/// Strict field readers: each returns null when the field is missing or has the wrong type.
double? readDouble(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! num) return null;
  final result = value.toDouble();
  return result.isFinite ? result : null;
}

int? readInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  return null;
}

String? readString(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is String ? value : null;
}

bool? readBool(Map<String, Object?> json, String key) {
  final value = json[key];
  return value is bool ? value : null;
}
