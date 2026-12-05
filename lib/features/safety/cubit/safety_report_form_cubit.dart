import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/safety/data/evidence_rules.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';

class SafetyReportFormState extends Equatable {
  const SafetyReportFormState({
    this.category,
    this.description = '',
    this.evidence = const [],
    this.rejections = const [],
    this.submitting = false,
    this.showErrors = false,
    this.submitError,
    this.created,
  });

  final SafetyReportCategory? category;
  final String description;
  final List<EvidenceCandidate> evidence;

  /// Why the last picked files were not added.
  final List<String> rejections;
  final bool submitting;

  /// Validation messages show after the first submit attempt.
  final bool showErrors;
  final String? submitError;
  final CreatedSafetyReport? created;

  String? get categoryError =>
      showErrors && category == null ? 'Choose what this is about.' : null;

  String? get descriptionError =>
      showErrors ? ReportFormRules.validateDescription(description) : null;

  bool get isValid =>
      category != null &&
      ReportFormRules.validateDescription(description) == null;

  bool get canAddEvidence => evidence.length < EvidenceRules.maxFiles;

  SafetyReportFormState copyWith({
    SafetyReportCategory? category,
    String? description,
    List<EvidenceCandidate>? evidence,
    List<String>? rejections,
    bool? submitting,
    bool? showErrors,
    String? submitError,
    bool clearSubmitError = false,
    CreatedSafetyReport? created,
  }) =>
      SafetyReportFormState(
        category: category ?? this.category,
        description: description ?? this.description,
        evidence: evidence ?? this.evidence,
        rejections: rejections ?? this.rejections,
        submitting: submitting ?? this.submitting,
        showErrors: showErrors ?? this.showErrors,
        submitError: clearSubmitError ? null : submitError ?? this.submitError,
        created: created ?? this.created,
      );

  @override
  List<Object?> get props => [
        category,
        description,
        evidence,
        rejections,
        submitting,
        showErrors,
        submitError,
        created,
      ];
}

/// The safety report form. Reporter details are never shown to the reported
/// user; nothing here adds any.
class SafetyReportFormCubit extends Cubit<SafetyReportFormState> {
  SafetyReportFormCubit(
    this._repository, {
    this.appointmentId,
    this.reportedUserId,
    SafetyReportCategory? initialCategory,
  }) : super(SafetyReportFormState(category: initialCategory));

  final SafetyRepository _repository;
  final String? appointmentId;
  final String? reportedUserId;

  void selectCategory(SafetyReportCategory category) =>
      emit(state.copyWith(category: category));

  void setDescription(String text) => emit(state.copyWith(description: text));

  void addEvidence(List<EvidenceCandidate> picked) {
    final selection = mergeEvidence(state.evidence, picked);
    emit(
      state.copyWith(
        evidence: selection.accepted,
        rejections: selection.rejections,
      ),
    );
  }

  void removeEvidence(String path) => emit(
        state.copyWith(
          evidence: state.evidence.where((e) => e.path != path).toList(),
          rejections: const [],
        ),
      );

  SafetyReportDraft? get draft {
    final category = state.category;
    if (category == null) return null;
    return SafetyReportDraft(
      category: category,
      description: state.description.trim(),
      appointmentId: appointmentId,
      reportedUserId: reportedUserId,
      evidencePaths: state.evidence.map((e) => e.path).toList(),
    );
  }

  /// Validates and submits; true when the report was created.
  Future<bool> submit() async {
    if (state.submitting) return false;
    emit(state.copyWith(showErrors: true, clearSubmitError: true));
    final draft = this.draft;
    if (!state.isValid || draft == null) return false;
    emit(state.copyWith(submitting: true));
    final result = await _repository.submitReport(draft);
    if (isClosed) return false;
    return result.when(
      success: (created) {
        emit(state.copyWith(submitting: false, created: created));
        publishRefresh([const RefreshTopic.safety()]);
        return true;
      },
      failure: (error) {
        emit(
          state.copyWith(
            submitting: false,
            submitError: remoteErrorMessage(
              error,
              fallback: "We couldn't send your report. Please check your "
                  'connection and try again.',
            ),
          ),
        );
        return false;
      },
    );
  }
}
