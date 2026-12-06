import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/services/student_identity_service.dart';
import '../../shared/layout/adaptive_layout.dart';

class StudentIdentityPage extends StatefulWidget {
  const StudentIdentityPage({super.key, required this.service});

  final StudentIdentityService service;

  @override
  State<StudentIdentityPage> createState() => _StudentIdentityPageState();
}

class _StudentIdentityPageState extends State<StudentIdentityPage> {
  late Future<StudentIdentitySession?> _session = _load();
  bool _busy = false;
  String? _message;

  Future<StudentIdentitySession?> _load() async {
    try {
      return await widget.service.checkCurrentSession();
    } on Object {
      return widget.service.loadLocalSession();
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _session = _load();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = usesExpandedLayout(context)
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;
    return Scaffold(
      appBar: AppBar(title: const Text('认证状态')),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: FutureBuilder<StudentIdentitySession?>(
          future: _session,
          builder: (context, snapshot) {
            if (!snapshot.hasData &&
                snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final session = snapshot.data;
            return ListView(
              padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
              children: [
                Text(session == null
                    ? '未认证'
                    : '已认证 · ${session.maskedStudentId}'),
                if (session == null) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _verify,
                    child: const Text('尝试认证'),
                  ),
                ],
                if (session != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _busy ? null : _signOut,
                    child: const Text('撤销当前设备的认证'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _revokeAll,
                    child: const Text('撤销全部设备的认证'),
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(_message!),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!await widget.service.hasConsent()) {
        if (!mounted || !await _confirmIdentityConsent()) return;
        await widget.service.grantConsent();
      }
      await widget.service.bindCurrentStudent(manual: true);
      if (mounted) setState(() => _message = '身份已认证');
      _refresh();
    } on Object catch (error) {
      StudentIdentitySession? confirmed;
      try {
        confirmed = await widget.service.checkCurrentSession();
      } on Object {
        // The original failure remains the result when the follow-up check
        // cannot establish a valid session.
      }
      if (mounted) {
        setState(() {
          _message = confirmed != null
              ? '身份已认证'
              : error is StudentIdentityException
                  ? error.message
                  : '暂时无法完成身份认证，请稍后重试';
        });
        if (confirmed != null) _refresh();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmIdentityConsent() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('身份认证'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'ShuYo 服务器会临时使用你当前的校园登录状态向学校核实学号。认证后可使用课评、课表分享和问题反馈等功能。',
              ),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://shuyo.work/doc/privacy.html'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('隐私政策'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('暂不'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确定'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _signOut() async {
    setState(() => _busy = true);
    try {
      await widget.service.signOut();
      if (mounted) setState(() => _message = '当前设备的认证已撤销');
      _refresh();
    } on Object {
      if (mounted) setState(() => _message = '撤销失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeAll() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('撤销全部设备的认证'),
            content: const Text('所有设备的认证都会失效。之后需要手动重新认证，才能使用相关功能。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('确认撤销'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.revokeAllDevices();
      if (mounted) setState(() => _message = '全部设备的认证已撤销');
      _refresh();
    } on StudentIdentityException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on Object {
      if (mounted) setState(() => _message = '操作失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
