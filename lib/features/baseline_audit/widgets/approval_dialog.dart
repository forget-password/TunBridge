import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/audit_models.dart';

class ApprovalReviewDialog extends StatefulWidget {
  const ApprovalReviewDialog({
    super.key,
    required this.plan,
    required this.onApproved,
  });

  final PrivilegedActionPlan plan;
  final ValueChanged<List<String>> onApproved;

  @override
  State<ApprovalReviewDialog> createState() => _ApprovalReviewDialogState();
}

class _ApprovalReviewDialogState extends State<ApprovalReviewDialog> {
  final Set<String> _checkedIds = <String>{};

  bool get _allChecked => _checkedIds.length == widget.plan.commands.length;

  void _toggle(String id) {
    setState(() {
      if (_checkedIds.contains(id)) {
        _checkedIds.remove(id);
      } else {
        _checkedIds.add(id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      for (final PrivilegedCommandItem item in widget.plan.commands) {
        _checkedIds.add(item.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: MacDesktopPalette.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: MacDesktopPalette.borderStrong, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Row(
                spacing: 10,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: MacDesktopPalette.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      CupertinoIcons.lock_shield_fill,
                      color: MacDesktopPalette.amber,
                      size: 17,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          widget.plan.title,
                          style: const TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          widget.plan.subtitle,
                          style: const TextStyle(
                            color: MacDesktopPalette.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (widget.plan.blockedReason.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: MacDesktopPalette.crimson
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: MacDesktopPalette.crimson
                                  .withValues(alpha: 0.55),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8,
                            children: [
                              const Icon(
                                CupertinoIcons.exclamationmark_triangle_fill,
                                color: MacDesktopPalette.crimson,
                                size: 15,
                              ),
                              Expanded(
                                child: Text(
                                  '前置条件拦截：${widget.plan.blockedReason}',
                                  style: const TextStyle(
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const MacSectionTitle(title: '网络配置变更预览'),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: MacDesktopPalette.insetBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: MacDesktopPalette.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            for (final ConfigDiffItem diff in widget.plan.diffs)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 3,
                                children: [
                                  Text(
                                    diff.target,
                                    style: const TextStyle(
                                      color: MacDesktopPalette.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '- ${diff.beforeValue}',
                                    style: const TextStyle(
                                      fontFamily: MacDesktopPalette.monoFont,
                                      color: MacDesktopPalette.textMuted,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    '+ ${diff.afterValue}',
                                    style: const TextStyle(
                                      fontFamily: MacDesktopPalette.monoFont,
                                      color: MacDesktopPalette.emerald,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      MacSectionTitle(
                        title:
                            '待授权高权限命令 (${_checkedIds.length}/${widget.plan.commands.length})',
                        trailing: InkWell(
                          onTap: _selectAll,
                          child: const Text(
                            '全部勾选',
                            style: TextStyle(
                              color: MacDesktopPalette.accentBlue,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      for (final PrivilegedCommandItem cmd
                          in widget.plan.commands)
                        InkWell(
                          onTap: () => _toggle(cmd.id),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: _checkedIds.contains(cmd.id)
                                  ? MacDesktopPalette.accentBlue
                                      .withValues(alpha: 0.10)
                                  : MacDesktopPalette.insetBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _checkedIds.contains(cmd.id)
                                    ? MacDesktopPalette.accentBlue
                                        .withValues(alpha: 0.55)
                                    : MacDesktopPalette.border,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 9,
                              children: [
                                Icon(
                                  _checkedIds.contains(cmd.id)
                                      ? CupertinoIcons.checkmark_square_fill
                                      : CupertinoIcons.square,
                                  size: 16,
                                  color: _checkedIds.contains(cmd.id)
                                      ? MacDesktopPalette.accentBlue
                                      : MacDesktopPalette.textMuted,
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 4,
                                    children: [
                                      Row(
                                        spacing: 7,
                                        children: [
                                          MonoTag(
                                            text: cmd.tag,
                                            color: MacDesktopPalette.amber,
                                          ),
                                          Expanded(
                                            child: Text(
                                              cmd.summary,
                                              style: const TextStyle(
                                                color: MacDesktopPalette
                                                    .textPrimary,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        cmd.commandLine,
                                        style: const TextStyle(
                                          fontFamily:
                                              MacDesktopPalette.monoFont,
                                          color:
                                              MacDesktopPalette.textSecondary,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(height: 1, color: MacDesktopPalette.border),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!_allChecked)
                    MacButton(
                      label: '全选授权项',
                      compact: true,
                      onPressed: _selectAll,
                    )
                  else
                    const StatusPill(
                      label: '已完成人工核验',
                      color: MacDesktopPalette.emerald,
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      MacButton(
                        label: '取消',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      MacButton(
                        label: widget.plan.isStartAction ? '批准并启动' : '批准并还原',
                        primary: true,
                        onPressed: (_allChecked &&
                                widget.plan.blockedReason.isEmpty)
                            ? () {
                                final List<String> ids =
                                    _checkedIds.toList(growable: false);
                                Navigator.of(context).pop();
                                widget.onApproved(ids);
                              }
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
