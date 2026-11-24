import '../models/app_profile.dart';

enum VallheimDestination {
  home,
  events,
  issues,
  employees,
  inventory,
  organizers,
  settlements,
  settings,
}

extension VallheimDestinationX on VallheimDestination {
  String title(AppProfile profile) => switch (this) {
        VallheimDestination.home => 'Главное',
        VallheimDestination.events => 'Мероприятия',
        VallheimDestination.issues => 'Выдача и приёмка',
        VallheimDestination.employees => 'Сотрудники',
        VallheimDestination.inventory => 'Склад',
        VallheimDestination.organizers => 'Организаторы',
        VallheimDestination.settlements => 'Расчёты',
        VallheimDestination.settings => 'Настройки',
      };
}
