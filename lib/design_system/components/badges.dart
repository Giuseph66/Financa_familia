import 'package:financa/data/models.dart';
import 'package:financa/design_system/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// Nome do ícone gravado no banco → ícone. Tabela constante para o Flutter
/// conseguir descartar do APK os ícones que não são usados.
const _icons = <String, IconData>{
  'account_balance': Icons.account_balance_rounded,
  'apartment': Icons.apartment_rounded,
  'auto_stories': Icons.auto_stories_rounded,
  'beach_access': Icons.beach_access_rounded,
  'bolt': Icons.bolt_rounded,
  'build': Icons.build_rounded,
  'card_giftcard': Icons.card_giftcard_rounded,
  'card_membership': Icons.card_membership_rounded,
  'cast_for_education': Icons.cast_for_education_rounded,
  'celebration': Icons.celebration_rounded,
  'chair': Icons.chair_rounded,
  'checkroom': Icons.checkroom_rounded,
  'child_care': Icons.child_care_rounded,
  'commute': Icons.commute_rounded,
  'content_cut': Icons.content_cut_rounded,
  'credit_card': Icons.credit_card_rounded,
  'delivery_dining': Icons.delivery_dining_rounded,
  'dentistry': Icons.medical_services_rounded,
  'description': Icons.description_rounded,
  'devices': Icons.devices_rounded,
  'directions_bus': Icons.directions_bus_rounded,
  'directions_car': Icons.directions_car_rounded,
  'emoji_events': Icons.emoji_events_rounded,
  'engineering': Icons.engineering_rounded,
  'family_restroom': Icons.family_restroom_rounded,
  'favorite': Icons.favorite_rounded,
  'favorite_border': Icons.favorite_border_rounded,
  'fitness_center': Icons.fitness_center_rounded,
  'flight': Icons.flight_rounded,
  'gavel': Icons.gavel_rounded,
  'handyman': Icons.handyman_rounded,
  'health_and_safety': Icons.health_and_safety_rounded,
  'home': Icons.home_rounded,
  'home_work': Icons.home_work_rounded,
  'laptop': Icons.laptop_rounded,
  'local_cafe': Icons.local_cafe_rounded,
  'local_fire_department': Icons.local_fire_department_rounded,
  'local_gas_station': Icons.local_gas_station_rounded,
  'local_parking': Icons.local_parking_rounded,
  'local_taxi': Icons.local_taxi_rounded,
  'lunch_dining': Icons.lunch_dining_rounded,
  'medication': Icons.medication_rounded,
  'menu_book': Icons.menu_book_rounded,
  'more_horiz': Icons.more_horiz_rounded,
  'more_time': Icons.more_time_rounded,
  'palette': Icons.palette_rounded,
  'payments': Icons.payments_rounded,
  'pets': Icons.pets_rounded,
  'psychology': Icons.psychology_rounded,
  'receipt': Icons.receipt_rounded,
  'receipt_long': Icons.receipt_long_rounded,
  'redeem': Icons.redeem_rounded,
  'request_quote': Icons.request_quote_rounded,
  'restaurant': Icons.restaurant_rounded,
  'restaurant_menu': Icons.restaurant_menu_rounded,
  'savings': Icons.savings_rounded,
  'school': Icons.school_rounded,
  'sell': Icons.sell_rounded,
  'shield': Icons.shield_rounded,
  'shopping_bag': Icons.shopping_bag_rounded,
  'shopping_cart': Icons.shopping_cart_rounded,
  'show_chart': Icons.show_chart_rounded,
  'soap': Icons.soap_rounded,
  'spa': Icons.spa_rounded,
  'sports_esports': Icons.sports_esports_rounded,
  'stethoscope': Icons.monitor_heart_rounded,
  'storefront': Icons.storefront_rounded,
  'subscriptions': Icons.subscriptions_rounded,
  'trending_down': Icons.trending_down_rounded,
  'trending_up': Icons.trending_up_rounded,
  'undo': Icons.undo_rounded,
  'volunteer_activism': Icons.volunteer_activism_rounded,
  'vpn_key': Icons.vpn_key_rounded,
  'wifi': Icons.wifi_rounded,
  'work': Icons.work_rounded,
};

IconData categoryIcon(FinanceCategory? category) =>
    _icons[category?.icon] ?? Icons.label_rounded;

/// As cores do catálogo foram escolhidas para fundo claro; no escuro elas
/// sobem de luminosidade para continuar legíveis.
Color categoryColor(BuildContext context, FinanceCategory? category) {
  final base = category == null
      ? context.colors.inkMuted
      : Color(category.colorValue);
  if (Theme.of(context).brightness == Brightness.light) return base;
  final hsl = HSLColor.fromColor(base);
  return hsl
      .withLightness(hsl.lightness.clamp(0.66, 0.78))
      .withSaturation(hsl.saturation.clamp(0.0, 0.62))
      .toColor();
}

class IconBadge extends StatelessWidget {
  const IconBadge({required this.icon, required this.color, super.key});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        child: Icon(icon, size: 20, color: color),
      ),
    );
  }
}

/// Cor de cada pessoa, pela ordem de entrada na Casa. A mesma em toda tela.
Color memberColor(
  BuildContext context,
  List<HouseholdMember> members,
  String memberId,
) {
  final colors = context.colors;
  final palette = [colors.brandInk, colors.coral, colors.income, colors.lilac];
  final index = members.indexWhere((item) => item.id == memberId);
  return index < 0 ? colors.inkFaint : palette[index % palette.length];
}

class MemberAvatar extends StatelessWidget {
  const MemberAvatar({required this.name, required this.color, super.key});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: 20,
        backgroundColor: color.withValues(alpha: 0.18),
        child: Text(
          trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
