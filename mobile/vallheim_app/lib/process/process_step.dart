enum ProcessStepState { done, current, wait }

class ProcessStep {
  const ProcessStep({
    required this.key,
    required this.label,
    required this.state,
  });

  final String key;
  final String label;
  final ProcessStepState state;
}

class ProcessPlan {
  const ProcessPlan({required this.steps, this.currentKey});

  final List<ProcessStep> steps;
  final String? currentKey;

  ProcessStep? get current =>
      steps.cast<ProcessStep?>().firstWhere((s) => s!.state == ProcessStepState.current, orElse: () => null);
}

ProcessPlan buildPlan(List<(String, String)> defs, String? currentKey) {
  final keys = defs.map((d) => d.$1).toList();
  final currentIdx = currentKey == null
      ? keys.length
      : keys.indexOf(currentKey).clamp(0, keys.length);

  final steps = <ProcessStep>[];
  for (var i = 0; i < defs.length; i++) {
    final state = i < currentIdx
        ? ProcessStepState.done
        : i == currentIdx
            ? ProcessStepState.current
            : ProcessStepState.wait;
    steps.add(ProcessStep(key: defs[i].$1, label: defs[i].$2, state: state));
  }
  return ProcessPlan(steps: steps, currentKey: currentKey);
}

const issuePostedStates = {
  'done',
  'return_draft',
  'return_issued',
  'return_matched',
  'returned',
};

bool issueIsPosted(String? state) =>
    state != null && issuePostedStates.contains(state);

bool issueReturnDone(String? state) => state == 'returned';
