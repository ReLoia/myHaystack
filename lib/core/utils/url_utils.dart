class UrlUtils {
  const UrlUtils._();

  static bool hasProtocol(String input) {
    final lower = input.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static String normalizeServerUrl(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || hasProtocol(trimmed)) return trimmed;
    return 'https://$trimmed';
  }
}
