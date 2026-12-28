/// 提供商配置模型（歌词/封面通用）
class ProviderConfig {
  final String id;
  final String sourceId;
  final bool enabled;
  final int priority;
  final Map<String, dynamic>? config;

  ProviderConfig({
    required this.id,
    required this.sourceId,
    this.enabled = true,
    required this.priority,
    this.config,
  });
}
