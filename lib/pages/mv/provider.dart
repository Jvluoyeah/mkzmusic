import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'provider.g.dart';

@riverpod
Future<MvData> mvUrl(Ref ref, int id) async {
  return const MvData('');
}

class MvData {
  final String url;

  const MvData(this.url);
}
