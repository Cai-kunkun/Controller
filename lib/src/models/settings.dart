/// 模型思考等级，映射到 OpenAI 兼容接口的 `reasoning_effort` 字段。
///
/// `auto` 表示不发送该字段，由服务端与模型使用默认行为。
enum ReasoningEffort {
  auto('自动', null),
  low('低', 'low'),
  medium('中', 'medium'),
  high('高', 'high');

  const ReasoningEffort(this.label, this.apiValue);

  final String label;
  final String? apiValue;

  static ReasoningEffort fromStorage(String? value) {
    for (final ReasoningEffort effort in values) {
      if (effort.name == value) return effort;
    }
    return ReasoningEffort.auto;
  }
}

/// 用户配置：连接信息、模型名称、思考等级与上下文长度。
class Settings {
  const Settings({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.reasoningEffort = ReasoningEffort.auto,
    this.contextLength = defaultContextLength,
  });

  /// 默认上下文 token 数量。
  static const int defaultContextLength = 32768;

  static const Settings defaults = Settings(
    baseUrl: 'https://api.openai.com/v1',
    apiKey: '',
    model: 'gpt-4o-mini',
    reasoningEffort: ReasoningEffort.auto,
    contextLength: defaultContextLength,
  );

  final String baseUrl;
  final String apiKey;
  final String model;
  final ReasoningEffort reasoningEffort;

  /// 用户自行填写的上下文 token 长度，必须为正整数。
  final int contextLength;

  Settings copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    ReasoningEffort? reasoningEffort,
    int? contextLength,
  }) {
    return Settings(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
      contextLength: contextLength ?? this.contextLength,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is Settings &&
        other.baseUrl == baseUrl &&
        other.apiKey == apiKey &&
        other.model == model &&
        other.reasoningEffort == reasoningEffort &&
        other.contextLength == contextLength;
  }

  @override
  int get hashCode =>
      Object.hash(baseUrl, apiKey, model, reasoningEffort, contextLength);
}
