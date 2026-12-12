import '../../common/netease_api_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'provider.g.dart';

@riverpod
Future<MvData> mvUrl(Ref ref, int id) async {
  return MvData(await NeteaseApiService().mvUrl(id));
}

class MvData {
  final String url;

  const MvData(this.url);
}
