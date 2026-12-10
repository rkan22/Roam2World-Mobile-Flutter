import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class CompanyLogoImage extends StatelessWidget {
  const CompanyLogoImage({super.key, required this.url, required this.size});
  final String url;
  final double size;

  Widget _fallback() => Padding(
    padding: EdgeInsets.all(size * .1),
    child: SvgPicture.asset(
      'assets/branding/default-company-logo.svg',
      fit: BoxFit.contain,
      semanticsLabel: 'Default company logo',
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xFFDBEAFE), width: 2),
    ),
    child: ClipOval(
      child: url.isEmpty
          ? _fallback()
          : Image.network(
              url,
              fit: BoxFit.contain,
              semanticLabel: 'Company logo',
              errorBuilder: (_, _, _) => _fallback(),
            ),
    ),
  );
}
