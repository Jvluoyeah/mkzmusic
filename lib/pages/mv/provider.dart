import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../common/netease_api_service.dart';

final mvUrlProvider = FutureProvider.autoDispose.family<MvData, int>((
  ref,
  id,
) async {
  return MvData(await NeteaseApiService().mvUrl(id));
});

class MvData {
  final String url;

  const MvData(this.url);
}
