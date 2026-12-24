import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/custom/custom_proxies.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LocalProxiesContent extends ConsumerWidget {
  const LocalProxiesContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final count = ref.watch(
      customProxiesProvider.select((state) => state.value?.length ?? 0),
    );
    return SliverPadding(
      padding: context.listInsets.page(),
      sliver: SliverToBoxAdapter(
        child: generateSection(
          title: appLocalizations.proxies,
          items: [
            ListItem.open(
              title: Text(appLocalizations.proxies),
              leading: const GlyphIcon(AppGlyphs.proxies),
              trailing: count == 0
                  ? null
                  : Row(
                      spacing: 2,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$count'),
                        const GlyphIcon(AppGlyphs.chevronForward),
                      ],
                    ),
              widget: const CustomProxiesView(),
            ),
          ],
        ),
      ),
    );
  }
}
