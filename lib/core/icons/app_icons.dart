import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

/// Registre centralisé des icônes Tail Pro (Iconsax Linear/Bold, identique à MobM).
abstract final class AppIcons {
  // Navigation (Linear inactif -> Bold actif)
  static const IconData navHome = Iconsax.element_4_copy;
  static const IconData navHomeActive = Iconsax.element_4;

  static const IconData navClients = Iconsax.people_copy;
  static const IconData navClientsActive = Iconsax.people;

  static const IconData navOrders = Iconsax.receipt_item_copy;
  static const IconData navOrdersActive = Iconsax.receipt_item;

  static const IconData navAgenda = Iconsax.calendar_1_copy;
  static const IconData navAgendaActive = Iconsax.calendar_1;

  static const IconData navModels = Iconsax.shop_copy;
  static const IconData navModelsActive = Iconsax.shop;

  // Actions principales & Accueil
  static const IconData add = Iconsax.add_circle;
  static const IconData addSimple = Iconsax.add;
  static const IconData personAdd = Iconsax.user_add;
  static const IconData person = Iconsax.user;
  static const IconData account = Iconsax.profile_circle_copy;
  static const IconData settings = Iconsax.setting_2_copy;
  static const IconData finances = Iconsax.chart_2_copy;
  static const IconData wallet = Iconsax.wallet_3;
  static const IconData payments = Iconsax.money_recive;
  static const IconData search = Iconsax.search_normal_copy;
  static const IconData arrowNext = Iconsax.arrow_right_3;
  static const IconData edit = Iconsax.edit_2_copy;
  static const IconData trash = Iconsax.trash;
  static const IconData store = Iconsax.shop;

  // Statuts de commande & Atelier
  static const IconData sewing = Iconsax.scissor;
  static const IconData ready = Iconsax.tick_circle;
  static const IconData delivered = Iconsax.truck_fast;
  static const IconData doneAll = Iconsax.tick_square;
  static const IconData cancelled = Iconsax.close_circle;
  static const IconData warning = Iconsax.warning_2;
  static const IconData measures = Iconsax.ruler;
  static const IconData fitting = Iconsax.user_octagon;
  static const IconData fabric = Iconsax.color_swatch;
  static const IconData archive = Iconsax.archive_1_copy;
  static const IconData unarchive = Iconsax.archive_tick;

  // Communication & Documents
  static const IconData phone = Iconsax.call_copy;
  static const IconData whatsapp = Iconsax.message_copy;
  static const IconData receipt = Iconsax.receipt_item;
  static const IconData pdf = Iconsax.document_download;
  static const IconData csv = Iconsax.document_text;
  static const IconData print = Iconsax.printer;
  static const IconData share = Iconsax.share;

  // Photos & Sécurité & Sauvegarde
  static const IconData camera = Iconsax.camera;
  static const IconData gallery = Iconsax.gallery;
  static const IconData lock = Iconsax.lock_1_copy;
  static const IconData backup = Iconsax.cloud_add;
  static const IconData notification = Iconsax.notification;
  static const IconData notificationOff = Iconsax.notification_bing;
  static const IconData sun = Iconsax.sun_1;
  static const IconData calendar = Iconsax.calendar_1;
  static const IconData clock = Iconsax.clock;
  static const IconData trendUp = Iconsax.trend_up;
}
