import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/persian_number.dart';
import '../../core/widgets/app_snack.dart';
import '../../core/widgets/app_switch.dart';
import 'chat_api.dart';
import 'chat_conversation_page.dart';
import 'chat_image_viewer.dart';
import 'chat_widgets.dart';
import 'member_picker_page.dart';
import '../../core/widgets/glass.dart';

/// 🔧 طبق درخواست: دراورِ اطلاعاتِ گفتگو — مثلِ تلگرام و عیناً طبقِ دو دراورِ
/// وب (pages/chat.php): «#groupInfoDrawer» برایِ گروه و «#chatProfileDrawer»
/// برایِ گفتگوی دونفره. با لمسِ عنوان/عکسِ نوارِ بالای گفتگو باز می‌شود.
///
/// گروه: سربرگِ بنفش (یا عکسِ گروه به‌صورتِ کاور)، منوی سه‌نقطه (ترک گروه)،
/// کاشی‌هایِ «ویرایش» و «افزودن عضو جدید» (طبقِ اختیار)، بیوگرافی، سوییچِ
/// اعلان‌ها، تب‌هایِ اعضا/رسانه/فایل/موسیقی/لینک، نمایِ «ویرایش گروه» (عکس،
/// نام، بیوگرافی) روی همین دراور.
///
/// دونفره: سربرگ با وضعیتِ آنلاین/آخرین بازدید، منوی سه‌نقطه (حذف گفتگو)،
/// سوییچِ اعلان‌ها، شماره تلفن (لمس = کپی) و واحدِ فعالیت، تب‌هایِ
/// رسانه/فایل/موسیقی/لینک.
class ChatInfoDrawer extends StatefulWidget {
  final int conversationId;
  final Map<String, dynamic> conv;

  /// بعد از تغییرِ نام/عکس/اعضا یا بی‌صدا — صفحه‌ی گفتگو اطلاعاتش را تازه کند
  final VoidCallback onChanged;

  /// کاربر از گروه خارج شد یا گفتگو را حذف کرد — صفحه‌ی گفتگو بسته شود
  final VoidCallback onClosedConversation;

  /// «نمایش در گفتگو» از منوی عکس: دراور بسته شود و گفتگو روی پیام برود
  final void Function(int messageId) onShowMessage;

  /// «حذف» از منوی عکس → true یعنی پیام حذف شد
  final Future<bool> Function(int messageId, bool forEveryone) onDeleteMessage;

  const ChatInfoDrawer({
    super.key,
    required this.conversationId,
    required this.conv,
    required this.onChanged,
    required this.onClosedConversation,
    required this.onShowMessage,
    required this.onDeleteMessage,
  });

  @override
  State<ChatInfoDrawer> createState() => _ChatInfoDrawerState();
}

class _ChatInfoDrawerState extends State<ChatInfoDrawer> {
  static const _tabTitles = {
    'members': 'اعضا',
    'media': 'رسانه',
    'file': 'فایل',
    'audio': 'موسیقی',
    'link': 'لینک',
  };
  static const _tabIcons = {
    'members': Icons.people_rounded,
    'media': Icons.image_outlined,
    'file': Icons.folder_outlined,
    'audio': Icons.music_note_rounded,
    'link': Icons.link_rounded,
  };

  // گروه
  Map<String, dynamic>? _group;
  String? _groupError;
  // دونفره
  Map<String, dynamic>? _profile;

  late bool _muted = widget.conv['is_muted'] == true;
  late String _tab = _isGroup ? 'members' : 'media';
  List<Map<String, dynamic>>? _files;
  List<Map<String, dynamic>>? _links;
  bool _filesLoading = false;
  bool _linksLoading = false;
  Map<String, String> _headers = {};
  bool _busy = false;

  // نمای «ویرایش گروه»
  bool _editing = false;
  bool _saving = false;
  final _editTitle = TextEditingController();
  final _editDesc = TextEditingController();

  int get _cid => widget.conversationId;
  bool get _isGroup => (widget.conv['type'] ?? 'direct') != 'direct';
  String get _noun => _isGroup ? 'این گروه' : 'این گفتگو';

