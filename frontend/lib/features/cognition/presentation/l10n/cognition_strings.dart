import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../core/errors/failure.dart';
import '../../application/cognition_actions.dart';
import '../../domain/thought.dart';

class CognitionStrings {
  const CognitionStrings._(this._ru);

  static const LocalizationsDelegate<CognitionStrings> delegate =
      _CognitionStringsDelegate();

  static CognitionStrings of(BuildContext context) =>
      Localizations.of<CognitionStrings>(context, CognitionStrings)!;

  final bool _ru;

  String get entryThoughts => _ru ? 'Мысли записи' : 'Entry thoughts';
  String get refreshThoughts => _ru ? 'Обновить мысли' : 'Refresh thoughts';
  String get searchThoughts => _ru ? 'Поиск по мыслям' : 'Search thoughts';
  String get addThought => _ru ? 'Добавить мысль' : 'Add thought';
  String get loadingThoughts => _ru ? 'Загрузка мыслей' : 'Loading thoughts';
  String get entryLoadFailed =>
      _ru ? 'Не удалось загрузить мысли записи' : 'Could not load entry thoughts';
  String get retry => _ru ? 'Повторить' : 'Retry';
  String get noEntryThoughts =>
      _ru ? 'В этой записи пока нет мыслей' : 'No thoughts for this entry';
  String get addManually =>
      _ru ? 'Можно добавить мысль вручную.' : 'You can add a thought manually.';
  String get refreshStatus => _ru
      ? 'Обновите список, чтобы проверить статус.'
      : 'Refresh to check the status.';
  String get extractedThoughts =>
      _ru ? 'Извлечённые мысли' : 'Extracted thoughts';
  String get manualThoughts =>
      _ru ? 'Мысли, добавленные вручную' : 'Manual thoughts';
  String get noExtractedThoughts =>
      _ru ? 'Нет извлечённых мыслей' : 'No extracted thoughts';
  String get noManualThoughts =>
      _ru ? 'Нет мыслей, добавленных вручную' : 'No manual thoughts';
  String get review => _ru ? 'Проверить' : 'Review';
  String get edit => _ru ? 'Редактировать' : 'Edit';
  String get delete => _ru ? 'Удалить' : 'Delete';
  String get deleteThought => _ru ? 'Удалить мысль?' : 'Delete thought?';
  String get deleteWarning => _ru
      ? 'Мысль будет удалена без возможности восстановления.'
      : 'This thought will be permanently deleted.';
  String get cancel => _ru ? 'Отмена' : 'Cancel';
  String get close => _ru ? 'Закрыть' : 'Close';

  String? extractionStatus(EntryProcessingStatus status) => switch (status) {
    EntryProcessingStatus.pending =>
      _ru ? 'Извлечение мыслей в очереди' : 'Thought extraction is queued',
    EntryProcessingStatus.processing =>
      _ru ? 'Идёт извлечение мыслей' : 'Thought extraction is in progress',
    EntryProcessingStatus.failed =>
      _ru ? 'Не удалось извлечь мысли' : 'Thought extraction failed',
    EntryProcessingStatus.outdated => _ru
        ? 'Результаты извлечения мыслей устарели'
        : 'Thought extraction is outdated',
    EntryProcessingStatus.processed => null,
  };

  String typeLabel(ThoughtType type) => switch (type) {
    ThoughtType.observation => _ru ? 'Наблюдение' : 'Observation',
    ThoughtType.belief => _ru ? 'Убеждение' : 'Belief',
    ThoughtType.question => _ru ? 'Вопрос' : 'Question',
    ThoughtType.hypothesis => _ru ? 'Гипотеза' : 'Hypothesis',
    ThoughtType.emotion => _ru ? 'Эмоция' : 'Emotion',
    ThoughtType.idea => _ru ? 'Идея' : 'Idea',
    ThoughtType.intention => _ru ? 'Намерение' : 'Intention',
  };

  String reviewLabel(ReviewStatus status) => switch (status) {
    ReviewStatus.pending => _ru ? 'Ожидает проверки' : 'Pending',
    ReviewStatus.accepted => _ru ? 'Принято' : 'Accepted',
    ReviewStatus.rejected => _ru ? 'Отклонено' : 'Rejected',
  };

  String thoughtMetadata(Thought thought) =>
      '${typeLabel(thought.type)} · ${reviewLabel(thought.reviewStatus)}';

