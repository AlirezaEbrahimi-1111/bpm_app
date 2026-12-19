import 'package:flutter/material.dart';

import '../../core/share/share_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart';

/// نمایشِ تمام‌صفحه‌ی عکسِ چت با بزرگ‌نمایی و منوی سه‌نقطه — مشترکِ صفحه‌ی
/// گفتگو و «اطلاعات مخاطب/گروه».
class ChatImageViewer extends StatefulWidget {
  final String url;
  final Map<String, String> headers;

  /// بعد از بسته‌شدنِ عکس، گفتگو روی پیامِ همین عکس برود
  final VoidCallback? onShowInChat;

  /// تأیید می‌گیرد و حذف می‌کند؛ true یعنی پیام حذف شد و عکس باید بسته شود
  final Future<bool> Function(BuildContext context)? onDelete;

  const ChatImageViewer({
    super.key,
    required this.url,
    required this.headers,
    this.onShowInChat,
    this.onDelete,
  });

  @override
  State<ChatImageViewer> createState() => _ChatImageViewerState();
}

class _ChatImageViewerState extends State<ChatImageViewer> {
  bool _busy = false;

  Future<void> _onSelected(String v) async {
    if (v == 'show') {
      Navigator.of(context).pop();
      widget.onShowInChat?.call();
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    var deleted = false;
    switch (v) {
      case 'save':
        await ShareService.saveNetworkImage(widget.url, widget.headers);
      case 'share':
        await ShareService.shareNetworkImage(widget.url, widget.headers);
      case 'delete':
        deleted = await widget.onDelete?.call(context) ?? false;
    }
    if (!mounted) return;
    if (deleted) {
      Navigator.of(context).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  PopupMenuItem<String> _item(
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    // هم‌شکلِ منوی پیام‌ها و منوی سه‌نقطه‌ی گفتگو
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          actions: [
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              )
            else
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded),
                tooltip: 'گزینه‌های بیشتر',
                position: PopupMenuPosition.under,
                color: glassMenuColor(context),
                surfaceTintColor: Colors.transparent,
                shape: glassMenuShape(context),
                elevation: 6,
                constraints: const BoxConstraints(minWidth: 200),
                onSelected: _onSelected,
                itemBuilder: (_) => [
                  if (ShareService.supported)
                    _item('save', Icons.download_rounded, 'ذخیره در گالری'),
                  if (widget.onShowInChat != null)
                    _item(
                      'show',
                      Icons.chat_bubble_outline_rounded,
                      'نمایش در گفتگو',
                    ),
                  if (ShareService.supported)
                    _item('share', Icons.share_rounded, 'اشتراک‌گذاری'),
                  if (widget.onDelete != null)
                    _item(
                      'delete',
                      Icons.delete_outline_rounded,
                      'حذف',
                      danger: true,
                    ),
                ],
              ),
          ],
        ),
        body: Center(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.network(widget.url, headers: widget.headers),
          ),
        ),
      ),
    );
  }
}