  List<String> get _myPerms =>
      ((_group?['my_permissions'] as List?) ?? []).map((e) => '$e').toList();
  bool get _isOwner => _group?['is_owner'] == true;
  bool get _canManage => _group?['can_manage'] == true;
  bool get _canEditInfo => _myPerms.contains('avatar');
  bool get _canAdd => _myPerms.contains('add_member');
  List<Map<String, dynamic>> get _members =>
      ((_group?['members'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  String get _title => _isGroup
      ? (_group?['group_title'] ?? widget.conv['title'] ?? '').toString()
      : (widget.conv['title'] ?? '').toString();
  String? get _avatarUrl => _isGroup
      ? (_group != null
            ? _group!['group_avatar_url']?.toString()
            : widget.conv['avatar_url']?.toString())
      : (widget.conv['avatar_url'] ?? _profile?['avatar_url'])?.toString();
  String get _description => (_group?['group_description'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    ChatApi.authHeaders().then(
      (h) => mounted ? setState(() => _headers = h) : null,
    );
    if (_isGroup) {
      _loadGroup();
    } else {
      _loadProfile();
      _ensureTabData();
    }
  }

  @override
  void dispose() {
    _editTitle.dispose();
    _editDesc.dispose();
    super.dispose();
  }

  Future<void> _loadGroup() async {
    try {
      final d = await ChatApi.groupMembers(_cid);
      if (mounted) {
        setState(() {
          _group = d;
          _groupError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _groupError = e.toString());
    }
  }

  Future<void> _loadProfile() async {
    try {
      final p = await ChatApi.userProfile(_cid);
      if (mounted) setState(() => _profile = p);
    } catch (_) {
      // مثلِ وب: خطا فقط «—» باقی می‌گذارد
    }
  }

  /// رسانه/فایل/موسیقی از media.php و لینک از links.php — هرکدام یک‌بار
  void _ensureTabData() {
    if (_tab == 'members') return;
    if (_tab == 'link') {
      if (_links != null || _linksLoading) return;
      _linksLoading = true;
      ChatApi.links(_cid)
          .then((l) => _links = l)
          .catchError((_) => _links = <Map<String, dynamic>>[])
          .whenComplete(() {
            _linksLoading = false;
            if (mounted) setState(() {});
          });
      return;
    }
    if (_files != null || _filesLoading) return;
    _filesLoading = true;
    ChatApi.media(_cid)
        .then((f) => _files = f)
        .catchError((_) => _files = <Map<String, dynamic>>[])
        .whenComplete(() {
          _filesLoading = false;
          if (mounted) setState(() {});
        });
  }

  void _switchTab(String t) {
    setState(() => _tab = t);
    _ensureTabData();
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (ok != null) AppSnack.success('انجام شد', ok);
      await _loadGroup();
      widget.onChanged();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────── عملیات ─────────────

  Future<void> _toggleMute() async {
    try {
      final m = await ChatApi.toggleMute(_cid);
      if (mounted) setState(() => _muted = m);
      widget.onChanged();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _changePhoto() async {
    if (!_canEditInfo) return;
    final r = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final f = r?.files.firstOrNull;
    if (f?.bytes == null) return;
    _run(
      () async =>
          ChatApi.uploadGroupAvatar(_cid, ChatUpload(f!.name, f.bytes!)),
      ok: 'عکس گروه بروزرسانی شد',
    );
  }

  void _startEdit() {
    if (!_canEditInfo) return;
    _editTitle.text = _title;
    _editDesc.text = _description;
    setState(() => _editing = true);
  }

  Future<void> _saveEdit() async {
    final title = _editTitle.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) {
      AppSnack.error('خطا', 'نام گروه نمی‌تواند خالی باشد');
      return;
    }
    setState(() => _saving = true);
    try {
      final r = await ChatApi.renameGroup(
        _cid,
        title,
        description: _editDesc.text,
      );
      if (!mounted) return;
      setState(() => _editing = false);
      if (r['unchanged'] == true) return;
      AppSnack.success('انجام شد', 'اطلاعات گروه ذخیره شد');
      await _loadGroup();
      widget.onChanged();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addMembers() async {
    final picked = await Navigator.of(context).push<List<Map<String, dynamic>>>(
      MaterialPageRoute(
        builder: (_) => MemberPickerPage(
          title: 'افزودن عضو',
          confirmLabel: 'افزودن',
          excludeIds: _members.map((m) => (m['id'] as num).toInt()).toSet(),
        ),
      ),
    );
    if (picked == null || picked.isEmpty) return;
    _run(
      () => ChatApi.addMembers(
        _cid,
        picked.map((u) => (u['id'] as num).toInt()).toList(),
      ),
      ok: toPersianDigits('${picked.length} عضو اضافه شد'),
    );
  }

  Future<void> _remove(Map<String, dynamic> m) async {
    if (!await _confirm(
      'حذف عضو',
      '«${m['full_name']}» از گروه حذف شود؟',
      'حذف',
    )) {
      return;
    }
    _run(
      () => ChatApi.removeMember(_cid, (m['id'] as num).toInt()),
      ok: 'عضو حذف شد',
    );
  }

  Future<void> _leave() async {
    final warn = _isOwner
        ? 'شما سازندهٔ این گروه هستید. اگر خارج شوید، گروه بدون سازنده می‌ماند و دیگر کسی نمی‌تواند اختیارات اعضا را تغییر دهد. ادامه می‌دهید؟'
        : 'از این گروه خارج می‌شوید و دیگر پیام‌های آن را نمی‌بینید. ادامه می‌دهید؟';
    if (!await _confirm('ترک گروه', warn, 'ترک گروه')) return;
    try {
      await ChatApi.leaveGroup(_cid);
      if (!mounted) return;
      Navigator.of(context).pop(); // بستنِ دراور
      widget.onClosedConversation();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _deleteConversation() async {
    if (!await _confirm(
      'حذف گفتگو',
      'این گفتگو فقط از فهرست شما حذف می‌شود؛ طرف مقابل همچنان پیام‌ها را می‌بیند. اگر پیام تازه‌ای بیاید، دوباره نمایش داده می‌شود.',
      'حذف',
    )) {
      return;
    }
    try {
      await ChatApi.deleteConversation(_cid);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onClosedConversation();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _openDirect(Map<String, dynamic> m) async {
    try {
      final id = await ChatApi.start((m['id'] as num).toInt());
      if (!mounted) return;
      Navigator.of(context).pop(); // بستنِ دراور
      Get.to(
        () => ChatConversationPage(
          conversationId: id,
          initial: {
            'conversation_id': id,
            'type': 'direct',
            'title': m['full_name'],
            'avatar_url': m['avatar_url'],
            'other_user_id': m['id'],
            'other_user_is_online': m['is_online'],
            'other_user_last_seen_at': m['last_seen_at'],
          },
        ),
        preventDuplicates: false,
      );
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  void _copyPhone() {
    final raw = (_profile?['phone'] ?? '').toString();
    if (raw.isEmpty) return;
    Clipboard.setData(ClipboardData(text: raw));
    AppSnack.success('کپی شد', 'شماره تلفن کپی شد');
  }

  /// اختیاراتِ یک عضو — مثلِ مودالِ وب: فقط سازنده می‌تواند تغییر دهد
  Future<void> _editAccess(Map<String, dynamic> m) async {
    final c = AppColors.of(context);
    final all =
        ((_group?['all_permissions'] as List?) ??
                ChatApi.groupPermissionLabels.keys.toList())
            .map((e) => '$e')
            .toList();
    final granted = ((m['permissions'] as List?) ?? [])
        .map((e) => '$e')
        .toSet();
    var admin = m['is_admin'] == true;
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setS) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'اختیارات ${m['full_name']}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: c.textStrong,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (!_isOwner)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          'فقط سازنده‌ی گروه می‌تواند اختیارات اعضا را تغییر دهد.',
                          style: TextStyle(fontSize: 13, color: c.textMuted),
                        ),
                      )
                    else ...[
                      ...all.map(
                        (k) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            ChatApi.groupPermissionLabels[k] ?? k,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: c.textStrong,
                            ),
                          ),
                          onTap: () => setS(
                            () => granted.contains(k)
                                ? granted.remove(k)
                                : granted.add(k),
                          ),
                          // سوییچِ استانداردِ اپ (AppSwitch)
                          trailing: AppSwitch(
                            value: granted.contains(k),
                            activeColor: c.primary,
                            onChanged: (v) => setS(
                              () => v ? granted.add(k) : granted.remove(k),
                            ),
                          ),
                        ),
                      ),
                      const Divider(),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          'ارتقا به مدیر',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.textStrong,
                          ),
                        ),
                        value: admin,
                        onChanged: (v) => setS(() => admin = v ?? false),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('ذخیره'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (save != true) return;
    _run(
      () => ChatApi.setMemberAccess(
        _cid,
        (m['id'] as num).toInt(),
        admin: admin,
        permissions: granted.toList(),
      ),
      ok: 'اختیارات ذخیره شد',
    );
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: GlassDialog(
          child: AlertDialog(
            title: Text(title, style: const TextStyle(fontSize: 16)),
            content: Text(body, style: const TextStyle(fontSize: 13.5)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: Text(yes),
              ),
            ],
          ),
        ),
      ),
    );
    return r == true;
  }

  // ───────────── نما ─────────────

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final w = MediaQuery.sizeOf(context).width;
    return Drawer(
      // 🔧 طبق درخواست: تمام‌صفحه (نه دراورِ باریک) — همچنان مثلِ تلگرام کشویی باز می‌شود
      width: w,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(),
      child: Stack(
        children: [
          // 🔧 طبق درخواست: گلس‌مورفیسم — همان پس‌زمینه‌ی ثابتِ داشبورد
          const Positioned.fill(child: DashGlassBackground()),
          BackdropGroup(
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Stack(
                children: [
                  if (_squareCover)
                    _body(c, header: _hero(c))
                  else
                    Column(
                      children: [
                        _hero(c),
                        if (_busy) const LinearProgressIndicator(minHeight: 2),
                        Expanded(child: _body(c)),
                      ],
                    ),
                  if (_editing) Positioned.fill(child: _editView(c)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// صفحه‌ی تقریباً مربعی (مثلِ گوشیِ تاشوی باز) و عکس دارد: کاورِ عادی
  /// (۳۸٪ ارتفاع، تمام‌عرض) عکس را زیادی می‌بُرد — آن‌جا کاور مربعی و کامل
  /// نمایش داده می‌شود و همراهِ بقیه‌ی صفحه اسکرول می‌خورد
  bool get _squareCover {
    final size = MediaQuery.sizeOf(context);
    return ChatApi.absoluteUrl(_avatarUrl) != null &&
        size.width > size.height * 0.6;
  }

  // ── سربرگ ──
  Widget _hero(AppColors c) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final url = ChatApi.absoluteUrl(_avatarUrl);
    final hasCover = url != null;
    final top = MediaQuery.paddingOf(context).top;

    final bar = Row(
      children: [
        // 🔧 طبق درخواست: «برگشت» سمتِ راست (در RTL اولِ ردیف)؛ فلش رو به راست
        IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          tooltip: 'بستن',
          onPressed: () => Navigator.of(context).pop(),
        ),
        const Spacer(),
        if (hasCover && _isGroup && _canEditInfo)
          IconButton(
            icon: const Icon(Icons.camera_alt_rounded, color: Colors.white),
            tooltip: 'تغییر عکس گروه',
            onPressed: _changePhoto,
          ),
        // 🔧 طبق درخواست: سه‌نقطه سمتِ چپ (جابه‌جا با «برگشت»)
        PopupMenuButton<String>(
          color: glassMenuColor(context),
          surfaceTintColor: Colors.transparent,
          shape: glassMenuShape(context),
          icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
          position: PopupMenuPosition.under,
          tooltip: 'گزینه‌های بیشتر',
          onSelected: (v) {
            if (v == 'leave') _leave();
            if (v == 'delete') _deleteConversation();
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: _isGroup ? 'leave' : 'delete',
              child: Row(
                children: [
                  Icon(
                    _isGroup
                        ? Icons.logout_rounded
                        : Icons.delete_outline_rounded,
                    size: 20,
                    color: Colors.red,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    _isGroup ? 'ترک گروه' : 'حذف گفتگو',
                    style: const TextStyle(color: Colors.red, fontSize: 13.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );

    final main = Row(
      children: [
        if (!hasCover) ...[
          GestureDetector(
            onTap: _isGroup && _canEditInfo ? _changePhoto : null,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ChatAvatar(
                  name: _title,
                  imageUrl: _avatarUrl,
                  colorSeed: _isGroup
                      ? _cid
                      : (widget.conv['other_user_id'] ?? _cid),
                  isGroup: _isGroup,
                  size: 64,
                ),
                if (_isGroup && _canEditInfo)
                  Positioned(
                    bottom: -2,
                    left: -2,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.primary, width: 1.5),
                      ),
                      child: Icon(
                        Icons.camera_alt_rounded,
                        size: 12,
                        color: c.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      _title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (_isGroup && _canEditInfo)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: Colors.white70,
                      ),
                      tooltip: 'ویرایش اطلاعات گروه',
                      onPressed: _startEdit,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              _heroMeta(),
            ],
          ),
        ),
      ],
    );

    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [Color(0xFF4F3A86), Color(0xFF2F2549)]
          : const [Color(0xFF8E57FE), Color(0xFF6E52A7)],
    );

    if (!hasCover) {
      return Container(
        decoration: BoxDecoration(gradient: gradient),
        padding: EdgeInsets.fromLTRB(8, top + 4, 16, 22),
        child: Column(children: [bar, const SizedBox(height: 4), main]),
      );
    }
    // عکس به‌صورتِ کاورِ تمام‌عرض (مثلِ وب: .chat-gi-cover)
    return SizedBox(
      height: _squareCover
          ? MediaQuery.sizeOf(context).width
          : math.max(240, MediaQuery.sizeOf(context).height * 0.38) + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(decoration: BoxDecoration(gradient: gradient)),
          Image.network(
            url,
            headers: _headers,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.32, 0.5, 1],
                colors: [
                  Color(0x7A000000),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0xC7000000),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(8, top + 4, 16, 18),
            child: Column(children: [bar, const Spacer(), main]),
          ),
        ],
      ),
    );
  }

  Widget _heroMeta() {
    const style = TextStyle(color: Colors.white70, fontSize: 12);
    if (!_isGroup) {
      final online = widget.conv['other_user_is_online'] == true;
      return Row(
        children: [
          _dot(online),
          const SizedBox(width: 5),
          Text(
            online
                ? 'آنلاین'
                : chatLastSeen(
                    widget.conv['other_user_last_seen_at']?.toString(),
                  ).replaceFirst('آخرین بازدید ', 'آخرین بازدید: '),
            style: style,
          ),
        ],
      );
    }
    if (_group == null) return const SizedBox(height: 16);
    final count = _members.length;
    final online = _members.where((m) => m['is_online'] == true).length;
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.people_rounded, size: 14, color: Colors.white70),
            const SizedBox(width: 4),
            Text(toPersianDigits('$count عضو'), style: style),
          ],
        ),
        if (online > 0)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(true),
              const SizedBox(width: 5),
              Text(toPersianDigits('$online نفر آنلاین'), style: style),
            ],
          ),
      ],
    );
  }

  Widget _dot(bool online) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      color: online ? const Color(0xFF22C55E) : const Color(0xFF9CA3AF),
      shape: BoxShape.circle,
    ),
  );

  // ── بدنه ──
  Widget _body(AppColors c, {Widget? header}) {
    if (_isGroup && _group == null && _groupError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_groupError!, style: TextStyle(color: c.textMuted)),
            TextButton(onPressed: _loadGroup, child: const Text('تلاش دوباره')),
          ],
        ),
      );
    }
    final tabs = [if (_isGroup) 'members', 'media', 'file', 'audio', 'link'];
    final bottom = 16 + MediaQuery.paddingOf(context).bottom;
    final items = <Widget>[
      // کاشی‌هایِ «ویرایش» و «افزودن عضو جدید» — هرکدام با اختیارِ خودش
      if (_isGroup && (_canEditInfo || _canAdd)) ...[
        Row(
          children: [
            if (_canEditInfo)
              Expanded(
                child: _actionTile(c, Icons.edit_outlined, 'ویرایش', () {
                  _startEdit();
                }),
              ),
            if (_canEditInfo && _canAdd) const SizedBox(width: 10),
            if (_canAdd)
              Expanded(
                child: _actionTile(
                  c,
                  Icons.person_add_alt_outlined,
                  'افزودن عضو جدید',
                  _addMembers,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],
      // بیوگرافی
      if (_isGroup && _description.isNotEmpty) ...[
        _card(
          c,
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'بیوگرافی',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  _description,
                  style: TextStyle(fontSize: 13, color: c.textStrong),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
      ],
      // اعلان‌ها
      _card(
        c,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              _iconBox(c, Icons.notifications_none_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'اعلان‌ها',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.textStrong,
                      ),
                    ),
                    Text(
                      'دریافت اعلان برای پیام‌های جدید',
                      style: TextStyle(fontSize: 11.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              // سوییچِ استانداردِ اپ (AppSwitch)
              AppSwitch(
                value: !_muted,
                activeColor: c.primary,
                onChanged: (_) => _toggleMute(),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      // دونفره: تلفن (لمس = کپی) و واحدِ فعالیت
      if (!_isGroup) ...[
        _card(
          c,
          Column(
            children: [
              _infoRow(
                c,
                Icons.phone_outlined,
                (_profile?['phone'] ?? '').toString().isEmpty
                    ? '—'
                    : toPersianDigits(_profile!['phone'].toString()),
                'شماره تلفن',
                onTap: _copyPhone,
                ltr: true,
                copyHint: true,
              ),
              Divider(height: 1, indent: 60, color: glassDivider(context)),
              _infoRow(
                c,
                Icons.account_tree_outlined,
                (_profile?['section_label'] ?? '').toString().isEmpty
                    ? '—'
                    : _profile!['section_label'].toString(),
                'واحد فعالیت',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      // تب‌ها
      _card(
        c,
        Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: tabs.map((t) {
              final sel = t == _tab;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _switchTab(t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: sel
                          ? c.primary.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          _tabIcons[t],
                          size: 19,
                          color: sel ? c.primary : c.textMuted,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _tabTitles[t]!,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                            color: sel ? c.primary : c.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
      const SizedBox(height: 10),
      // پنل
      _card(
        c,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: Text(
                _tabTitles[_tab]!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: c.primary,
                ),
              ),
            ),
            _panelContent(c),
          ],
        ),
      ),
    ];
    if (header == null) {
      return ListView(
        padding: EdgeInsets.fromLTRB(12, 12, 12, bottom),
        children: items,
      );
    }
    // صفحه‌ی مربعی (گوشیِ تاشوی باز): عکسِ مربعی هم جزوِ اسکرول است و
    // بقیه‌ی المان‌ها زیرش می‌آیند
    return ListView(
      padding: EdgeInsets.only(bottom: bottom),
      children: [
        header,
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items,
          ),
        ),
      ],
    );
  }

  Widget _card(AppColors c, Widget child) => Container(
    decoration: dashGlassDecoration(context, radius: 16),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _iconBox(AppColors c, IconData icon) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: c.primary.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 19, color: c.primary),
  );

  Widget _actionTile(
    AppColors c,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Material(
      color: glassFieldFill(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: glassFieldBorder(context)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, size: 21, color: c.primary),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textStrong,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(
    AppColors c,
    IconData icon,
    String value,
    String label, {
    VoidCallback? onTap,
    bool ltr = false,
    bool copyHint = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            _iconBox(c, icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    textDirection: ltr ? TextDirection.ltr : null,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.textStrong,
                    ),
                  ),
                  Row(
                    children: [
                      Text(
                        label,
                        style: TextStyle(fontSize: 11.5, color: c.textMuted),
                      ),
                      if (copyHint) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.copy_rounded, size: 12, color: c.textMuted),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyText(AppColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 22),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12.5, color: c.textMuted),
    ),
  );

  Widget _loading() => const Padding(
    padding: EdgeInsets.all(22),
    child: Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );

  // رسانه = عکس و ویدیو، موسیقی = فایل صوتی، فایل = بقیه (مثلِ groupInfoFileKindِ وب)
  String _kind(Map f) {
    final mime = (f['mime_type'] ?? '').toString();
    if (f['is_image'] == true || mime.startsWith('video/')) return 'media';
    if (mime.startsWith('audio/')) return 'audio';
    return 'file';
  }

  Widget _panelContent(AppColors c) {
    if (_tab == 'members') {
      if (_group == null) return _loading();
      final me = ApiClient.currentUserId;
      final members = _members;
      return Column(
        children: [
          for (var i = 0; i < members.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 62, color: glassDivider(context)),
            _memberRow(c, members[i], me),
          ],
        ],
      );
    }
    if (_tab == 'link') {
      if (_links == null) return _loading();
      if (_links!.isEmpty) {
        return _emptyText(c, 'هنوز لینکی در $_noun ردوبدل نشده');
      }
      return Column(
        children: [
          for (final l in _links!)
            InkWell(
              onTap: () async {
                final u = Uri.tryParse((l['url'] ?? '').toString());
                if (u != null) {
                  await launchUrl(u, mode: LaunchMode.externalApplication);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _iconBox(c, Icons.link_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (l['url'] ?? '').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(fontSize: 12.5, color: c.primary),
                          ),
                          Text(
                            '${l['sender_name'] ?? ''} — ${_stamp(l['created_at']?.toString())}',
                            style: TextStyle(fontSize: 11, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    if (_files == null) return _loading();
    final list = _files!.where((f) => _kind(f) == _tab).toList();
    if (list.isEmpty) {
      return _emptyText(c, switch (_tab) {
        'media' => 'هنوز عکس یا ویدیویی در $_noun ردوبدل نشده',
        'audio' => 'هنوز فایل صوتی در $_noun ردوبدل نشده',
        _ => 'هنوز فایلی در $_noun ردوبدل نشده',
      });
    }
    if (_tab == 'media') {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) {
          final f = list[i];
          final isImage = f['is_image'] == true;
          final url = ChatApi.fileUrl((f['id'] as num).toInt(), view: isImage);
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: GestureDetector(
              onTap: () => isImage ? _openImage(url, f) : openChatAttachment(f),
              child: !isImage
                  ? Container(
                      color: Colors.black87,
                      child: const Icon(
                        Icons.play_circle_fill_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    )
                  : _headers.isEmpty
                  ? Container(color: c.borderSoft)
                  : Image.network(
                      url,
                      headers: _headers,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: c.borderSoft,
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                    ),
            ),
          );
        },
      );
    }
    final icon = _tab == 'audio'
        ? Icons.music_note_rounded
        : Icons.insert_drive_file_outlined;
    return Column(
      children: [
        for (final f in list)
          InkWell(
            onTap: () => openChatAttachment(f),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  _iconBox(c, icon),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (f['original_name'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: c.textStrong),
                        ),
                        Text(
                          '${f['uploader_name'] ?? ''} — ${chatFileSize((f['file_size'] as num? ?? 0).toInt())}',
                          style: TextStyle(fontSize: 11, color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _stamp(String? dt) {
    if (dt == null || dt.length < 16) return '';
    if (ChatApi.serverDate.isNotEmpty && dt.startsWith(ChatApi.serverDate)) {
      return chatTime(dt);
    }
    return toPersianDigits(dt.substring(5, 10).replaceAll('-', '/'));
  }

  void _openImage(String url, Map<String, dynamic> f) {
    final id = int.tryParse('${f['message_id']}');
    Get.to(
      () => ChatImageViewer(
        url: url,
        headers: _headers,
        onShowInChat: id == null ? null : () => widget.onShowMessage(id),
        onDelete: id == null ? null : (ctx) => _deleteImage(ctx, f, id),
      ),
    );
  }

  Future<bool> _deleteImage(
    BuildContext ctx,
    Map<String, dynamic> f,
    int id,
  ) async {
    bool same(Map<String, dynamic> x) => '${x['message_id']}' == '$id';
    final mine =
        f['user_id'] != null &&
        '${f['user_id']}' == '${ApiClient.currentUserId}';
    final everyone = await showChatDeleteDialog(
      ctx,
      canEveryone: mine || _isOwner || widget.conv['is_owner'] == true,
      isGroup: _isGroup,
      name: _title,
      warnWhole:
          '${f['has_text'] ?? 0}' == '1' ||
          (_files ?? []).where(same).length > 1,
    );
    if (everyone == null) return false;
    final ok = await widget.onDeleteMessage(id, everyone);
    if (ok && mounted) setState(() => _files?.removeWhere(same));
    return ok;
  }

  Widget _memberRow(AppColors c, Map<String, dynamic> m, int? me) {
    final isMe = me != null && (m['id'] as num).toInt() == me;
    final isOwner = m['is_owner'] == true;
    final isAdmin = m['is_admin'] == true;
    final customPerms =
        !isOwner && ((m['permissions'] as List?) ?? []).isNotEmpty;
    final canAccess =
        !isMe && !isOwner && (_isOwner || (_canManage && !isAdmin));
    final canRemove =
        !isOwner &&
        !isMe &&
        _myPerms.contains('remove_member') &&
        (!isAdmin || _isOwner);
    final online = m['is_online'] == true;
    final seen = m['last_seen_at']?.toString();

    return InkWell(
      onTap: isMe ? null : () => _openDirect(m),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 12, 7),
        child: Row(
          children: [
            ChatAvatar(
              name: (m['full_name'] ?? '').toString(),
              imageUrl: m['avatar_url']?.toString(),
              colorSeed: m['id'],
              size: 40,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (customPerms) ...[
                        const Icon(
                          Icons.star_rounded,
                          size: 13,
                          color: Color(0xFF8E57FE),
                        ),
                        const SizedBox(width: 3),
                      ],
                      Flexible(
                        child: Text(
                          (m['full_name'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.textStrong,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      _dot(online),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          online
                              ? 'آنلاین'
                              : (seen == null || seen.isEmpty
                                    ? 'به‌تازگی دیده نشده'
                                    : chatLastSeen(seen)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: c.textMuted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isOwner || isAdmin)
              Container(
                margin: const EdgeInsetsDirectional.only(start: 4),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOwner ? Icons.diamond_outlined : Icons.shield_rounded,
                      size: 11,
                      color: c.primary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      isOwner ? 'سازنده‌ی گروه' : 'مدیر',
                      style: TextStyle(
                        color: c.primary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            if (canAccess)
              _rowIcon(
                Icons.settings_rounded,
                c.textMuted,
                'اختیارات اعضا',
                () => _editAccess(m),
              ),
            if (canRemove)
              _rowIcon(
                Icons.close_rounded,
                c.danger,
                'حذف عضو',
                () => _remove(m),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rowIcon(IconData icon, Color color, String tip, VoidCallback onTap) =>
      IconButton(
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 17, color: color),
        tooltip: tip,
        onPressed: onTap,
      );

  // ── نمای «ویرایش گروه» (عکس، نام، بیوگرافی) — روی همین دراور، مثلِ تلگرام ──
  Widget _editView(AppColors c) {
    final top = MediaQuery.paddingOf(context).top;
    return Material(
      color: Colors.transparent,
      child: Column(
        children: [
          Container(
            color: glassPanelColor(context),
            padding: EdgeInsets.fromLTRB(4, top + 4, 8, 4),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded),
                  tooltip: 'بازگشت',
                  onPressed: () => setState(() => _editing = false),
                ),
                Expanded(
                  child: Text(
                    'ویرایش گروه',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: c.textStrong,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : _saveEdit,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('ذخیره'),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _card(
                  c,
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: _changePhoto,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  ChatAvatar(
                                    name: _title,
                                    imageUrl: _avatarUrl,
                                    colorSeed: _cid,
                                    isGroup: true,
                                    size: 60,
                                  ),
                                  Positioned(
                                    bottom: -2,
                                    left: -2,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: c.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.camera_alt_rounded,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: TextField(
                                cursorWidth: 3,
                                controller: _editTitle,
                                maxLength: 100,
                                autofocus: true,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _saveEdit(),
                                style: TextStyle(
                                  fontSize: 15,
                                  color: c.textStrong,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'نام گروه',
                                  counterText: '',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: glassDivider(context)),
                      InkWell(
                        onTap: _changePhoto,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.camera_alt_outlined,
                                size: 20,
                                color: c.primary,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                'انتخاب عکس جدید',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: c.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _card(
                  c,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'بیوگرافی',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextField(
                          cursorWidth: 3,
                          controller: _editDesc,
                          maxLength: 500,
                          minLines: 3,
                          maxLines: 6,
                          style: TextStyle(fontSize: 14.5, color: c.textStrong),
                          decoration: InputDecoration(
                            hintText: 'دربارهٔ این گروه بنویسید (اختیاری)',
                            hintStyle: TextStyle(
                              fontSize: 12.5,
                              color: c.textMuted,
                            ),
                            border: InputBorder.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'بیوگرافی برای همهٔ اعضای گروه در اطلاعات گروه نمایش داده می‌شود (حداکثر ۵۰۰ نویسه).',
                    style: TextStyle(fontSize: 11.5, color: c.textMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
