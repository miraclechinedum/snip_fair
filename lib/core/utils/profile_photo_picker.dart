import 'package:flutter/services.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:image_picker/image_picker.dart';

/// Profile photos are shown as small avatars: a full-size camera photo
/// (often 5-15 MB) only makes the upload slow and can exceed the server's
/// upload limit, so the picker returns a downscaled JPEG instead.
const kProfilePhotoMaxDimension = 1600.0;
const kProfilePhotoQuality = 85;

/// Shown when the user has denied photo library access (iOS) or the picker
/// otherwise fails, instead of failing silently.
const kPhotoAccessDeniedMessage =
    'Snipfair needs access to your photos to change your picture. Allow '
    'photo access in your phone settings, then try again.';
const kPhotoPickFailedMessage =
    "We couldn't open your photos. Please try again.";

/// Picks one profile photo from the gallery; null when the user cancels or
/// the picker fails (the user is told why). [pick] and [notify] are for tests.
Future<String?> pickProfilePhoto({
  Future<XFile?> Function()? pick,
  Future<void> Function(String message)? notify,
}) async {
  final show = notify ??
      (String message) async {
        try {
          await Fluttertoast.showToast(msg: message);
        } catch (_) {}
      };
  try {
    final file = await (pick ??
        () => ImagePicker().pickImage(
              source: ImageSource.gallery,
              maxWidth: kProfilePhotoMaxDimension,
              maxHeight: kProfilePhotoMaxDimension,
              imageQuality: kProfilePhotoQuality,
            ))();
    return file?.path;
  } on PlatformException catch (e) {
    await show(
      e.code.contains('access_denied')
          ? kPhotoAccessDeniedMessage
          : kPhotoPickFailedMessage,
    );
    return null;
  }
}
