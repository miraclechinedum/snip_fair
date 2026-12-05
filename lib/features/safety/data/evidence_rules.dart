import 'package:flutter/foundation.dart';

/// Client-side evidence limits for `POST /safety/reports`. They only spare the
/// user a failed upload; the server is the boundary and re-validates.
abstract final class EvidenceRules {
  static const maxFiles = 5;
  static const maxBytes = 10 * 1024 * 1024;
  static const allowedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'pdf'};

  static const summary = 'Up to 5 photos or PDFs, 10 MB each';

  static String extensionOf(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }
}

/// A file the user picked, with its size.
@immutable
class EvidenceCandidate {
  const EvidenceCandidate({required this.path, required this.sizeBytes});

  final String path;
  final int sizeBytes;

  String get name => path.split('/').last;
}

@immutable
class EvidenceSelection {
  const EvidenceSelection({required this.accepted, required this.rejections});

  /// Files kept, existing ones first, never more than [EvidenceRules.maxFiles].
  final List<EvidenceCandidate> accepted;

  /// One user-facing message per file that was not added.
  final List<String> rejections;
}

/// Adds [picked] to [existing], dropping duplicates, unsupported types,
/// files over the size limit and anything past the file limit.
EvidenceSelection mergeEvidence(
  List<EvidenceCandidate> existing,
  List<EvidenceCandidate> picked,
) {
  final accepted = [...existing];
  final rejections = <String>[];
  for (final file in picked) {
    if (accepted.any((e) => e.path == file.path)) continue;
    if (!EvidenceRules.allowedExtensions
        .contains(EvidenceRules.extensionOf(file.path))) {
      rejections.add(
        '${file.name}: only JPG, PNG, WEBP or PDF files can be attached.',
      );
      continue;
    }
    if (file.sizeBytes <= 0 || file.sizeBytes > EvidenceRules.maxBytes) {
      rejections.add(
        file.sizeBytes <= 0
            ? '${file.name}: the file is empty.'
            : '${file.name}: larger than 10 MB.',
      );
      continue;
    }
    if (accepted.length >= EvidenceRules.maxFiles) {
      rejections.add(
        '${file.name}: you can attach up to ${EvidenceRules.maxFiles} files.',
      );
      continue;
    }
    accepted.add(file);
  }
  return EvidenceSelection(accepted: accepted, rejections: rejections);
}

/// Report form validation.
abstract final class ReportFormRules {
  static const minDescription = 10;
  static const maxDescription = 5000;

  static String? validateDescription(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Please describe what happened.';
    if (text.length < minDescription) {
      return 'Please add a little more detail (at least $minDescription '
          'characters).';
    }
    if (text.length > maxDescription) {
      return 'Please keep it under $maxDescription characters.';
    }
    return null;
  }
}
