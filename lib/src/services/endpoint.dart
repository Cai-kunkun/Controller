/// 把用户填写的 Base URL 规整为 chat/completions 的完整端点。
///
/// 用户填到 /v1 这一级时会自动追加 /chat/completions；
/// 已经填了完整地址或大小写不同的 /CHAT/COMPLETIONS 结尾时保持原样。
String buildEndpoint(String baseUrl) {
  var base = baseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  const String suffix = '/chat/completions';
  if (base.toLowerCase().endsWith(suffix)) return base;
  return '$base$suffix';
}

/// 校验 Base URL 是否为 http 或 https 地址。
bool isValidBaseUrl(String baseUrl) {
  final Uri? uri = Uri.tryParse(baseUrl.trim());
  if (uri == null) return false;
  return (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
}
