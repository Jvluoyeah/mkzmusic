import 'package:flutter/material.dart';

import '../mode/lyric_line.dart';

class BujuanLyricWidget extends StatelessWidget {
  final List<LyricLine> lyrics;

  const BujuanLyricWidget({
    super.key,
    required this.lyrics,
  });

  @override
  Widget build(BuildContext context) {
    if (lyrics.isEmpty) {
      return const SizedBox.shrink();
    }
    return ListView.builder(
      itemCount: lyrics.length,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            lyrics[index].text,
            textAlign: TextAlign.center,
          ),
        );
      },
    );
  }
}
