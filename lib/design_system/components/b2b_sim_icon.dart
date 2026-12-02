import 'package:material_ui/material_ui.dart';

class B2BSimIcon extends StatelessWidget {
  const B2BSimIcon({super.key, required this.physical, this.size = 32});

  final bool physical;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      physical ? 'assets/icons/physical_sim.png' : 'assets/icons/esim.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: physical ? 'Physical SIM' : 'eSIM',
      errorBuilder: (context, error, stackTrace) => Icon(
        Icons.sim_card_outlined,
        size: size,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
