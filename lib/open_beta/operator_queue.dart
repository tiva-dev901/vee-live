import 'package:material_ui/material_ui.dart';

/// Private operator screen. Authorization is always server-side; the app uses
/// opaque case IDs and never includes contact details or audit access for peers.
class OpenBetaOperatorQueue extends StatefulWidget {
  const OpenBetaOperatorQueue({
    super.key,
    required this.load,
    required this.mark,
    this.erase,
    this.removeFromRoom,
  });
  final Future<Object?> Function() load;
  final Future<bool> Function(String) mark;
  final Future<bool> Function(String)? erase, removeFromRoom;
  @override
  State<OpenBetaOperatorQueue> createState() => _OpenBetaOperatorQueueState();
}

class _OpenBetaOperatorQueueState extends State<OpenBetaOperatorQueue> {
  static final _id = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  static const _categories = {
    'spam': 'إزعاج',
    'harassment': 'مضايقة',
    'explicit-content': 'محتوى غير لائق',
    'safety': 'أمان',
    'other': 'أخرى',
  };
  List<Map>? reports, removals;
  bool loading = false;
  String? problem;
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    if (loading) return;
    setState(() {
      loading = true;
      problem = null;
    });
    try {
      final x = await widget.load();
      if (x is! Map ||
          x['report_queue'] is! List ||
          x['removal_queue'] is! List) {
        throw StateError('Queue denied');
      }
      List<Map> decode(List source, bool report) => source
          .take(25)
          .whereType<Map>()
          .where(
            (r) =>
                r['case_id'] is String &&
                _id.hasMatch(r['case_id'] as String) &&
                (!report || _categories.containsKey(r['category'])),
          )
          .toList();
      if (mounted) {
        setState(() {
          reports = decode(x['report_queue'] as List, true);
          removals = decode(x['removal_queue'] as List, false);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          reports = removals = null;
          problem = 'قائمة المراجعة مش متاحة دلوقتي.';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _review(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تمت مراجعة البلاغ؟'),
        content: const Text(
          'ده بيسجل إنك راجعت البلاغ. مش هيحظر أي حساب تلقائيًا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('سجّل المراجعة'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    var saved = false;
    try {
      saved = await widget.mark(id);
    } catch (_) {}
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('المراجعة ما اتسجلتش.')));
    }
    await _read();
  }

  Future<void> _confirmCase(String id, {required bool deleting}) async {
    final apply = deleting ? widget.erase : widget.removeFromRoom;
    if (apply == null || loading) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          deleting ? 'تأكيد حذف حساب Vee' : 'إزالة المشارك من الغرفة؟',
        ),
        content: Text(
          deleting
              ? 'ده هيمسح الحساب المطلوب حذفه من نظام Vee النشط. الإجراء مش قابل للتراجع، ومش بيمسح حساب Google.'
              : 'ده هيمنع المشارك المُبلّغ عنه من الرجوع للغرفة دي. مش هيحذف حسابه.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(deleting ? 'احذف الحساب' : 'امنعه من الغرفة'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted || loading) return;
    setState(() => loading = true);
    bool ok = false;
    try {
      ok = await apply(id);
    } catch (_) {}
    if (!mounted) return;
    setState(() => loading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !ok
              ? 'ما قدرناش نأكد اكتمال الإجراء.'
              : deleting
              ? 'اتأكد حذف حساب Vee من النظام النشط.'
              : 'اتسجل منع الرجوع للغرفة.',
        ),
      ),
    );
    await _read();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('مراجعة أمان Vee'),
      actions: [
        IconButton(
          tooltip: 'تحديث',
          onPressed: loading ? null : _read,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (problem != null) Text(problem!),
          if (reports != null) ...[
            const ListTile(title: Text('بلاغات الغرف')),
            if (reports!.isEmpty)
              const ListTile(title: Text('مفيش بلاغات في الانتظار.')),
            for (final r in reports!)
              ListTile(
                title: Text(_categories[r['category']]!),
                subtitle: Text('بلاغ ${r['case_id']}'),
                onTap: loading ? null : () => _review(r['case_id'] as String),
                trailing: widget.removeFromRoom == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.person_off_outlined),
                        tooltip: 'منع الرجوع للغرفة',
                        onPressed: loading
                            ? null
                            : () => _confirmCase(
                                r['case_id'] as String,
                                deleting: false,
                              ),
                      ),
              ),
          ],
          if (removals != null) ...[
            const ListTile(
              title: Text('طلبات حذف الحساب'),
              subtitle: Text(
                'طلبات في الانتظار. ظهور الطلب هنا مش معناه إن الحذف اكتمل.',
              ),
            ),
            for (final r in removals!)
              ListTile(
                title: Text('طلب ${r['case_id']}'),
                trailing: widget.erase == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.delete_forever_outlined),
                        tooltip: 'حذف الحساب المطلوب',
                        onPressed: loading
                            ? null
                            : () => _confirmCase(
                                r['case_id'] as String,
                                deleting: true,
                              ),
                      ),
              ),
          ],
        ],
      ),
    ),
  );
}
