import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../domain/cluster_changes.dart';

final class InsightsStrings {
  const InsightsStrings(this._russian);

  static const delegate = _InsightsDelegate();

  static InsightsStrings of(BuildContext context) =>
      Localizations.of<InsightsStrings>(context, InsightsStrings)!;

  final bool _russian;

  String _text(String english, String russian) => _russian ? russian : english;

  String get clusters => _text('Clusters', 'Кластеры');
  String get cluster => _text('Cluster', 'Кластер');
  String get thought => _text('Thought', 'Мысль');
  String get thoughtMissing => _text('Thought not found', 'Мысль не найдена');
  String get thoughtUnavailable =>
      _text('Thought unavailable', 'Мысль недоступна');
  String get members => _text('Thoughts in this cluster', 'Мысли в кластере');
  String get loading => _text('Loading…', 'Загрузка…');
  String get empty => _text('No clusters yet', 'Кластеров пока нет');
  String get noMembers =>
      _text('No thoughts in this cluster', 'В кластере нет мыслей');
  String get missing => _text('Cluster not found', 'Кластер не найден');
  String get unavailable =>
      _text('Clusters unavailable', 'Кластеры недоступны');
  String get membersUnavailable =>
      _text('Thoughts unavailable', 'Мысли недоступны');
  String get refresh => _text('Refresh', 'Обновить');
  String get retry => _text('Retry', 'Повторить');
  String get edit => _text('Edit cluster', 'Изменить кластер');
  String get title => _text('Title', 'Название');
  String get description => _text('Description', 'Описание');
  String get importance => _text('Importance', 'Важность');
  String get save => _text('Save', 'Сохранить');
  String get cancel => _text('Cancel', 'Отмена');
  String get delete => _text('Delete cluster', 'Удалить кластер');
  String get deleteMessage => _text(
    'Delete this cluster? Its thoughts will remain in your journal.',
    'Удалить этот кластер? Его мысли останутся в вашем журнале.',
  );
  String get remove => _text('Remove from cluster', 'Убрать из кластера');
  String get removeMessage => _text(
    'Remove this thought from the cluster? Removing the last thought deletes the cluster.',
    'Убрать эту мысль из кластера? Если она последняя, кластер будет удалён.',
  );
  String get rejected => _text(
    'The cluster change was rejected.',
    'Не удалось применить изменение кластера.',
  );
  String get writeUnavailable => _text(
    'Could not change the cluster. Refresh to check its current state.',
    'Не удалось изменить кластер. Обновите страницу, чтобы проверить его состояние.',
  );

  String invalid(ClusterChangeError error) => switch (error) {
    ClusterChangeError.empty => _text(
      'Change at least one field.',
      'Измените хотя бы одно поле.',
    ),
    ClusterChangeError.title => _text(
      'Enter a title of 1–${ClusterChanges.maxTitleLength} characters.',
      'Введите название длиной 1–${ClusterChanges.maxTitleLength} символов.',
    ),
    ClusterChangeError.description => _text(
      'Enter a description of 1–${ClusterChanges.maxDescriptionLength} characters.',
      'Введите описание длиной 1–${ClusterChanges.maxDescriptionLength} символов.',
    ),
    ClusterChangeError.importance => _text(
      'Enter a number from 0 to 1.',
      'Введите число от 0 до 1.',
    ),
  };
}

final class _InsightsDelegate extends LocalizationsDelegate<InsightsStrings> {
  const _InsightsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const {'en', 'ru'}.contains(locale.languageCode);

  @override
  Future<InsightsStrings> load(Locale locale) =>
      SynchronousFuture(InsightsStrings(locale.languageCode == 'ru'));

  @override
  bool shouldReload(_InsightsDelegate old) => false;
}
