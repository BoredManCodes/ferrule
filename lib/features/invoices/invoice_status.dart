import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/providers.dart';
import '../../core/util.dart';

/// Sent to the client with money still owing, the way ITFlow counts it.
bool invoiceUnpaid(Map<String, dynamic> r) =>
    const {'sent', 'viewed', 'partial'}
        .contains(str(r['invoice_status'])?.toLowerCase()) &&
    toDate(r['invoice_archived_at']) == null;

bool invoiceOverdue(Map<String, dynamic> r) {
  final due = toDate(r['invoice_due']);
  return due != null &&
      invoiceUnpaid(r) &&
      due.isBefore(DateUtils.dateOnly(DateTime.now()));
}

/// Clients with an overdue invoice. Empty when the user can't see invoices.
final overdueClientIdsProvider =
    FutureProvider.autoDispose<Set<int>>((ref) async {
  await ref.watch(credentialsProvider.future);
  final client = requireClient(ref);
  const pageSize = 500;
  final ids = <int>{};
  for (var offset = 0; offset < 50000; offset += pageSize) {
    final resp = await client.get('invoices', 'read',
        query: {'limit': pageSize, 'offset': offset});
    if (!resp.success) break;
    for (final r in resp.rows.where(invoiceOverdue)) {
      final id = toInt(r['invoice_client_id']);
      if (id != null) ids.add(id);
    }
    if (resp.rows.length < pageSize) break;
  }
  return ids;
});