  String get editThought => _ru ? 'Редактировать мысль' : 'Edit thought';
  String get selectPassage => _ru
      ? 'Выделите фрагмент, на котором основана эта мысль.'
      : 'Select the passage that supports this thought.';
  String get missingSelection =>
      _ru ? 'Выделите текст записи.' : 'Select text from the entry.';
  String selectedPassage(String passage) =>
      _ru ? 'Выбранный фрагмент: $passage' : 'Selected passage: $passage';
  String get clearPassage =>
      _ru ? 'Сбросить выбор фрагмента' : 'Clear selected passage';
  String get title => _ru ? 'Заголовок' : 'Title';
  String get invalidTitle => _ru
      ? 'Введите заголовок длиной от 1 до 200 символов.'
      : 'Enter a title of 1–200 characters.';
  String get content => _ru ? 'Содержание' : 'Content';
  String get invalidContent => _ru
      ? 'Введите текст длиной от 1 до 20 000 символов.'
      : 'Enter content of 1–20,000 characters.';
  String get type => _ru ? 'Тип' : 'Type';
  String get importance => _ru ? 'Важность (0–1)' : 'Importance (0–1)';
  String get invalidImportance =>
      _ru ? 'Введите число от 0 до 1.' : 'Enter a number from 0 to 1.';
  String get save => _ru ? 'Сохранить' : 'Save';
  String get saving => _ru ? 'Сохранение…' : 'Saving…';

  String get thoughtSearch => _ru ? 'Поиск мыслей' : 'Thought search';
  String get search => _ru ? 'Найти' : 'Search';
  String get hybrid => _ru ? 'Гибридный' : 'Hybrid';
  String get textSearch => _ru ? 'По тексту' : 'Text';
  String get searchPrompt => _ru
      ? 'Введите запрос для поиска мыслей'
      : 'Enter a query to search thoughts';
  String get searching => _ru ? 'Поиск мыслей' : 'Searching thoughts';
  String get searchFailed => _ru ? 'Не удалось выполнить поиск' : 'Search failed';
  String get hybridUnavailable => _ru
      ? 'Гибридный поиск недоступен. Попробуйте поиск по тексту.'
      : 'Hybrid search is unavailable. Try text search.';
  String get noMatches => _ru ? 'Мысли не найдены' : 'No matching thoughts';

  String get openEntryThoughts =>
      _ru ? 'Открыть мысли записи' : 'Open entry thoughts';
  String get entryId => _ru ? 'Идентификатор записи' : 'Entry ID';
  String get missingEntryId =>
      _ru ? 'Введите идентификатор записи.' : 'Enter an entry ID.';
  String get open => _ru ? 'Открыть' : 'Open';
  String get restoringSession =>
      _ru ? 'Восстановление сеанса' : 'Restoring session';
  String get signIn => _ru ? 'Войти' : 'Sign in';
  String get email => _ru ? 'Электронная почта' : 'Email';
  String get password => _ru ? 'Пароль' : 'Password';
  String get invalidEmail =>
      _ru ? 'Введите корректный адрес почты.' : 'Enter a valid email address.';
  String get invalidPassword =>
      _ru ? 'Введите корректный пароль.' : 'Enter a valid password.';
  String get invalidCredentials =>
      _ru ? 'Неверный адрес почты или пароль.' : 'Email or password is incorrect.';
  String get signInFailed => _ru
      ? 'Не удалось войти. Попробуйте ещё раз.'
      : 'Could not sign in. Try again.';

  String error(Object error) => switch (error) {
    CognitionFailure.sourceChanged => _ru
        ? 'Запись изменилась. Обновите её и выделите фрагмент заново.'
        : 'The entry changed. Refresh the entry and select the source again.',
    CognitionFailure.savedAgainstNewVersion => _ru
        ? 'Пока мысль сохранялась, запись изменилась. Подсветка фрагмента скрыта.'
        : 'The thought was saved while the entry changed. Its source highlight was hidden.',
    CognitionFailure.savedWithUnverifiedSource => _ru
        ? 'Мысль сохранена, но подтвердить исходный фрагмент не удалось.'
        : 'The thought was saved, but its source passage could not be verified.',
    Failure.invalidRequest => _ru
        ? 'Проверьте введённые данные и попробуйте ещё раз.'
        : 'Check the values and try again.',
    Failure.notFound => _ru
        ? 'Эта запись или мысль больше недоступна.'
        : 'This entry or thought is no longer available.',
    Failure.unauthorized =>
      _ru ? 'Войдите снова и повторите попытку.' : 'Sign in again and retry.',
    Failure.forbidden => _ru
        ? 'У вас нет доступа к этой записи или мысли.'
        : 'You do not have permission to access this item.',
    Failure.offline => _ru
        ? 'Проверьте подключение и попробуйте ещё раз.'
        : 'Check your connection and try again.',
    Failure.conflict => _ru
        ? 'Выполняется другая операция. Повторите попытку чуть позже.'
        : 'Another operation is in progress. Try again shortly.',
    _ => _ru
        ? 'Что-то пошло не так. Попробуйте ещё раз.'
        : 'Something went wrong. Try again.',
  };
}

class _CognitionStringsDelegate extends LocalizationsDelegate<CognitionStrings> {
  const _CognitionStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ru';

  @override
  Future<CognitionStrings> load(Locale locale) =>
      SynchronousFuture(CognitionStrings._(locale.languageCode == 'ru'));

  @override
  bool shouldReload(_CognitionStringsDelegate old) => false;
}
