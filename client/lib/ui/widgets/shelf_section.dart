import 'package:flutter/material.dart';
import '../../api/discovery_models.dart';
import '../../theme/tokens.dart';
import 'carousel.dart';
import 'media_item_card.dart';
import 'section_header.dart';

class ShelfSection extends StatefulWidget {
  const ShelfSection({
    super.key,
    required this.shelf,
    this.onSeeAll,
    this.itemWidth = 150,
  });

  final Shelf shelf;
  final VoidCallback? onSeeAll;
  final double itemWidth;

  @override
  State<ShelfSection> createState() => _ShelfSectionState();
}

class _ShelfSectionState extends State<ShelfSection>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final shelf = widget.shelf;
    final onSeeAll = widget.onSeeAll;
    final itemWidth = widget.itemWidth;

    if (shelf.items.isEmpty) return const SizedBox.shrink();

    final hasSeeAll = onSeeAll != null ||
        (shelf.seeAllParams != null && shelf.seeAllParams!.isNotEmpty);

    final allArtists =
        shelf.items.every((item) => item.type == MediaItemType.artist);

    return Padding(
      padding: const EdgeInsets.only(bottom: MelodiaTokens.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: shelf.title,
            subtitle: shelf.subtitle,
            onSeeAll: hasSeeAll ? onSeeAll : null,
          ),
          const SizedBox(height: MelodiaTokens.spacingMd),
          AlbumCarousel(
            height: allArtists ? 165 : 220,
            children: shelf.items.map((item) {
              final isArtist = item.type == MediaItemType.artist;
              return MediaItemCard(
                item: item,
                width: isArtist ? 100 : itemWidth,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
