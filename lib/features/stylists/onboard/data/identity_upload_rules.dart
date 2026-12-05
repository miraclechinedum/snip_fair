import 'dart:io';

/// What the backend accepts for the stylist ID document and ID photo
/// (`PATCH /stylist/identity`): jpg, jpeg, png or pdf, at most 10 MB.
abstract final class IdentityUploadRules {
  static const allowedExtensions = {'jpg', 'jpeg', 'png', 'pdf'};
  static const maxBytes = 10 * 1024 * 1024;

  static const wrongTypeMessage =
      'Please choose a JPG, PNG or PDF file for your ID.';
  static const tooLargeMessage =
      'That file is larger than 10 MB. Please choose a smaller one.';
}

/// Why [path] (of [sizeBytes]) cannot be uploaded as an ID file, or null
/// when it can.
String? validateIdentityUpload({
  required String path,
  required int sizeBytes,
}) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (!IdentityUploadRules.allowedExtensions.contains(extension)) {
    return IdentityUploadRules.wrongTypeMessage;
  }
  if (sizeBytes <= 0 || sizeBytes > IdentityUploadRules.maxBytes) {
    return sizeBytes <= 0
        ? IdentityUploadRules.wrongTypeMessage
        : IdentityUploadRules.tooLargeMessage;
  }
  return null;
}

/// [validateIdentityUpload] for a file on disk.
Future<String?> validateIdentityFile(String path) async {
  try {
    final size = await File(path).length();
    return validateIdentityUpload(path: path, sizeBytes: size);
  } on FileSystemException {
    return IdentityUploadRules.wrongTypeMessage;
  }
}
