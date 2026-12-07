import 'package:equatable/equatable.dart';

/// A standalone note that is not attached to a PDF or Word document.
class NotebookEntry extends Equatable {
  const NotebookEntry({
    required this.id,
    required this.title,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  List<Object?> get props => [id, title, content, createdAt, updatedAt];
}
