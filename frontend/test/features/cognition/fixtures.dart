import 'package:mindgraph/features/cognition/application/cognition_actions.dart';
import 'package:mindgraph/features/cognition/domain/thought.dart';
import 'package:mindgraph/features/cognition/infrastructure/remote_cognition_repository.dart';

const entry = EntrySource(
  id: 'e',
  text: 'a😀b',
  version: 4,
  processingStatus: EntryProcessingStatus.processed,
);
const sourceJson = {
  'id': 'e',
  'content': 'a😀b',
  'version': 4,
  'status': 'processed',
};

const thoughtJson = {
  'id': 't',
  'entry_id': 'e',
  'title': 'Title',
  'content': 'Content',
  'type': 'idea',
  'origin': 'ai',
  'review_status': 'pending',
  'importance': 1,
  'source_start': 1,
  'source_end': 2,
  'entry_version': 4,
  'created_at': '2026-01-02T03:04:05Z',
  'updated_at': '2026-01-02T04:05:06Z',
};

RemoteCognitionRepository repository(CognitionRequest request) =>
    RemoteCognitionRepository(CognitionDataSource(request));

Future<Thought> create(CognitionActions actions) => actions.create(
  entry: entry,
  source: SourceSpan.fromSelection(entry, 1, 3)!,
  title: '  Title  ',
  content: ' Content ',
  type: ThoughtType.idea,
);
