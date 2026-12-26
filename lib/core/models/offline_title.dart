/// A personal rating is distinct from a service's catalog score.
/// Adaptations in different media can have different ratings.
class OfflineTitle {
  static const media = ['Game', 'Film', 'TV', 'Anime', 'Manga', 'Book'];
  final String title;
  final String medium;
  final List<String> tags;
  final int? rating;

  static String _clean(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  factory OfflineTitle({
    required String title,
    required String medium,
    required List<String> tags,
    int? rating,
  }) {
    title = _clean(title);
    if (title.isEmpty || title.length > 160) {
      throw const FormatException('Use a title of 1–160 characters.');
    }
    final kind = media.firstWhere(
      (kind) => kind.toLowerCase() == medium.trim().toLowerCase(),
      orElse: () => throw const FormatException(
        'Use Game, Film, TV, Anime, Manga or Book.',
      ),
    );
    final unique = tags.map((tag) => _clean(tag).toLowerCase()).toSet();
    if (unique.isEmpty ||
        unique.length > 16 ||
        unique.any(
          (tag) => tag.isEmpty || tag.length > 40 || tag.contains('|'),
        )) {
      throw const FormatException(
        'Enter 1–16 tags of up to 40 characters each, separated by |.',
      );
    }
    if (rating != null && (rating < 1 || rating > 5)) {
      throw const FormatException('Rate from 1 to 5 or leave unrated.');
    }
    return OfflineTitle._(title, kind, List.unmodifiable(unique), rating);
  }

  OfflineTitle._(this.title, this.medium, this.tags, this.rating);

  String get key => '$medium:${title.toLowerCase()}';

  factory OfflineTitle.fromJson(Map<String, dynamic> json) => OfflineTitle(
    title: json['title'] as String,
    medium: json['medium'] as String,
    tags: List<String>.from(json['tags'] as List),
    rating: json['rating'] as int?,
  );

  Map<String, Object?> toJson() => {
    'title': title,
    'medium': medium,
    'tags': tags,
    'rating': rating,
  };
}
