import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class MintMark extends StatelessWidget {
  const MintMark({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/branding/mintiq-mark.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        BlendMode.srcIn,
      ),
      excludeFromSemantics: true,
    );
  }
}
