import 'dart:io';

enum LinuxPackage {
  deb,
  rpm,
  appImage;

  static final current = detect(File(Platform.resolvedExecutable).parent);

  static LinuxPackage detect(Directory bundle) {
    try {
      final marker = File('${bundle.path}/linux-package')
          .readAsStringSync()
          .trim();
      if (marker == 'rpm') return rpm;
      if (marker == 'appImage') return appImage;
    } on FileSystemException {
      // Older DEBs and local Flutter builds have no marker.
    }
    return deb;
  }
}

Future<bool> _isAppImage(File file) async {
  final input = await file.open();
  try {
    final header = await input.read(11);
    return header.length == 11 &&
        header[0] == 0x7f &&
        header[1] == 69 &&
        header[2] == 76 &&
        header[3] == 70 &&
        header[8] == 65 &&
        header[9] == 73 &&
        header[10] == 2;
  } finally {
    await input.close();
  }
}

// Stage on the same filesystem so a failed copy never truncates the running image.
Future<bool> replaceAppImage(
  File download,
  String path,
  Future<bool> Function(File) verify,
) async {
  final target = File(path);
  try {
    if (!target.isAbsolute ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        !await _isAppImage(target))
      return false;
    final temp = await target.parent.createTemp('.lunote-');
    try {
      final staged = await download.copy('${temp.path}/update');
      if (!await _isAppImage(staged) || !await verify(staged)) return false;
      if ((await Process.run('chmod', ['u+x', staged.path])).exitCode != 0)
        return false;
      await staged.rename(path);
      return true;
    } finally {
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        // A cleanup error cannot undo a successful rename.
      }
    }
  } on FileSystemException {
    return false;
  } on ProcessException {
    return false;
  }
}
