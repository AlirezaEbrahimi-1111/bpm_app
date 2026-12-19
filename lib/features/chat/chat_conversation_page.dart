import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/network/api_client.dart';
import '../../core/notifications/notification_tray.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/utils/persian_number.dart';
import '../../core/widgets/app_snack.dart';
import '../tasks/create_task_page.dart';
import 'chat_api.dart';
import 'chat_widgets.dart';
import 'forward_picker_page.dart';
import 'chat_info_drawer.dart';
import '../../core/share/share_service.dart';

/// صفحه‌ی یک گفتگو — به سبکِ تلگرام.
///
/// مرحله‌ی ۱: پیام‌ها (بارگذاریِ قدیمی‌ترها با اسکرول، دریافتِ تازه‌ها هر ۳ ثانیه)،
/// ارسالِ متن و فایل، پاسخ (کشیدنِ حباب یا منوی لمسِ طولانی)، ویرایش، حذف (برای من /
/// برای همه)، کپی، رسیدِ خواندن (✓ / ✓✓)، جداکننده‌ی تاریخ، نمایشِ عکس و دانلودِ فایل.
class ChatConversationPage extends StatefulWidget {
  final int conversationId;

  /// ردیفِ همین گفتگو از فهرست (اگر از فهرست باز شده) — بدونِ آن (مثلاً از اعلان)
  /// خودش از سرور گرفته می‌شود
  final Map<String, dynamic>? initial;

  const ChatConversationPage({
    super.key,
    required this.conversationId,
    this.initial,
  });

  /// گفتگویی که همین الان باز است (برای اینکه شِل/اعلان دوباره بازش نکند)
  static int? openConversationId;

  @override
  State<ChatConversationPage> createState() => _ChatConversationPageState();
}

class _Pending {
  final int tempId;
  final String text;
  final Map<String, dynamic>? replyTo;
  final List<ChatUpload> files;
  _Pending(this.tempId, this.text, this.replyTo, this.files);
}

class _ChatConversationPageState extends State<ChatConversationPage> {
  Map<String, dynamic> _conv = {};
  final List<Map<String, dynamic>> _messages = []; // صعودی بر اساس id
  final List<_Pending> _pending = [];
  Map<int, int> _receipts = {};
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasMore = false;
  String? _error;
  String _todayJ = '', _yesterdayJ = '';

  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  Map<String, dynamic>? _replyTo;
  Map<String, dynamic>? _editing;
  final List<ChatUpload> _files = [];
  bool _sending = false;

  Timer? _pollTimer, _receiptTimer, _pingTimer, _infoTimer;
  late final AppLifecycleListener _lifecycle;

  // جستجو در گفتگو (منوی سه‌نقطه)
  bool _searching = false;
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  List<Map<String, dynamic>> _searchResults = [];
  bool _searchLoading = false;
  int? _highlightId;
  final Map<int, GlobalKey> _keys = {};
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // مرزهای منوی پیام: بالای بدنه (زیرِ نوارِ نامِ مخاطب) و پایینِ ناحیه‌ی
  // پیام‌ها (بالای کادرِ تایپ)
  final _bodyKey = GlobalKey();
  // انتخابِ متن رویِ خودِ پیام (نگه‌داشتن): پیامی که الان در حالتِ انتخاب است
  int? _selectId;
  final _selKey = GlobalKey<SelectionAreaState>();
  final _selFocus = FocusNode();
  bool _selArming = false; // هنگامِ selectAll، پاک‌شدنِ اولیه را نادیده بگیر
  final _msgAreaKey = GlobalKey();

  // مرحله‌ی ۳: سنجاق، «در حال نوشتن»، منشن
  Map<String, dynamic>? _pinned;
  bool _canPin = false;
  bool _otherTyping = false;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _extrasTimer;
  List<Map<String, dynamic>> _groupMembers = [];
  List<Map<String, dynamic>> _mentionOptions = [];
  Map<String, String> _headers = {};

  int get _cid => widget.conversationId;
  bool get _isGroup => (_conv['type'] ?? 'direct') != 'direct';
  int get _lastId =>
      _messages.isEmpty ? 0 : (_messages.last['id'] as num).toInt();

