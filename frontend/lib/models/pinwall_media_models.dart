class PinwallMediaItem {
  final String attachmentId;
  final String contentType;
  final int byteSize;
  final DateTime createdAt;
  final String url;

  const PinwallMediaItem({
    required this.attachmentId,
    required this.contentType,
    required this.byteSize,
    required this.createdAt,
    required this.url,
  });

  factory PinwallMediaItem.fromJson(Map<String, dynamic> json) =>
      PinwallMediaItem(
        attachmentId: json['attachment_id'] as String,
        contentType:
            (json['content_type'] as String?) ?? 'application/octet-stream',
        byteSize: (json['byte_size'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(json['created_at'] as String),
        url: json['url'] as String,
      );

  Map<String, dynamic> toJson() => {
        'attachment_id': attachmentId,
        'content_type': contentType,
        'byte_size': byteSize,
        'created_at': createdAt.toIso8601String(),
        'url': url,
      };
}
