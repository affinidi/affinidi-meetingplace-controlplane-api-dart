import 'dart:convert';

import 'package:meeting_place_control_plane_api/src/core/entity/entity.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/exception/already_exists_exception.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/exception/conditional_update_failed_exception.dart';
import 'package:meeting_place_control_plane_api/src/core/storage/storage.dart';

/// Mirrors the Redis and DynamoDB adapters: `create` fails on an existing id
/// and `updateWithCondition` throws when the condition does not hold.
class InMemoryStorage implements Storage {
  final _data = <String, Map<String, Map<String, dynamic>>>{};

  /// Runs once, between a failed `create` and the next storage call.
  void Function()? onAlreadyExists;

  @override
  Future<Storage> connect() async => this;

  @override
  Future<T> create<T extends Entity>(T object) async {
    final rows = _data.putIfAbsent(object.getEntityName(), () => {});
    if (rows.containsKey(object.getId())) {
      final hook = onAlreadyExists;
      onAlreadyExists = null;
      hook?.call();
      throw AlreadyExists();
    }
    rows[object.getId()] = _roundTrip(object);
    return object;
  }

  @override
  Future<T> update<T extends Entity>(T object) async {
    _data.putIfAbsent(object.getEntityName(), () => {})[object.getId()] =
        _roundTrip(object);
    return object;
  }

  @override
  Future<T?> updateWithCondition<T extends Entity>(
    String entityName,
    String id,
    EntityFromJson<T> fromJson, {
    required T Function(T entity) updateFn,
    required bool Function(T entity) conditionFn,
  }) async {
    final row = _data[entityName]?[id];
    if (row == null) return null;
    final entity = fromJson(row);
    if (!conditionFn(entity)) throw ConditionalUpdateFailed();
    return update(updateFn(entity));
  }

  @override
  Future<T?> findOneById<T extends Entity>(
    String entityName,
    String id,
    EntityFromJson<T> fromJson,
  ) async {
    final row = _data[entityName]?[id];
    return row == null ? null : fromJson(row);
  }

  @override
  Future<void> delete(String entityName, String id) async =>
      _data[entityName]?.remove(id);

  /// Stores what the real adapters would read back: JSON, not live objects.
  static Map<String, dynamic> _roundTrip(Entity object) =>
      jsonDecode(jsonEncode(object.toJson())) as Map<String, dynamic>;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