  @override
  void initState() {
    super.initState();
    ChatConversationPage.openConversationId = _cid;
    _lifecycle = AppLifecycleListener(onResume: _clearPushes);
    _conv = Map<String, dynamic>.from(widget.initial ?? {});
    _scroll.addListener(_onScroll);
    _input.addListener(_onInputChanged);
    ChatApi.authHeaders().then(
      (h) => mounted ? setState(() => _headers = h) : null,
    );
    _loadInfo();
    _loadInitial();
    ChatApi.ping();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
    _receiptTimer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => _loadReceipts(),
    );
    _pingTimer = Timer.periodic(
      const Duration(seconds: 50),
      (_) => ChatApi.ping(),
    );
    _infoTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _loadInfo(),
    );
    // سنجاق + واکنش‌ها + «در حال نوشتن» — هم‌گام با بقیه (وب هم polling دارد)
    _loadPinned();
    _extrasTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _pollExtras(),
    );
    if ((widget.initial?['type'] ?? 'direct') != 'direct') _loadGroupMembers();
  }

  // ───────────── مرحله‌ی ۳: سنجاق، واکنش، تایپ، منشن ─────────────

  int _extrasTick = 0;
  Future<void> _pollExtras() async {
    if (!mounted) return;
    final typing = await ChatApi.typingStatus(_cid);
    if (mounted && typing != _otherTyping)
      setState(() => _otherTyping = typing);
    _extrasTick++;
    if (_extrasTick % 2 == 0) _syncReactions();
    if (_extrasTick % 5 == 0) _loadPinned();
  }

  Future<void> _loadPinned() async {
    final d = await ChatApi.pinnedMessage(_cid);
    if (!mounted || d.isEmpty) return;
    setState(() {
      _pinned = d['pinned'] is Map
          ? Map<String, dynamic>.from(d['pinned'])
          : null;
      // گفتگوی مستقیم: هر دو طرف؛ گروه: سازنده/مدیرِ دارای اختیارِ pin (سرور تعیین می‌کند)
      _canPin = !_isGroup || d['can_manage'] == true;
    });
  }

  Future<void> _syncReactions() async {
    final map = await ChatApi.reactions(_cid);
    if (!mounted) return;
    var changed = false;
    for (final m in _messages) {
      final next = map[(m['id'] as num).toInt()] ?? const [];
      final prev = (m['reactions'] as List?) ?? const [];
      if (prev.length != next.length || prev.toString() != next.toString()) {
        m['reactions'] = next;
        changed = true;
      }
    }
    if (changed) setState(() {});
  }

  Future<void> _react(Map<String, dynamic> m, String emoji) async {
    try {
      final r = await ChatApi.react((m['id'] as num).toInt(), emoji);
      if (mounted) setState(() => m['reactions'] = r);
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _pinMessage(Map<String, dynamic> m) async {
    try {
      await ChatApi.pin(_cid, (m['id'] as num).toInt());
      await _loadPinned();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _unpin() async {
    try {
      await ChatApi.unpin(_cid);
      if (mounted) setState(() => _pinned = null);
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Future<void> _forward(Map<String, dynamic> m) async {
    final targets = await Navigator.of(context)
        .push<List<Map<String, dynamic>>>(
          MaterialPageRoute(builder: (_) => const ForwardPickerPage()),
        );
    if (targets == null || targets.isEmpty) return;
    var ok = 0;
    for (final t in targets) {
      try {
        await ChatApi.forward(
          (m['id'] as num).toInt(),
          (t['conversation_id'] as num).toInt(),
        );
        ok++;
      } catch (_) {}
    }
    if (ok == targets.length) {
      AppSnack.success(
        'هدایت شد',
        toPersianDigits('پیام به $ok گفتگو فرستاده شد'),
      );
    } else {
      AppSnack.error(
        'هدایت',
        toPersianDigits('$ok از ${targets.length} گفتگو موفق بود'),
      );
    }
    if (targets.any((t) => (t['conversation_id'] as num).toInt() == _cid))
      _poll();
  }

  Future<void> _loadGroupMembers() async {
    try {
      final d = await ChatApi.groupMembers(_cid);
      if (mounted) {
        _groupMembers = ((d['members'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {}
  }

  /// تایپ: بجِ «در حال نوشتن» برای طرف مقابل (حداکثر هر ۳ ثانیه یک بار) + پیشنهادِ منشن
  void _onInputChanged() {
    setState(() {});
    final text = _input.text;
    if (text.trim().isNotEmpty &&
        _editing == null &&
        DateTime.now().difference(_lastTypingSent).inSeconds >= 3) {
      _lastTypingSent = DateTime.now();
      ChatApi.typing(_cid);
    }
    _updateMentionOptions();
  }

  /// منشن در گروه: کلمه‌ی جاری با @ شروع شود → فهرستِ اعضا (مثلِ وب)
  void _updateMentionOptions() {
    if (!_isGroup || _groupMembers.isEmpty) {
      if (_mentionOptions.isNotEmpty) setState(() => _mentionOptions = []);
      return;
    }
    final sel = _input.selection;
    final cursor = sel.isValid ? sel.baseOffset : _input.text.length;
    final before = _input.text.substring(
      0,
      cursor.clamp(0, _input.text.length),
    );
    final at = before.lastIndexOf('@');
    if (at < 0 || (at > 0 && !RegExp(r'\s').hasMatch(before[at - 1]))) {
      if (_mentionOptions.isNotEmpty) setState(() => _mentionOptions = []);
      return;
    }
    final q = before.substring(at + 1);
    if (q.contains('\n') || q.length > 30) {
      if (_mentionOptions.isNotEmpty) setState(() => _mentionOptions = []);
      return;
    }
    final me = ApiClient.currentUserId;
    final opts = _groupMembers
        .where((m) => (m['id'] as num).toInt() != me)
        .where((m) => (m['full_name'] ?? '').toString().contains(q.trim()))
        .take(6)
        .toList();
    setState(() => _mentionOptions = opts);
  }

  void _applyMention(Map<String, dynamic> m) {
    final text = _input.text;
    final sel = _input.selection;
    final cursor = sel.isValid ? sel.baseOffset : text.length;
    final at = text.substring(0, cursor).lastIndexOf('@');
    if (at < 0) return;
    final insert = '@${m['full_name']} ';
    final next = text.replaceRange(at, cursor, insert);
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + insert.length),
    );
    setState(() => _mentionOptions = []);
  }

  /// متنِ پیام با منشن‌های رنگی (@نامِ عضو) — مثلِ highlightMentions وب
  Widget _messageText(ChatColors cc, String text) {
    final style = TextStyle(fontSize: 13.5, height: 1.45, color: cc.text);
    if (!_isGroup || _groupMembers.isEmpty || !text.contains('@')) {
      return Text(text, style: style);
    }
    final names =
        _groupMembers
            .map((m) => '@${m['full_name']}')
            .where((n) => n.length > 1)
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    final spans = <TextSpan>[];
    var i = 0;
    while (i < text.length) {
      String? hit;
      for (final n in names) {
        if (text.startsWith(n, i)) {
          hit = n;
          break;
        }
      }
      if (hit != null) {
        spans.add(
          TextSpan(
            text: hit,
            style: TextStyle(color: cc.link, fontWeight: FontWeight.w600),
          ),
        );
        i += hit.length;
      } else {
        final next = text.indexOf('@', i + 1);
        final end = next < 0 ? text.length : next;
        spans.add(TextSpan(text: text.substring(i, end)));
        i = end;
      }
    }
    return Text.rich(TextSpan(children: spans), style: style);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _selFocus.dispose();
    if (ChatConversationPage.openConversationId == _cid)
      ChatConversationPage.openConversationId = null;
    for (final t in [
      _pollTimer,
      _receiptTimer,
      _pingTimer,
      _infoTimer,
      _extrasTimer,
    ]) {
      t?.cancel();
    }
    _input.dispose();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    _focus.dispose();
    ChatApi.refreshUnread();
    super.dispose();
  }

  // ───────────────────────── داده ─────────────────────────

  Future<void> _loadInfo() async {
    try {
      final list = await ChatApi.conversations();
      final me = list.firstWhereOrNull(
        (c) => (c['conversation_id'] as num).toInt() == _cid,
      );
      if (me != null && mounted) {
        setState(() => _conv = me);
        if (_isGroup && _groupMembers.isEmpty) _loadGroupMembers();
        _clearPushes();
      }
    } catch (_) {}
  }

  void _absorbDates(Map<String, dynamic> data) {
    _todayJ = (data['today_jalali'] ?? _todayJ).toString();
    _yesterdayJ = (data['yesterday_jalali'] ?? _yesterdayJ).toString();
  }

  Future<void> _loadInitial() async {
    try {
      final data = await ChatApi.messages(_cid, limit: 40);
      _absorbDates(data);
      final list =
          (data['messages'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _hasMore = data['has_more'] == true;
        _loading = false;
      });
      if (_lastId > 0) ChatApi.markRead(_cid, upToId: _lastId);
      _clearPushes();
      _loadReceipts();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _poll() async {
    if (_loading || !mounted) return;
    try {
      // after_id: سرور همین پیام‌های تازه را «خوانده‌شده» هم ثبت می‌کند
      final data = await ChatApi.messages(_cid, afterId: _lastId, limit: 100);
      _absorbDates(data);
      final list = (data['messages'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (list.isEmpty || !mounted) return;
      final known = _messages.map((m) => m['id']).toSet();
      setState(() {
        _messages.addAll(list.where((m) => !known.contains(m['id'])));
        _messages.sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      });
      _clearPushes();
    } catch (_) {}
  }

  /// 🔧 طبق درخواست: پیامی که در گفتگو دیده شد، اعلانش هم از نوارِ گوشی برود.
  /// عنوان و متن باید عیناً مثلِ پوشِ api/chat/send.php ساخته شوند.
  Future<void> _clearPushes() async {
    if (!mounted || !await NotificationTray.hasActive() || !mounted) return;
    final group = (_conv['title'] ?? '').toString();
    await NotificationTray.cancelMatching([
      for (final m in _messages)
        if (m['is_own'] != true)
          ...() {
            final sender = (m['user_name'] ?? '').toString();
            final text = (m['message'] ?? '').toString();
            final body = text.isEmpty
                ? '📎 فایل'
                : String.fromCharCodes(text.runes.take(120));
            return [
              {'title': sender, 'message': body},
              {
                'title': _isGroup && group.isNotEmpty ? group : 'گروه',
                'message': '$sender: $body',
              },
              if (text.contains('@'))
                {
                  'title': 'منشن شدید در چت',
                  'message': '$sender شما را در یک پیام صدا زد',
                },
            ];
          }(),
    ]);
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMore || _messages.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final data = await ChatApi.messages(
        _cid,
        beforeId: (_messages.first['id'] as num).toInt(),
        limit: 40,
      );
      final list = (data['messages'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (!mounted) return;
      setState(() {
        final known = _messages.map((m) => m['id']).toSet();
        _messages.insertAll(0, list.where((m) => !known.contains(m['id'])));
        _messages.sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        _hasMore = data['has_more'] == true;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _loadReceipts() async {
    final r = await ChatApi.readReceipts(_cid);
    if (mounted && r.isNotEmpty) setState(() => _receipts = r);
  }

  void _onScroll() {
    // لیست برعکس است: بالای صفحه = انتهای اسکرول
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400)
      _loadOlder();
  }

  // ───────────────────────── اقدام‌ها ─────────────────────────

  Future<void> _pickFiles() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
        type: FileType.custom,
        allowedExtensions: ChatUpload.allowedExtensions,
      );
      if (res == null) return;
      final tooBig = res.files.where((f) => f.size > 20 * 1024 * 1024).length;
      final picked = res.files
          .where((f) => f.bytes != null && f.size <= 20 * 1024 * 1024)
          .map((f) => ChatUpload(f.name, f.bytes!))
          .toList();
      if (tooBig > 0)
        AppSnack.error('فایل بزرگ', 'حجم هر فایل حداکثر ۲۰ مگابایت است');
      if (picked.isEmpty) return;
      // 🔧 طبق درخواست (مثلِ تلگرام): بعد از انتخابِ عکس/فایل، پیش‌نمایش +
      // کادرِ «توضیحات» و دکمه‌ی ارسال
      await _showAttachCaptionSheet([..._files, ...picked]);
    } catch (_) {
      AppSnack.error('خطا', 'انتخاب فایل ناموفق بود');
    }
  }

  /// پیش‌نمایشِ پیوست‌ها + کادرِ توضیحات (کپشن)؛ «ارسال» = همان _send با
  /// توضیحات به‌عنوانِ متنِ پیام. انصراف → پیوست‌ها کنار گذاشته می‌شوند
  Future<void> _showAttachCaptionSheet(List<ChatUpload> files) async {
    final c = AppColors.of(context);
    final caption = TextEditingController(text: _input.text);
    final list = List.of(files);
    final send = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setS) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        toPersianDigits(
                          list.length == 1
                              ? (list.first.isImage
                                    ? 'ارسال عکس'
                                    : 'ارسال فایل')
                              : 'ارسال ${list.length} پیوست',
                        ),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: c.textStrong,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(ctx).height * 0.4,
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: list.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final f = list[i];
                            return Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: f.isImage
                                      ? Image.memory(
                                          f.bytes,
                                          width: 56,
                                          height: 56,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 56,
                                          height: 56,
                                          color: c.primary.withValues(
                                            alpha: 0.12,
                                          ),
                                          child: Icon(
                                            Icons.insert_drive_file_outlined,
                                            color: c.primary,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        f.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c.textStrong,
                                        ),
                                      ),
                                      Text(
                                        chatFileSize(f.bytes.length),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: c.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: c.textMuted,
                                  ),
                                  tooltip: 'حذف',
                                  onPressed: () {
                                    setS(() => list.removeAt(i));
                                    if (list.isEmpty) Navigator.pop(ctx, false);
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              cursorWidth: 3,
                              controller: caption,
                              autofocus: true,
                              minLines: 1,
                              maxLines: 4,
                              textInputAction: TextInputAction.newline,
                              style: TextStyle(
                                fontSize: 15,
                                color: c.textStrong,
                              ),
                              decoration: InputDecoration(
                                hintText: 'توضیحات (اختیاری)',
                                isDense: true,
                                filled: true,
                                fillColor: c.bgPage,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(22),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: c.primary,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.pop(ctx, true),
                              child: const Padding(
                                padding: EdgeInsets.all(11),
                                child: Icon(
                                  Icons.send_rounded,
                                  color: Colors.white,
                                  size: 20,
                                  textDirection: TextDirection.rtl,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (send == true && list.isNotEmpty) {
      setState(() {
        _files
          ..clear()
          ..addAll(list);
        _input.text = caption.text;
      });
      await _send();
    } else {
      // انصراف: پیوست‌ها کنار گذاشته می‌شوند؛ متنِ نوشته‌شده می‌ماند
      setState(() {
        _files.clear();
        _input.text = caption.text;
      });
    }
    caption.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (_editing != null) return _saveEdit(text);
    if (text.isEmpty && _files.isEmpty) return;
    final p = _Pending(
      DateTime.now().microsecondsSinceEpoch,
      text,
      _replyTo,
      List.of(_files),
    );
    setState(() {
      _pending.add(p);
      _input.clear();
      _files.clear();
      _replyTo = null;
    });
    _jumpToBottom();
    try {
      await ChatApi.send(
        _cid,
        text,
        replyToId: p.replyTo == null ? null : (p.replyTo!['id'] as num).toInt(),
        files: p.files,
      );
      await _poll();
    } catch (e) {
      AppSnack.error('ارسال نشد', e.toString());
      // متن برنگردد گم شود
      if (mounted && _input.text.isEmpty) _input.text = text;
    } finally {
      if (mounted) setState(() => _pending.remove(p));
    }
  }

  Future<void> _saveEdit(String text) async {
    final m = _editing!;
    if (text.isEmpty) return;
    if (text == (m['message'] ?? '').toString()) {
      setState(() => _editing = null);
      _input.clear();
      return;
    }
    setState(() => _sending = true);
    try {
      await ChatApi.edit((m['id'] as num).toInt(), text);
      setState(() {
        m['message'] = text;
        m['is_edited'] = true;
        _editing = null;
        _input.clear();
      });
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _startReply(Map<String, dynamic> m) {
    HapticFeedback.selectionClick();
    setState(() {
      _editing = null;
      _replyTo = m;
    });
    _focus.requestFocus();
  }

  void _startEdit(Map<String, dynamic> m) {
    setState(() {
      _replyTo = null;
      _files.clear();
      _editing = m;
      _input.text = (m['message'] ?? '').toString();
    });
    _focus.requestFocus();
  }

  Future<void> _delete(
    Map<String, dynamic> m, {
    required bool forEveryone,
  }) async {
    try {
      await ChatApi.delete((m['id'] as num).toInt(), forEveryone: forEveryone);
      setState(() => _messages.removeWhere((x) => x['id'] == m['id']));
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  void _jumpToBottom() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _openFile(Map a) => openChatAttachment(a);

  /// 🔧 طبق درخواست: منوی پیام مثلِ تلگرام — به‌جایِ bottom sheet، یک
  /// کارتِ شناور کنارِ همان نقطه‌ای که پیام لمس شد (ردیفِ واکنشِ سریع بالا،
  /// گزینه‌ها زیرش)، با پس‌زمینه‌ی کم‌رنگ؛ اگر جا نبود، بالایِ نقطه باز می‌شود
  void _showActions(Map<String, dynamic> m, [Rect? anchor, double? tapY]) {
    final own = m['is_own'] == true;
    final text = (m['message'] ?? '').toString();
    final c = AppColors.of(context);
    HapticFeedback.mediumImpact();

    final items =
        <({IconData icon, String label, VoidCallback onTap, bool danger})>[
          // 🔧 طبق درخواست: همان گزینه‌ها و ترتیبِ منوی وب (chatCtxMenu)
          if (text.isNotEmpty)
            (
              icon: Icons.checklist_rounded,
              label: 'تعریف کار',
              onTap: () => Get.to(
                () => CreateTaskPage(
                  userRole: (ApiClient.currentUser?['role'] ?? '').toString(),
                  currentUserId: ApiClient.currentUserId,
                  initialDescription: text,
                ),
              ),
              danger: false,
            ),
          (
            icon: Icons.reply_rounded,
            label: 'پاسخ',
            onTap: () => _startReply(m),
            danger: false,
          ),
          (
            icon: Icons.shortcut_rounded,
            label: 'هدایت',
            onTap: () => _forward(m),
            danger: false,
          ),
          if (text.isNotEmpty)
            (
              icon: Icons.copy_rounded,
              label: 'کپی',
              onTap: () {
                Clipboard.setData(ClipboardData(text: text));
                AppSnack.success('کپی شد', 'متن پیام کپی شد');
              },
              danger: false,
            ),
          if (_canPin)
            (_pinned != null && _pinned!['id'] == m['id'])
                ? (
                    icon: Icons.push_pin_outlined,
                    label: 'برداشتن سنجاق',
                    onTap: _unpin,
                    danger: false,
                  )
                : (
                    icon: Icons.push_pin_rounded,
                    label: 'سنجاق کردن',
                    onTap: () => _pinMessage(m),
                    danger: false,
                  ),
          if (own && text.isNotEmpty)
            (
              icon: Icons.edit_rounded,
              label: 'ویرایش',
              onTap: () => _startEdit(m),
              danger: false,
            ),
          // یک گزینه‌ی «حذف» که در دیالوگ می‌پرسد برای طرفِ مقابل/همه هم حذف شود یا نه
          (
            icon: Icons.delete_outline_rounded,
            label: 'حذف',
            onTap: () => _confirmDelete(m),
            danger: true,
          ),
        ];

    const menuW = 220.0;
    const itemH = 44.0;
    const reactH = 52.0;
    const gap = 8.0;
    final menuH = items.length * itemH + 12;

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'بستن',
      // تیرگی را خودمان (با سوراخی رویِ همان پیام) می‌کشیم — پایین‌تر
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 70),
      pageBuilder: (ctx, _, _) {
        final size = MediaQuery.sizeOf(ctx);
        final pad = MediaQuery.paddingOf(ctx);
        final totalH = reactH + gap + menuH;
        // 🔧 طبق درخواست: افقی همیشه وسطِ صفحه؛ عمودی وسطِ منو رویِ نقطه‌ی
        // لمس. بالا حداکثر تا زیرِ نوارِ نامِ مخاطب، پایین حداکثر تا بالای
        // کادرِ تایپ (اگر منو از این فاصله بلندتر بود، از بالا شروع می‌شود).
        Rect? boxRect(GlobalKey k) {
          final b = k.currentContext?.findRenderObject() as RenderBox?;
          if (b == null || !b.hasSize || !b.attached) return null;
          return b.localToGlobal(Offset.zero) & b.size;
        }

        final body = boxRect(_bodyKey);
        final area = boxRect(_msgAreaKey);
        final minTop = (body?.top ?? pad.top + kToolbarHeight) + 6;
        final bottomLimit = (area?.bottom ?? size.height - pad.bottom) - 6;
        final maxTop = math.max(minTop, bottomLimit - totalH);
        final left = (size.width - menuW) / 2;
        final centerY = tapY ?? anchor?.center.dy ?? size.height / 2;
        final top = (centerY - totalH / 2).clamp(minTop, maxTop);

        void run(VoidCallback f) {
          Navigator.pop(ctx);
          f();
        }

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Stack(
            children: [
              // 🔧 طبق درخواست: با اسکرولِ صفحه‌ی چت منو بسته می‌شود — کشیدنِ
              // انگشت منو را می‌بندد و همان کشیدن، فهرستِ پیام‌ها را هم جابه‌جا
              // می‌کند (فهرست reverse است: پایین کشیدن = پیام‌های قدیمی‌تر)
              // 🔧 طبق درخواست: پشتِ منو تیره، ولی خودِ پیامِ لمس‌شده روشن بماند
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _DimWithHolePainter(
                      color: Colors.black.withValues(alpha: 0.18),
                      // 🔧 طبق درخواست: فقط خودِ کادرِ پیام روشن می‌ماند (نه کلِ ردیف)
                      hole: anchor,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(ctx),
                  onVerticalDragStart: (_) => Navigator.pop(ctx),
                  onVerticalDragUpdate: (d) {
                    if (!_scroll.hasClients) return;
                    final p = _scroll.position;
                    _scroll.jumpTo(
                      (p.pixels + d.delta.dy).clamp(
                        p.minScrollExtent,
                        p.maxScrollExtent,
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: left,
                top: top,
                width: menuW,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ردیفِ واکنشِ سریع
                    GlassPopup(
                      radius: 26,
                      child: SizedBox(
                        height: reactH,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: ChatApi.quickReactions.map((e) {
                            final mine = ((m['reactions'] as List?) ?? []).any(
                              (r) =>
                                  r['emoji'] == e && r['reacted_by_me'] == true,
                            );
                            // 🔧 اصلاح: Expanded + FittedBox تا ۶ ایموجی در
                            // عرضِ ثابتِ منو جا شوند (قبلاً ۵٫۹ پیکسل سرریز داشت)
                            return Expanded(
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => run(() => _react(m, e)),
                                child: Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: mine
                                        ? c.primary.withValues(alpha: 0.15)
                                        : null,
                                  ),
                                  child: FittedBox(
                                    child: Text(
                                      e,
                                      style: const TextStyle(fontSize: 22),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(height: gap),
                    // گزینه‌ها
                    GlassPopup(
                      radius: 14,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            for (final it in items)
                              InkWell(
                                onTap: () => run(it.onTap),
                                child: SizedBox(
                                  height: itemH,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          it.icon,
                                          size: 20,
                                          color: it.danger
                                              ? Colors.red
                                              : c.textMuted,
                                        ),
                                        const SizedBox(width: 14),
                                        Text(
                                          it.label,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            color: it.danger
                                                ? Colors.red
                                                : c.textStrong,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(
            begin: 0.92,
            end: 1.0,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }

  /// دیالوگِ حذفِ پیام — اگر کاربر اجازه‌ی «حذف برای همه» دارد (فرستنده‌ی
  /// پیام، یا سازنده‌ی گروه)، با یک تیک می‌پرسد: در گفتگوی دونفره «برای
  /// {نام مخاطب} هم حذف شود؟» و در گروه «برای همه هم حذف شود؟» (پیش‌فرض
  /// روشن، مثلِ وب). وگرنه فقط «حذف برای من» را تأیید می‌گیرد.
  Future<void> _confirmDelete(Map<String, dynamic> m) async {
    final canEveryone = m['is_own'] == true || _conv['is_owner'] == true;
    final name = (_conv['title'] ?? '').toString();
    var forEveryone = canEveryone;
    final c = AppColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setS) => GlassDialog(
            child: AlertDialog(
              title: const Text('حذف پیام', style: TextStyle(fontSize: 16)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'آیا از حذف این پیام مطمئن هستید؟',
                    style: TextStyle(fontSize: 13.5, color: c.textStrong),
                  ),
                  if (canEveryone) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: forEveryone,
                      onChanged: (v) => setS(() => forEveryone = v ?? false),
                      title: Text(
                        _isGroup
                            ? 'برای همه هم حذف شود'
                            : 'برای $name هم حذف شود',
                        style: TextStyle(fontSize: 13, color: c.textStrong),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('انصراف'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('حذف'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) _delete(m, forEveryone: canEveryone && forEveryone);
  }

  // ───────────────────────── نما ─────────────────────────

  String _subtitle() {
    if (_isGroup) {
      if (_otherTyping) return 'کسی در حال نوشتن است…';
      return toPersianDigits('${_conv['member_count'] ?? ''} عضو');
    }
    if (_otherTyping || _conv['other_user_is_typing'] == true)
      return 'در حال نوشتن…';
    if (_conv['other_user_is_online'] == true) return 'آنلاین';
    return chatLastSeen(_conv['other_user_last_seen_at']?.toString());
  }

  // ───────────── منوی سه‌نقطه ─────────────

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    // 🔧 طبق درخواست: هم‌شکلِ منویِ پیام‌ها (_showActions) — ردیفِ ۴۴،
    // آیکنِ خاکستری، متنِ ۱۳٫۵
    final c = AppColors.of(context);
    return PopupMenuItem<String>(
      value: value,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Icon(icon, size: 20, color: danger ? Colors.red : c.textMuted),
          const SizedBox(width: 14),
          Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              color: danger ? Colors.red : c.textStrong,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(String v) async {
    switch (v) {
      case 'search':
        setState(() {
          _searching = true;
          _searchResults = [];
          _searchCtrl.clear();
        });
      case 'mute':
        try {
          final muted = await ChatApi.toggleMute(_cid);
          if (!mounted) return;
          setState(() => _conv['is_muted'] = muted);
          AppSnack.success(
            muted ? 'بی‌صدا شد' : 'باصدا شد',
            muted
                ? 'برای پیام‌های این گفتگو اعلان نمی‌آید'
                : 'اعلان پیام‌های این گفتگو دوباره فعال شد',
          );
        } catch (e) {
          AppSnack.error('خطا', e.toString());
        }
      case 'leave':
        await _leaveGroup();
    }
  }

  Future<void> _leaveGroup() async {
    final owner = _conv['is_owner'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: GlassDialog(
          child: AlertDialog(
            title: const Text('ترک گروه'),
            content: Text(
              owner
                  ? 'شما سازندهٔ این گروه هستید. اگر خارج شوید، گروه بدون سازنده می‌ماند و دیگر کسی نمی‌تواند اختیارات اعضا را تغییر دهد. ادامه می‌دهید؟'
                  : 'از این گروه خارج می‌شوید و دیگر پیام‌های آن را نمی‌بینید. ادامه می‌دهید؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('انصراف'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('ترک گروه'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ChatApi.leaveGroup(_cid);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  // ───────────── جستجو در گفتگو ─────────────

  void _closeSearch() {
    _searchDebounce?.cancel();
    setState(() {
      _searching = false;
      _searchResults = [];
      _searchCtrl.clear();
    });
  }

  void _onSearchChanged(String v) {
    _searchDebounce?.cancel();
    setState(() {});
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      final q = v.trim();
      if (q.length < 2) {
        if (mounted) setState(() => _searchResults = []);
        return;
      }
      setState(() => _searchLoading = true);
      try {
        final r = await ChatApi.searchMessages(_cid, q);
        if (mounted && _searchCtrl.text.trim() == q)
          setState(() => _searchResults = r);
      } catch (_) {
      } finally {
        if (mounted) setState(() => _searchLoading = false);
      }
    });
  }

  Widget _searchResultsView(AppColors c) {
    return GlassBar(
      child: Container(
        color: Colors.transparent,
        child: _searchLoading && _searchResults.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _searchResults.isEmpty
            ? Center(
                child: Text(
                  _searchCtrl.text.trim().length < 2
                      ? 'دست‌کم دو حرف بنویسید'
                      : 'پیامی پیدا نشد',
                  style: TextStyle(color: c.textMuted),
                ),
              )
            : ListView.separated(
                itemCount: _searchResults.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, indent: 16, color: c.borderSoft),
                itemBuilder: (_, i) {
                  final r = _searchResults[i];
                  return ListTile(
                    title: Text(
                      r['is_own'] == true
                          ? 'شما'
                          : (r['sender_name'] ?? '').toString(),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: c.textStrong,
                      ),
                    ),
                    subtitle: Text(
                      (r['snippet'] ?? '').toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      '${r['date_jalali'] ?? ''}\n${r['time_jalali'] ?? ''}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                    onTap: () {
                      final id = (r['message_id'] as num).toInt();
                      _closeSearch();
                      _jumpTo(id);
                    },
                  );
                },
              ),
      ),
    );
  }

  /// پرش به یک پیام: اگر بارگذاری نشده، پیام‌های اطرافش گرفته می‌شود؛ بعد اسکرول و هاله‌ی کوتاه
  Future<void> _jumpTo(int id) async {
    if (!_messages.any((m) => (m['id'] as num).toInt() == id)) {
      try {
        final data = await ChatApi.messagesAround(_cid, id);
        final list =
            (data['messages'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
              ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        if (!mounted) return;
        setState(() {
          _messages
            ..clear()
            ..addAll(list);
          _hasMore =
              true; // قدیمی‌ترها با اسکرول؛ تازه‌ترها با polling (after_id) پر می‌شوند
        });
      } catch (e) {
        AppSnack.error('خطا', e.toString());
        return;
      }
    }
    setState(() => _highlightId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _highlightId == id) setState(() => _highlightId = null);
    });
  }

  /// 🔧 طبق درخواست: لمسِ عنوان/عکسِ نوارِ بالا (گروه یا دونفره) → دراورِ
  /// اطلاعات، مثلِ تلگرام و دراورهایِ وب (ChatInfoDrawer)
  void _openInfo() {
    if (_searching) return;
    FocusScope.of(context).unfocus();
    _scaffoldKey.currentState?.openEndDrawer();
  }

  String _dayLabel(String j) {
    if (j == _todayJ) return 'امروز';
    if (j == _yesterdayJ) return 'دیروز';
    return j;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cc = ChatColors.of(context);
    final title = (_conv['title'] ?? '').toString();
    final sub = _subtitle();
    final live = sub == 'آنلاین' || sub.contains('در حال نوشتن');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(
        children: [
          // 🔧 طبق درخواست: سبکِ گلس‌مورفیسم با همان پس‌زمینه‌ی ثابتِ داشبورد
          const Positioned.fill(child: DashGlassBackground()),
          Scaffold(
            key: _scaffoldKey,
            backgroundColor: Colors.transparent,
            // در RTL، endDrawer از سمتِ چپ باز می‌شود — مثلِ دراورِ وب (inset-inline-end)
            endDrawer: ChatInfoDrawer(
              conversationId: _cid,
              conv: _conv,
              onChanged: () {
                _loadInfo();
                _poll();
              },
              onClosedConversation: () {
                if (mounted) Navigator.of(context).pop();
              },
            ),
            // دراور فقط با لمسِ نوارِ بالا باز شود، نه کشیدنِ لبه
            endDrawerEnableOpenDragGesture: false,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: const GlassBar(
                bottomEdge: true,
                child: SizedBox.expand(),
              ),
              titleSpacing: 0,
              leading: _searching
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _closeSearch,
                    )
                  : null,
              title: _searching
                  ? TextField(
                      cursorWidth: 3,
                      controller: _searchCtrl,
                      autofocus: true,
                      onChanged: _onSearchChanged,
                      decoration: const InputDecoration(
                        hintText: 'جستجو در این گفتگو…',
                        border: InputBorder.none,
                      ),
                    )
                  : GestureDetector(
                      onTap: _openInfo,
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        children: [
                          ChatAvatar(
                            name: title,
                            imageUrl: _conv['avatar_url']?.toString(),
                            colorSeed: _conv['other_user_id'] ?? _cid,
                            isGroup: _isGroup,
                            size: 40,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: c.textStrong,
                                  ),
                                ),
                                Text(
                                  sub,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: live ? c.primary : c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
              actions: [
                // منوی سه‌نقطه: جستجو، بی‌صدا/باصدا، ترک گروه (فقط گروه — هر عضوی، مثلِ وب)
                // 🔧 طبق درخواست: لبه‌ی بالای منو دقیقاً از زیرِ نوارِ بالا — با
                // PopupMenuButton (حتی با offset) کمی رویِ نوار می‌افتاد؛ حالا جای
                // منو مستقیم حساب می‌شود: بالا = پایینِ نوار، راست/چپ = خودِ دکمه
                Builder(
                  builder: (bctx) => IconButton(
                    icon: const Icon(Icons.more_vert_rounded),
                    tooltip: 'گزینه‌های بیشتر',
                    onPressed: () async {
                      final box = bctx.findRenderObject() as RenderBox;
                      final overlay =
                          Overlay.of(bctx).context.findRenderObject()
                              as RenderBox;
                      final btn = box.localToGlobal(
                        Offset.zero,
                        ancestor: overlay,
                      );
                      final barBottom =
                          MediaQuery.paddingOf(context).top + kToolbarHeight;
                      final v = await showMenu<String>(
                        color: glassMenuColor(context),
                        surfaceTintColor: Colors.transparent,
                        shape: glassMenuShape(context),
                        context: bctx,

                        // 🔧 طبق درخواست: ظاهرِ منو مثلِ منویِ پیام‌ها در چت
                        elevation: 6,
                        shadowColor: Colors.black26,

                        constraints: const BoxConstraints(
                          minWidth: 220,
                          maxWidth: 220,
                        ),
                        menuPadding: const EdgeInsets.symmetric(vertical: 6),
                        position: RelativeRect.fromLTRB(
                          btn.dx,
                          barBottom,
                          overlay.size.width - btn.dx - box.size.width,
                          0,
                        ),
                        items: [
                          _menuItem('search', Icons.search_rounded, 'جستجو'),
                          _conv['is_muted'] == true
                              ? _menuItem(
                                  'mute',
                                  Icons.volume_up_rounded,
                                  'باصدا کردن',
                                )
                              : _menuItem(
                                  'mute',
                                  Icons.volume_off_rounded,
                                  'بی‌صدا کردن',
                                ),
                          if (_isGroup)
                            _menuItem(
                              'leave',
                              Icons.logout_rounded,
                              'ترک گروه',
                              danger: true,
                            ),
                        ],
                      );
                      if (v != null) _onMenu(v);
                    },
                  ),
                ),
              ],
            ),
            body: BackdropGroup(
              child: Column(
                key: _bodyKey,
                children: [
                  if (_pinned != null && !_searching) _pinnedBar(c),
                  Expanded(
                    child: Stack(
                      key: _msgAreaKey,
                      children: [
                        _messagesView(c, cc),
                        if (_searching && _searchCtrl.text.trim().isNotEmpty)
                          _searchResultsView(c),
                      ],
                    ),
                  ),
                  if (!_searching && _mentionOptions.isNotEmpty)
                    _mentionList(c),
                  if (!_searching) _composer(c, cc),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _messagesView(AppColors c, ChatColors cc) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: c.textMuted)),
            TextButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _loadInitial();
              },
              child: const Text('تلاش دوباره'),
            ),
          ],
        ),
      );
    }

    // ترتیبِ زمانی با جداکننده‌ی تاریخ؛ بعد برعکس برای ListView(reverse)
    final entries = <Object>[];
    String? lastDay;
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      final day = (m['date_jalali'] ?? '').toString();
      if (day != lastDay) {
        entries.add(_DaySep(_dayLabel(day)));
        lastDay = day;
      }
      entries.add(m);
    }
    entries.addAll(_pending);
    final items = entries.reversed.toList();

    if (items.isEmpty) {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: cc.dateChip,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'هنوز پیامی نیست. اولین پیام را بفرستید 👋',
            style: TextStyle(color: cc.dateChipText),
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      // پیام‌های بیشتری ساخته بمانند تا پرش به نتیجه‌ی جستجو پیدایشان کند
      cacheExtent: 4000,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      itemCount: items.length + (_hasMore ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == items.length) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final e = items[i];
        if (e is _DaySep) return _dayChip(cc, e.label);
        if (e is _Pending) return _pendingBubble(c, cc, e);
        final m = e as Map<String, dynamic>;
        // آواتار فقط برای آخرین پیامِ یک «دنباله» از همان فرستنده (مثلِ تلگرام)
        final newer = i > 0 ? items[i - 1] : null;
        final lastOfRun =
            newer is! Map<String, dynamic> || newer['user_id'] != m['user_id'];
        return _messageRow(c, cc, m, lastOfRun);
      },
    );
  }

  Widget _dayChip(ChatColors cc, String label) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: cc.dateChip,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        toPersianDigits(label),
        style: TextStyle(
          color: cc.dateChipText,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  /// 🔧 طبق درخواست: نگه‌داشتنِ پیام → علامت‌هایِ انتخابِ متن رویِ خودِ
  /// پیام (کلِ متن انتخاب می‌شود؛ با کشیدنِ دستگیره‌ها هر بخشی را انتخاب کنید
  /// و از نوارِ سیستم کپی کنید). پیامِ بدونِ متن → همان منو.
  void _startInlineSelect(Map<String, dynamic> m) {
    final text = (m['message'] ?? '').toString();
    if (text.trim().isEmpty) {
      _showActions(m);
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _selectId = (m['id'] as num).toInt());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _selFocus.requestFocus();
      _selArming = true;
      _selKey.currentState?.selectableRegion.selectAll(
        SelectionChangedCause.toolbar,
      );
      _selArming = false;
    });
  }

  void _endInlineSelect() {
    if (_selectId == null || !mounted) return;
    setState(() => _selectId = null);
  }

  // ignore: unused_element
  void _copyMessageText(Map<String, dynamic> m) {
    final text = (m['message'] ?? '').toString();
    if (text.trim().isEmpty) {
      // پیامِ بدونِ متن (فقط فایل) — چیزی برای کپی نیست؛ همان منو
      _showActions(m);
      return;
    }
    HapticFeedback.mediumImpact();
    _showSelectText(text);
  }

  /// 🔧 طبق درخواست: نگه‌داشتنِ پیام دیگر کلِ متن را کپی نمی‌کند؛ این شیت
  /// متن را انتخاب‌پذیر نشان می‌دهد تا هر بخشی از آن انتخاب و کپی شود
  /// (نوارِ «کپی / انتخاب همه»ِ خودِ سیستم)، به‌علاوه‌ی دکمه‌ی «کپی همه»
  void _showSelectText(String text) {
    final c = AppColors.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.75,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.borderSoft,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.text_fields_rounded,
                          color: c.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'انتخاب متن',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: c.textStrong,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(Icons.close_rounded, color: c.textMuted),
                          tooltip: 'بستن',
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    child: Text(
                      'برای انتخابِ بخشی از متن، روی آن انگشت را نگه دارید و بکشید.',
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ),
                  Flexible(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: glassFieldFill(context),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: glassFieldBorder(context)),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(14),
                        child: SelectableText(
                          text,
                          cursorWidth: 3,
                          selectionColor: c.primary.withValues(alpha: 0.3),
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.8,
                            color: c.textStrong,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: SizedBox(
                      height: 44,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: text));
                          Navigator.pop(ctx);
                          AppSnack.success('کپی شد', 'کلِ متنِ پیام کپی شد');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text(
                          'کپی همه',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _messageRow(
    AppColors c,
    ChatColors cc,
    Map<String, dynamic> m,
    bool lastOfRun,
  ) {
    if (m['type'] == 'system') {
      return _dayChip(cc, (m['message'] ?? '').toString());
    }
    final own = m['is_own'] == true;
    final showAvatar = _isGroup && !own;
    final bubble = _SwipeToReply(
      onReply: () => _startReply(m),
      // 🔧 طبق درخواست: لمس → منوی پیام؛ نگه‌داشتن → کپیِ متن
      // (لمس روی فایل/عکس/واکنش/نقلِ‌قول همچنان کارِ خودش را می‌کند)
      child: Builder(
        builder: (bctx) => GestureDetector(
          // onTapUp: هم مستطیلِ حباب (برای روشن ماندنِ خودِ پیام) و هم
          // نقطه‌ی لمس (وسطِ عمودیِ منو همان‌جا می‌افتد)
          onTapUp: (d) {
            // در حالتِ انتخابِ متن، لمس فقط انتخاب را می‌بندد
            if (_selectId != null) {
              _endInlineSelect();
              return;
            }
            final box = bctx.findRenderObject() as RenderBox?;
            _showActions(
              m,
              box == null || !box.hasSize
                  ? null
                  : box.localToGlobal(Offset.zero) & box.size,
              d.globalPosition.dy,
            );
          },
          onLongPress: () => _startInlineSelect(m),
          child: _bubble(c, cc, m, own, lastOfRun),
        ),
      ),
    );
    final id = (m['id'] as num).toInt();
    return AnimatedContainer(
      key: _keys.putIfAbsent(id, () => GlobalKey()),
      duration: const Duration(milliseconds: 400),
      // هاله‌ی سرتاسری وقتی از نتیجه‌ی جستجو به این پیام پریدیم (مثلِ وب)
      color: _highlightId == id
          ? AppColors.of(context).primary.withValues(alpha: 0.18)
          : Colors.transparent,
      padding: EdgeInsets.only(bottom: lastOfRun ? 6 : 2),
      child: Row(
        mainAxisAlignment: own
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(child: bubble),
          if (showAvatar) ...[
            const SizedBox(width: 6),
            lastOfRun
                // 🔧 طبق درخواست (مثلِ openMemberDirectChatFromMsgِ وب): لمسِ
                // عکسِ فرستنده → گفتگوی دونفره با او
                ? GestureDetector(
                    onTap: () => _openDirectWithSender(m),
                    child: ChatAvatar(
                      name: (m['user_name'] ?? '').toString(),
                      imageUrl: m['user_avatar_url']?.toString(),
                      colorSeed: m['user_id'],
                      size: 34,
                    ),
                  )
                : const SizedBox(width: 34),
          ],
        ],
      ),
    );
  }

  /// گفتگوی دونفره با فرستنده‌ی یک پیامِ گروهی (start.php همان گفتگوی
  /// موجود را برمی‌گرداند یا تازه می‌سازد)
  Future<void> _openDirectWithSender(Map<String, dynamic> m) async {
    final uid = int.tryParse('${m['user_id'] ?? ''}');
    if (uid == null || uid == ApiClient.currentUserId) return;
    try {
      final id = await ChatApi.start(uid);
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatConversationPage(
            conversationId: id,
            initial: {
              'conversation_id': id,
              'type': 'direct',
              'title': m['user_name'],
              'avatar_url': m['user_avatar_url'],
              'other_user_id': uid,
            },
          ),
        ),
      );
    } catch (e) {
      AppSnack.error('خطا', e.toString());
    }
  }

  Widget _bubble(
    AppColors c,
    ChatColors cc,
    Map<String, dynamic> m,
    bool own,
    bool lastOfRun,
  ) {
    final maxW = MediaQuery.sizeOf(context).width * 0.78;
    final text = (m['message'] ?? '').toString();
    final atts = (m['attachments'] as List? ?? []).cast<Map>();
    final images = atts.where((a) => a['is_image'] == true).toList();
    final files = atts.where((a) => a['is_image'] != true).toList();
    final reply = m['reply_to'] as Map?;
    final fwd = m['forwarded_from'];
    final meta = own ? cc.ownMeta : cc.otherMeta;
    const r = Radius.circular(16);
    const tail = Radius.circular(4);

    return Container(
      constraints: BoxConstraints(maxWidth: maxW),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
      decoration: BoxDecoration(
        color: own ? cc.ownBubble : cc.otherBubble,
        borderRadius: BorderRadiusDirectional.only(
          topStart: r,
          topEnd: r,
          bottomStart: own && lastOfRun ? tail : r,
          bottomEnd: !own && lastOfRun ? tail : r,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isGroup && !own)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                (m['user_name'] ?? '').toString(),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: chatPersonColor(m['user_id']),
                ),
              ),
            ),
          if (fwd != null && fwd.toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                'هدایت‌شده از $fwd',
                style: TextStyle(
                  fontSize: 12,
                  color: cc.link,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          if (reply != null) _replyQuote(cc, reply, own),
          ...images.map((a) => _imageAttachment(a)),
          ...files.map((a) => _fileAttachment(c, cc, a, own)),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: (m['id'] as num).toInt() == _selectId
                  ? SelectionArea(
                      key: _selKey,
                      focusNode: _selFocus,
                      onSelectionChanged: (v) {
                        // انتخاب پاک شد (لمسِ بیرون / کپی) → خروج از حالتِ انتخاب
                        if (_selArming) return;
                        if (v == null || v.plainText.isEmpty)
                          _endInlineSelect();
                      },
                      child: _messageText(cc, text),
                    )
                  : _messageText(cc, text),
            ),
          if (((m['reactions'] as List?) ?? []).isNotEmpty)
            _reactionChips(c, cc, m, own),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m['is_edited'] == true)
                Text(
                  'ویرایش‌شده  ',
                  style: TextStyle(fontSize: 10.5, color: meta),
                ),
              Text(
                chatTime(m['created_at']?.toString()),
                style: TextStyle(fontSize: 11, color: meta),
              ),
              if (own) ...[const SizedBox(width: 3), _ticks(cc, m)],
            ],
          ),
        ],
      ),
    );
  }

  /// تراشه‌های واکنش زیرِ متن (ایموجی + تعداد)؛ لمس = تاگلِ همان ایموجی
  Widget _reactionChips(
    AppColors c,
    ChatColors cc,
    Map<String, dynamic> m,
    bool own,
  ) {
    final list = ((m['reactions'] as List?) ?? []).cast<Map>();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: list.map((r) {
          final mine = r['reacted_by_me'] == true;
          return GestureDetector(
            onTap: () => _react(m, r['emoji'].toString()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: mine
                    ? (own ? cc.ownMeta : c.primary)
                    : (own ? cc.ownMeta : c.primary).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '${r['emoji']} ${toPersianDigits('${r['count']}')}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: mine ? Colors.white : cc.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// نوارِ پیامِ سنجاق‌شده بالای گفتگو — لمس: پرش به پیام؛ × فقط برای کسی که اجازه دارد
  Widget _pinnedBar(AppColors c) {
    final p = _pinned!;
    final snippet = (p['snippet'] ?? '').toString();
    return GlassBar(
      bottomEdge: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _jumpTo((p['id'] as num).toInt()),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.borderSoft)),
            ),
            child: Row(
              children: [
                Container(width: 3, height: 34, color: c.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'پیام سنجاق‌شده',
                        style: TextStyle(
                          color: c.primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                      Text(
                        snippet.isEmpty ? '📎 فایل' : snippet,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.textStrong),
                      ),
                    ],
                  ),
                ),
                if (_canPin)
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: c.textMuted,
                    ),
                    tooltip: 'برداشتن سنجاق',
                    onPressed: _unpin,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      Icons.push_pin_rounded,
                      size: 18,
                      color: c.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// پیشنهادِ منشن بالای کادرِ نوشتن
  Widget _mentionList(AppColors c) {
    return GlassBar(
      topEdge: true,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 220),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: _mentionOptions
              .map(
                (m) => ListTile(
                  dense: true,
                  leading: ChatAvatar(
                    name: (m['full_name'] ?? '').toString(),
                    imageUrl: m['avatar_url']?.toString(),
                    colorSeed: m['id'],
                    size: 32,
                  ),
                  title: Text((m['full_name'] ?? '').toString()),
                  onTap: () => _applyMention(m),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _ticks(ChatColors cc, Map<String, dynamic> m) {
    final id = (m['id'] as num).toInt();
    final seen = _receipts.values.where((v) => v >= id).length;
    if (seen == 0) return Icon(Icons.done_rounded, size: 15, color: cc.ownMeta);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.done_all_rounded, size: 15, color: cc.readTick),
        if (_isGroup && seen > 1)
          Text(
            toPersianDigits('$seen'),
            style: TextStyle(fontSize: 10, color: cc.readTick),
          ),
      ],
    );
  }

  Widget _replyQuote(ChatColors cc, Map reply, bool own) {
    final name = (reply['user_name'] ?? '').toString();
    final deleted = reply['is_deleted'] == true;
    final snippet = deleted
        ? 'پیام حذف شده'
        : ((reply['snippet'] ?? '').toString().isEmpty
              ? '📎 فایل'
              : reply['snippet'].toString());
    final color = chatPersonColor(name);
    final replyId = int.tryParse(reply['id']?.toString() ?? '');
    // لمسِ نقلِ‌قول → رفتن به پیامِ اصلی (نه منوی پیام؛ GestureDetectorِ داخلی
    // لمس را می‌گیرد و به onTapِ حباب نمی‌رسد)
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (replyId != null && !deleted) _jumpTo(replyId);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: BorderDirectional(start: BorderSide(color: color, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              snippet,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: cc.text.withValues(alpha: 0.75),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageAttachment(Map a) {
    final url = ChatApi.fileUrl((a['id'] as num).toInt(), view: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: GestureDetector(
        onTap: () => Get.to(() => _ImageViewer(url: url, headers: _headers)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260, minWidth: 120),
            child: _headers.isEmpty
                ? const SizedBox(width: 200, height: 150)
                : Image.network(
                    url,
                    headers: _headers,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 200,
                      height: 120,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                    loadingBuilder: (_, child, p) => p == null
                        ? child
                        : const SizedBox(
                            width: 200,
                            height: 150,
                            child: Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _fileAttachment(AppColors c, ChatColors cc, Map a, bool own) {
    final name = (a['original_name'] ?? 'فایل').toString();
    return InkWell(
      onTap: () => _openFile(a),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 21,
              backgroundColor: own ? cc.ownMeta : c.primary,
              child: const Icon(
                Icons.insert_drive_file_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: cc.text,
                    ),
                  ),
                  Text(
                    chatFileSize((a['file_size'] as num? ?? 0).toInt()),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: own ? cc.ownMeta : cc.otherMeta,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pendingBubble(AppColors c, ChatColors cc, _Pending p) {
    final maxW = MediaQuery.sizeOf(context).width * 0.78;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
            decoration: BoxDecoration(
              color: cc.ownBubble.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (p.replyTo != null)
                  _replyQuote(cc, {
                    'user_name': p.replyTo!['user_name'],
                    'snippet': p.replyTo!['message'],
                  }, true),
                ...p.files.map(
                  (f) => Text(
                    '📎 ${f.name}',
                    style: TextStyle(color: cc.text, fontSize: 13),
                  ),
                ),
                if (p.text.isNotEmpty)
                  Text(
                    p.text,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: cc.text,
                    ),
                  ),
                Icon(Icons.schedule_rounded, size: 13, color: cc.ownMeta),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _composer(AppColors c, ChatColors cc) {
    final ref = _editing ?? _replyTo;
    final hasContent = _input.text.trim().isNotEmpty || _files.isNotEmpty;
    return GlassBar(
      topEdge: true,
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ref != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 12, 0),
                  child: Row(
                    children: [
                      Icon(
                        _editing != null
                            ? Icons.edit_rounded
                            : Icons.reply_rounded,
                        color: c.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _editing != null
                                  ? 'ویرایش پیام'
                                  : 'پاسخ به ${ref['user_name'] ?? ''}',
                              style: TextStyle(
                                color: c.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              (ref['message'] ?? '').toString().isEmpty
                                  ? '📎 فایل'
                                  : ref['message'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textMuted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: c.textMuted),
                        onPressed: () => setState(() {
                          if (_editing != null) _input.clear();
                          _editing = null;
                          _replyTo = null;
                        }),
                      ),
                    ],
                  ),
                ),
              if (_files.isNotEmpty)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    children: _files
                        .map(
                          (f) => Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: InputChip(
                              avatar: Icon(
                                f.isImage
                                    ? Icons.image_outlined
                                    : Icons.insert_drive_file_outlined,
                                size: 16,
                              ),
                              // 🔧 اصلاح: نامِ طولانی از کادر بیرون می‌زد — در
                              // ListViewِ افقی عرض محدود نیست، پس ellipsis کار
                              // نمی‌کرد؛ حالا حداکثر ۶۰٪ عرضِ صفحه، یک خط، با «…»
                              label: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width * 0.6,
                                ),
                                child: Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                              onDeleted: () => setState(() => _files.remove(f)),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 6, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  // 🔧 طبق درخواست: جای «ارسال» و «پیوست» جابه‌جا شد — ارسال
                  // سمتِ راست (اولِ ردیف در RTL)، پیوست سمتِ چپ
                  children: [
                    const SizedBox(width: 2),
                    AnimatedScale(
                      scale: hasContent ? 1 : 0.85,
                      duration: const Duration(milliseconds: 150),
                      child: Material(
                        // 🔧 طبق درخواست: همیشه بنفش (قبلاً تا متنی نبود خاکستری بود)
                        color: c.primary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: hasContent && !_sending ? _send : null,
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: _sending
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    _editing != null
                                        ? Icons.check_rounded
                                        : Icons.send_rounded,
                                    color: Colors.white,
                                    size: 20,
                                    // در RTL هم فلش رو به جلو (سمت چپ)
                                    textDirection: TextDirection.rtl,
                                  ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        cursorWidth: 3,
                        controller: _input,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        style: TextStyle(fontSize: 15, color: c.textStrong),
                        decoration: InputDecoration(
                          hintText: 'پیام',
                          isDense: true,
                          filled: true,
                          fillColor: glassFieldFill(context),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    if (_editing == null)
                      IconButton(
                        icon: Icon(
                          Icons.attach_file_rounded,
                          color: c.textMuted,
                        ),
                        onPressed: _pickFiles,
                        tooltip: 'پیوست فایل',
                      )
                    else
                      const SizedBox(width: 6),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySep {
  final String label;
  _DaySep(this.label);
}

/// کشیدنِ افقیِ حباب برای «پاسخ» (مثلِ تلگرام)
class _SwipeToReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;
  const _SwipeToReply({required this.child, required this.onReply});

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  double _dx = 0;
  bool _fired = false;
  static const _threshold = 64.0;

  @override
  Widget build(BuildContext context) {
    final progress = (_dx.abs() / _threshold).clamp(0.0, 1.0);
    return GestureDetector(
      onHorizontalDragUpdate: (d) => setState(() {
        _dx = (_dx + d.delta.dx).clamp(-90.0, 90.0);
        if (!_fired && _dx.abs() >= _threshold) {
          _fired = true;
          HapticFeedback.lightImpact();
        }
      }),
      onHorizontalDragEnd: (_) {
        if (_fired) widget.onReply();
        setState(() {
          _dx = 0;
          _fired = false;
        });
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_dx != 0)
            Positioned(
              left: _dx < 0 ? null : 0,
              right: _dx < 0 ? 0 : null,
              child: Opacity(
                opacity: progress,
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: Colors.black26,
                  child: const Icon(
                    Icons.reply_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// نمایشِ تمام‌صفحه‌ی عکس با بزرگ‌نمایی
class _ImageViewer extends StatelessWidget {
  final String url;
  final Map<String, String> headers;
  const _ImageViewer({required this.url, required this.headers});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        // 🔧 طبق درخواست: اشتراک‌گذاریِ عکس با منویِ اشتراکِ گوشی
        actions: [
          if (ShareService.supported)
            IconButton(
              icon: const Icon(Icons.share_rounded),
              tooltip: 'اشتراک‌گذاری',
              onPressed: () => ShareService.shareNetworkImage(url, headers),
            ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.network(url, headers: headers),
        ),
      ),
    );
  }
}

/// لایه‌ی تیره‌ی پشتِ منوی پیام، با یک سوراخ رویِ ردیفِ پیامِ لمس‌شده
class _DimWithHolePainter extends CustomPainter {
  const _DimWithHolePainter({required this.color, this.hole});

  final Color color;
  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    // گوشه‌ها گرد، هم‌اندازه‌ی حبابِ پیام
    if (hole != null) {
      path.addRRect(RRect.fromRectAndRadius(hole!, const Radius.circular(16)));
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DimWithHolePainter old) =>
      old.color != color || old.hole != hole;
}
