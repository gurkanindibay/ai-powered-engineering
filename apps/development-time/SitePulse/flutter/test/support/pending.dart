import 'package:flutter_test/flutter_test.dart';

/// Strict expected failure for a tracked product bug: [check] is what the fixed
/// app must satisfy. While it fails the test stays green and names [issue]; once
/// it passes the test fails, so the marker cannot outlive the fix. A `skip`
/// would hide the check instead.
void pending(String issue, void Function() check) {
  try {
    check();
  } on TestFailure {
    printOnFailure('PENDING $issue');
    return;
  }
  fail('$issue no longer reproduces: turn this pending check into a plain assertion');
}
