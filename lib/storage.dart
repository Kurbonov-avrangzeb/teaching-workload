import 'package:flutter/services.dart';

import 'workload.dart';

abstract interface class WorkloadStorage {
  Future<Workload> load();
  Future<void> save(Workload data);
}

class AndroidStorage implements WorkloadStorage {
  const AndroidStorage();
  static const _channel = MethodChannel('teaching_workload/storage');

  @override
  Future<Workload> load() async =>
      Workload.decode(await _channel.invokeMethod<String>('load'));

  @override
  Future<void> save(Workload data) =>
      _channel.invokeMethod('save', data.encode());
}
