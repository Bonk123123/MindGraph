import 'package:flutter/widgets.dart';

import '../../application/manage_graph.dart';

final class MindMapStrings {
  const MindMapStrings(this._russian);

  factory MindMapStrings.of(BuildContext context) =>
      MindMapStrings(Localizations.localeOf(context).languageCode == 'ru');

  final bool _russian;

  String _text(String en, String ru) => _russian ? ru : en;

  String get title => _text('Mind map', 'Карта мыслей');
  String get fit => _text('Fit graph', 'Показать всю карту');
  String get zoomIn => _text('Zoom in', 'Увеличить');
  String get zoomOut => _text('Zoom out', 'Уменьшить');
  String get loading => _text('Loading…', 'Загрузка…');
  String get refresh => _text('Refresh', 'Обновить');
  String get empty => _text('No nodes yet', 'Карта пока пуста');
  String get firstThought => _text(
    'Write your first thought below to start your map.',
    'Напишите первую мысль в поле ниже, чтобы начать карту.',
  );
  String get unavailable => _text('Graph unavailable', 'Карта недоступна');
  String get thought => _text('Thought', 'Мысль');
  String get cluster => _text('Cluster', 'Кластер');
  String get importance => _text('Importance', 'Важность');
  String get unpin => _text('Unpin', 'Открепить');
  String get relations => _text('Relations', 'Связи');
  String get listError =>
      _text('Cannot load relations', 'Не удалось загрузить связи');
  String get add => _text('Add relation', 'Добавить связь');
  String get edit => _text('Edit relation', 'Изменить связь');
  String get delete => _text('Delete relation', 'Удалить связь');
  String get target => _text('Other thought', 'Другая мысль');
  String get similarity => _text('Similarity', 'Сходство');
  String get invalidSimilarity =>
      _text('Enter a number from −1 to 1', 'Введите число от −1 до 1');
  String get cancel => _text('Cancel', 'Отмена');
  String get save => _text('Save', 'Сохранить');
  String get close => _text('Close', 'Закрыть');

  String failure(GraphFailure failure) => switch (failure) {
    GraphFailure.conflict => _text(
      'This relation already exists or the limit has been reached.',
      'Связь уже существует или достигнут лимит связей.',
    ),
    GraphFailure.invalid => _text('Invalid change', 'Некорректное изменение'),
    GraphFailure.missing => _text(
      'Item no longer exists',
      'Объект больше не существует',
    ),
    GraphFailure.unavailable => _text(
      'Could not confirm the change. Refresh to check.',
      'Не удалось подтвердить изменение. Обновите карту для проверки.',
    ),
  };
}
