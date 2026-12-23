import 'package:labwright_rsrc/labwright_rsrc.dart';

final Set<Future<void>> _loans = {};

/// Lends [doc] to the work [start] begins on another isolate with what [LwDocument.lend] gives. The
/// document stays owned here, and [retire] frees it only once every such work has finished.
Future<T> onLoan<T>(LwDocument doc, Future<T> Function(LwSentDocument) start) {
  final result = start(doc.lend());
  late final Future<void> loan;
  loan = result
      .then<void>((_) {}, onError: (_) {})
      .whenComplete(() => _loans.remove(loan));
  _loans.add(loan);
  return result;
}

/// Disposes [doc], which the caller owns, once no work begun through [onLoan] is still running.
Future<void> retire(LwDocument doc) async {
  while (_loans.isNotEmpty) {
    await Future.wait(_loans.toList());
  }
  doc.dispose();
}
