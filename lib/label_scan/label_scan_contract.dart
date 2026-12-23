/// 웹의 `src/types/LabelScanBridge.ts`와 같은 계약이다.
typedef LabelScanResult = Map<String, Object>;

enum LabelScanSource { camera, album }

class LabelScanRequest {
  const LabelScanRequest({
    required this.remaining,
    required this.resetsAt,
    required this.source,
  });

  final int remaining;
  final DateTime resetsAt;
  final LabelScanSource source;

  static LabelScanRequest? parse(List<dynamic> arguments) {
    final request = arguments.isEmpty ? null : arguments.first;
    if (request is! Map) return null;

    final remaining = request['remaining'];
    final resetsAt = request['resetsAt'];
    final source = LabelScanSource.values.asNameMap()[request['source']];
    // JavaScript 숫자는 플랫폼에 따라 int나 double로 넘어온다.
    if (remaining is! num || remaining < 1 || remaining % 1 != 0) return null;
    if (resetsAt is! String || source == null) return null;
    final resetTime = DateTime.tryParse(resetsAt);
    if (resetTime == null) return null;

    return LabelScanRequest(
      remaining: remaining.toInt(),
      resetsAt: resetTime,
      source: source,
    );
  }
}

const LabelScanResult labelScanCancelled = {'status': 'cancelled'};

LabelScanResult labelScanError(String code) =>
    {'status': 'error', 'code': code};

LabelScanResult labelScanSuccess({
  required String mimeType,
  required String base64,
}) =>
    {'status': 'success', 'mimeType': mimeType, 'base64': base64};
