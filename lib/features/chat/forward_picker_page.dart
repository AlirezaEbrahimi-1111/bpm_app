import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/persian_number.dart';
import '../../core/utils/task_search.dart';
import 'chat_api.dart';
import 'chat_widgets.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/app_snack.dart';

/// نتیجه‌ی «هدایت به…»: گفتگوهای انتخاب‌شده + متنی که کاربر پایینِ صفحه نوشته
/// (بعد از پیامِ هدایت‌شده، جدا فرستاده می‌شود؛ خالی = هیچ)
class ForwardResult {
  const ForwardResult(this.targets, this.text);
  final List<Map<String, dynamic>> targets;
  final String text;
}

/// «هدایت به…» — انتخابِ یک یا چند گفتگو (api/chat/forward-message.php برای هر کدام).
/// 🔧 طبق درخواست (مثلِ تلگرام): کادرِ «پیامت را بنویس» از همان اول پایینِ صفحه
/// است و دکمه‌ی ارسالش تعدادِ انتخاب‌شده‌ها را نشان می‌دهد.
/// خروجی: [ForwardResult]، یا null.
class ForwardPickerPage extends StatefulWidget {
  const ForwardPickerPage({super.key, this.title = 'هدایت به…', this.preview});

  /// عنوانِ پیش از انتخاب (اشتراکِ ورودی: «ارسال به…»)
  final String title;

  /// خلاصه‌ی چیزی که فرستاده می‌شود (اشتراکِ ورودی) — زیرِ عنوان
  final String? preview;

  @override
  State<ForwardPickerPage> createState() => _ForwardPickerPageState();
}

class _ForwardPickerPageState extends State<ForwardPickerPage> {
  List<Map<String, dynamic>> _all = [];
  final Map<int, Map<String, dynamic>> _selected = {};
  String _q = '';
  bool _loading = true;
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_selected.isEmpty) {
      AppSnack.warning('هدایت', 'اول یک گفتگو انتخاب کنید');
      return;
    }
    Navigator.pop(
      context,
      ForwardResult(_selected.values.toList(), _text.text.trim()),
    );
  }

  @override
  void initState() {
    super.initState();
    ChatApi.conversations()
        .then((l) {
          if (mounted) {
            setState(() {
              _all = l;
              _loading = false;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => _loading = false);
        });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final items = _q.trim().isEmpty
        ? _all
        : rankBySearch<Map<String, dynamic>>(
            _all.where(
              (x) => searchMatches(_q, [(x['title'] ?? '').toString()]),
            ),
            _q,
            (x) => [(x['title'] ?? '').toString()],
          );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(
        children: [
          // 🔧 طبق درخواست: گلس‌مورفیسم با همان پس‌زمینه‌ی ثابتِ داشبورد
          const Positioned.fill(child: DashGlassBackground()),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: Text(
                _selected.isEmpty
                    ? widget.title
                    : toPersianDigits('${_selected.length} گفتگو انتخاب شده'),
              ),
              bottom: widget.preview == null || widget.preview!.isEmpty
                  ? null
                  : PreferredSize(
                      preferredSize: const Size.fromHeight(26),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            widget.preview!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            body: BackdropGroup(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      cursorWidth: 3,
                      onChanged: (v) => setState(() => _q = v),
                      decoration: InputDecoration(
                        hintText: 'جستجو',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: glassFieldFill(context),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide(
                            color: glassFieldBorder(context),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide(
                            color: glassFieldBorder(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GlassBox(
                      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      radius: 22,
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 8),
                              itemCount: items.length,
                              itemBuilder: (_, i) {
                                final x = items[i];
                                final id = (x['conversation_id'] as num)
                                    .toInt();
                                final sel = _selected.containsKey(id);
                                final isGroup = chatIsGroup(x);
                                return ListTile(
                                  onTap: () => setState(
                                    () => sel
                                        ? _selected.remove(id)
                                        : _selected[id] = x,
                                  ),
                                  leading: ChatAvatar(
                                    name: (x['title'] ?? '').toString(),
                                    imageUrl: x['avatar_url']?.toString(),
                                    colorSeed: x['other_user_id'] ?? id,
                                    isGroup: isGroup,
                                    saved: chatIsSaved(x),
                                    size: 46,
                                  ),
                                  title: Text(
                                    (x['title'] ?? '').toString(),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: c.textStrong,
                                    ),
                                  ),
                                  subtitle: isGroup
                                      ? Text(
                                          toPersianDigits(
                                            '${x['member_count'] ?? ''} عضو',
                                          ),
                                          style: TextStyle(
                                            color: c.textMuted,
                                            fontSize: 12.5,
                                          ),
                                        )
                                      : null,
                                  trailing: Icon(
                                    sel
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: sel ? c.primary : c.textMuted,
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                  _composer(c),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// کادرِ پایین: ارسال (با تعدادِ انتخاب‌شده‌ها)، متن، و شکلک که صفحه‌کلید را
  /// باز می‌کند تا از شکلک‌هایِ خودِ صفحه‌کلید انتخاب شود
  Widget _composer(AppColors c) {
    final count = _selected.length;
    return GlassBar(
      topEdge: true,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Badge(
                isLabelVisible: count > 0,
                label: Text(toPersianDigits('$count')),
                backgroundColor: c.danger,
                alignment: AlignmentDirectional.topEnd,
                offset: const Offset(4, -4),
                child: Material(
                  color: count > 0
                      ? c.primary
                      : c.primary.withValues(alpha: 0.5),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _submit,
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
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  cursorWidth: 3,
                  controller: _text,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.newline,
                  style: TextStyle(fontSize: 15, color: c.textStrong),
                  decoration: InputDecoration(
                    hintText: 'پیامت را بنویس',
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
              IconButton(
                tooltip: 'شکلک',
                icon: Icon(
                  Icons.sentiment_satisfied_alt_rounded,
                  color: c.textMuted,
                ),
                onPressed: () {
                  _focus.requestFocus();
                  SystemChannels.textInput.invokeMethod('TextInput.show');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
