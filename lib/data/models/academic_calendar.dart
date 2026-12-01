class AcademicCalendarEntry {
  const AcademicCalendarEntry({required this.url, required this.title});

  static final _yearPattern = RegExp(r'(\d{4})\s*[-–—－至]\s*(\d{4})');

  final String url;
  final String title;

  int? get startYear {
    final match = _yearPattern.firstMatch(title);
    if (match == null) return null;
    final start = int.parse(match.group(1)!);
    final end = int.parse(match.group(2)!);
    return end == start + 1 ? start : null;
  }

  String get displayTitle {
    final year = startYear;
    return year == null ? title : '$year—${year + 1} 学年校历';
  }

  Map<String, Object> toJson() => {'url': url, 'title': title};

  factory AcademicCalendarEntry.fromJson(Map<String, dynamic> json) =>
      AcademicCalendarEntry(
        url: json['url'] as String,
        title: json['title'] as String,
      );
}

class AcademicCalendar {
  AcademicCalendar({
    required this.entry,
    required Iterable<String> imageUrls,
    this.pdfUrl,
  }) : imageUrls = List.unmodifiable(imageUrls);

  final AcademicCalendarEntry entry;
  final List<String> imageUrls;
  final String? pdfUrl;

  Map<String, Object?> toJson() => {
        'entry': entry.toJson(),
        'imageUrls': imageUrls,
        'pdfUrl': pdfUrl,
      };

  factory AcademicCalendar.fromJson(Map<String, dynamic> json) =>
      AcademicCalendar(
        entry: AcademicCalendarEntry.fromJson(
          json['entry'] as Map<String, dynamic>,
        ),
        imageUrls: (json['imageUrls'] as List).cast<String>(),
        pdfUrl: json['pdfUrl'] as String?,
      );
}
