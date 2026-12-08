import 'package:mikazsukis_playlist/common/netease_api_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UserLibraryData {
  final NeteaseUser? user;
  final List<PlaylistBrief> playlists;

  const UserLibraryData({
    required this.user,
    required this.playlists,
  });
}

final userLibraryProvider = FutureProvider<UserLibraryData>((ref) async {
  final api = NeteaseApiService();
  final user = await api.fetchUserAccount();
  if (user == null || user.userId == 0) {
    return const UserLibraryData(user: null, playlists: []);
  }
  final playlists = await api.userPlaylists(user.userId);
  return UserLibraryData(user: user, playlists: playlists);
});
