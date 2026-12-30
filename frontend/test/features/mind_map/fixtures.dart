import 'package:mindgraph/core/network/dio_client.dart';
import 'package:mindgraph/features/mind_map/infrastructure/graph_data_source.dart';
import 'package:mindgraph/features/mind_map/infrastructure/remote_graph_repository.dart';

Map<String, Object?> graphJson({
  bool pinned = false,
  double x = -100,
  double secondX = 100,
  bool includeRelation = true,
  double weight = -0.5,
}) => {
  'nodes': [
    {
      'id': 'a',
      'type': 'thought',
      'title': 'First',
      'content': 'Details',
      'importance': 0.5,
      'cluster_ids': ['c'],
      'position': {'x': x, 'y': 0},
      'pinned': pinned,
    },
    {
      'id': 'b',
      'type': 'thought',
      'title': 'Second',
      'content': '',
      'importance': 1,
      'cluster_ids': null,
      'position': {'x': secondX, 'y': 0},
      'pinned': true,
    },
    {
      'id': 'c',
      'type': 'cluster',
      'title': 'Group',
      'content': 'Description',
      'importance': 0,
      'cluster_ids': [],
      'position': {'x': 0, 'y': -100},
      'pinned': false,
    },
  ],
  'edges': [
    {
      'id': 'membership:c:a',
      'type': 'membership',
      'source_id': 'a',
      'target_id': 'c',
      'weight': 0.75,
    },
    if (includeRelation)
      {
        'id': 'r',
        'type': 'relation',
        'source_id': 'b',
        'target_id': 'a',
        'weight': weight,
      },
  ],
};

Map<String, Object?> relationJson({double similarity = -0.5}) => {
  'id': 'r',
  'user_id': 'user',
  'source_id': 'b',
  'target_id': 'a',
  'similarity': similarity,
  'created_at': '2026-01-01T00:00:00Z',
};

typedef Request = ({
  HttpMethod method,
  String path,
  Map<String, Object?>? body,
});

class GraphApi {
  final requests = <Request>[];
  Future<Object?> Function(Request request) respond = (request) async =>
      request.path == '/graph' ? graphJson() : relationJson();

  late final repository = RemoteGraphRepository(
    GraphDataSource((method, path, {body}) {
      final request = (method: method, path: path, body: body);
      requests.add(request);
      return respond(request);
    }),
  );
}
