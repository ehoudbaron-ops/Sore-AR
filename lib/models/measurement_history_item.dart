/// Session de mesure enregistrée localement dans l'historique.
class MeasurementHistoryItem {
  const MeasurementHistoryItem({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.segmentMeters,
    this.imagePath,
  });

  factory MeasurementHistoryItem.fromJson(Map<String, Object?> json) {
    final rawSegments = json['segmentMeters'] as List<Object?>? ?? const [];
    return MeasurementHistoryItem(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      segmentMeters: rawSegments
          .whereType<num>()
          .map((value) => value.toDouble())
          .toList(growable: false),
      imagePath: json['imagePath'] as String?,
    );
  }

  final String id;
  final String title;
  final DateTime createdAt;
  final List<double> segmentMeters;
  final String? imagePath;

  double get totalMeters =>
      segmentMeters.fold<double>(0.0, (sum, value) => sum + value);

  MeasurementHistoryItem copyWith({
    String? title,
    String? imagePath,
  }) {
    return MeasurementHistoryItem(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      segmentMeters: segmentMeters,
      imagePath: imagePath ?? this.imagePath,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'segmentMeters': segmentMeters,
        'imagePath': imagePath,
      };
}
