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
    // ELF magic followed by the Type 2 AppImage signature at offset 8.
    return header.length == 11 &&
        String.fromCharCodes(header, 0, 4) == '\x7fELF' &&
        String.fromCharCodes(header, 8) == 'AI\x02';
  } finally {
    await input.close();
  }
}

Future<bool> updateRunningAppImage(
  File download,
  Future<bool> Function(File) verify,
) async {
  final original = Platform.environment['APPIMAGE'];
  final appDir = Platform.environment['APPDIR'];
  if (original == null ||
      appDir == null ||
      appDir.isEmpty ||
      !Platform.resolvedExecutable.startsWith('$appDir/')) {
    return false;
  }
  if (!await replaceAppImage(download, original, verify)) return false;
  try {
    await download.delete();
    await download.parent.delete();
  } on FileSystemException {
    // The update is already installed.
  }
  return true;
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
        !await _isAppImage(target)) {
      return false;
    }
    final temp = await target.parent.createTemp('.lunote-');
    try {
      final staged = await download.copy('${temp.path}/update');
      if (!await _isAppImage(staged) || !await verify(staged)) return false;
      if ((await Process.run('chmod', ['u+x', staged.path])).exitCode != 0) {
        return false;
      }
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
