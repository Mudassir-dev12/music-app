import 'package:flutter/material.dart';
import '../../theme/tokens.dart';

class AlbumCarousel extends StatefulWidget {
  const AlbumCarousel({
    super.key,
    required this.children,
    this.height = 235,
    this.itemSpacing = MelodiaTokens.spacingMd,
  });

  final List<Widget> children;
  final double height;
  final double itemSpacing;

  @override
  State<AlbumCarousel> createState() => _AlbumCarouselState();
}

class _AlbumCarouselState extends State<AlbumCarousel>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(
      height: widget.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        // ignore: deprecated_member_use
        cacheExtent: 600,
        padding: const EdgeInsets.symmetric(
          horizontal: MelodiaTokens.spacingLg,
        ),
        itemCount: widget.children.length,
        separatorBuilder: (_, __) => SizedBox(width: widget.itemSpacing),
        itemBuilder: (_, index) => widget.children[index],
      ),
    );
  }
}

